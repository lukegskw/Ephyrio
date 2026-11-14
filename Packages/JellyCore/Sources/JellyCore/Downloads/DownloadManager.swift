import Foundation
import Observation
import AVFoundation

@MainActor @Observable public final class DownloadManager {
    public private(set) var records: [DownloadRecord] = []
    public private(set) var collections: [DownloadCollection] = []
    public private(set) var isRestoring = true
    public private(set) var issue: String?
    public var allowsCellular = false
    @ObservationIgnored private let store: DownloadFileStore
    @ObservationIgnored private let transport: any DownloadTransport
    @ObservationIgnored private let validate: @Sendable (URL) async -> Bool
    @ObservationIgnored private var account: UserSession?
    @ObservationIgnored private var client: ClientInfo?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var completion: (() -> Void)?
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var pendingEvents: [DownloadEvent] = []
    @ObservationIgnored private var validations = 0
    @ObservationIgnored private var finishedEvents = false
    @ObservationIgnored private let rejected: @MainActor (UserSession) -> Void

    public init(store: DownloadFileStore = .standard, transport: (any DownloadTransport)? = nil,
                validate: @escaping @Sendable (URL) async -> Bool = { url in (try? await AVURLAsset(url: url).load(.isPlayable)) == true },
                rejected: @escaping @MainActor (UserSession) -> Void = { _ in }) {
        self.store = store
        self.transport = transport ?? BackgroundDownloadTransport(incoming: store.root.appendingPathComponent("incoming"))
        self.validate = validate
        self.rejected = rejected
        let (events, continuation) = AsyncStream<DownloadEvent>.makeStream()
        self.transport.setEvents { @Sendable event in continuation.yield(event) }
        eventTask = Task { @MainActor [weak self] in
            for await event in events { guard !Task.isCancelled else { break }; await self?.receive(event) }
        }
    }
    deinit { eventTask?.cancel() }
    public func activate(_ session: UserSession, client: ClientInfo) async {
        if account == session, !isRestoring { return }
        let buffered = pendingEvents
        pendingEvents = []
        deactivate()
        account = session; self.client = client; isRestoring = true
        let current = generation
        let key = AccountScope.key(session); let store = store
        do {
            let saved = try await Task.detached { try store.load(key) }.value
            guard generation == current else { return }
            records = saved.records; collections = saved.collections
        } catch { issue = "Couldn't read saved downloads. Your files have not been deleted." }
        let tasks = await transport.tasks()
        guard generation == current else { return }
        let attempts = Set(records.filter { $0.state == .queued || $0.state == .downloading }.map(\.attempt))
        for task in tasks { if let id = task.attempt, !attempts.contains(id) { transport.cancel(id) } }
        let existing = Set(tasks.compactMap(\.attempt))
        for index in records.indices where records[index].state == .downloading || records[index].state == .queued {
            records[index].state = existing.contains(records[index].attempt) ? .downloading : .queued
        }
        isRestoring = false
        for event in buffered + pendingEvents { await receive(event) }
        pendingEvents = []
        for task in tasks { if let id = task.attempt, attempts.contains(id) { transport.resume(id) } }
        persist(); pump()
    }
    public func deactivate() {
        generation += 1
        for index in records.indices where records[index].state == .downloading || records[index].state == .queued {
            transport.cancel(records[index].attempt)
            records[index].state = .cancelled
            records[index].attempt = UUID()
        }
        persist()
        account = nil; client = nil; records = []; collections = []; isRestoring = false; issue = nil
    }
    public func enqueue(_ tracks: [Track], collection: DownloadCollection? = nil) {
        guard account != nil else { return }
        issue = nil
        if let collection {
            collections.removeAll { $0.id == collection.id }; collections.append(collection)
        }
        for track in tracks where !track.id.isEmpty {
            if let index = records.firstIndex(where: { $0.track.id == track.id }) {
                if records[index].state == .failed || records[index].state == .cancelled || (records[index].state == .complete && localURL(for: track) == nil) {
                    records[index].attempt = UUID(); records[index].state = .queued; records[index].message = nil
                }
            } else { records.append(DownloadRecord(track: track)) }
        }
        persist(); pump()
    }
    public func cancel(_ id: UUID) {
        guard let index = records.firstIndex(where: { $0.id == id }), records[index].state != .complete else { return }
        transport.cancel(records[index].attempt)
        records[index].attempt = UUID(); records[index].state = .cancelled
        persist(); pump()
    }
    public func retry(_ id: UUID) {
        guard let record = records.first(where: { $0.id == id }) else { return }
        enqueue([record.track])
    }
    public func remove(_ id: UUID) {
        guard let session = account, let record = records.first(where: { $0.id == id }) else { return }
        transport.cancel(record.attempt)
        do { try store.remove(record, scope: AccountScope.key(session)) }
        catch { issue = "Couldn't remove this downloaded file."; return }
        records.removeAll { $0.id == id }; persist(); pump()
    }
    public func removeAll() {
        guard let account else { return }
        records.forEach { transport.cancel($0.attempt) }
        do { try store.clear(scope: AccountScope.key(account)); records = []; collections = [] }
        catch { issue = "Couldn't clear downloads." }
    }
    public func localURL(for track: Track) -> URL? {
        guard let account, let record = records.first(where: { $0.track.id == track.id }) else { return nil }
        return store.file(record, scope: AccountScope.key(account))
    }
    public var readyTracks: [Track] { records.filter { $0.state == .complete && localURL(for: $0.track) != nil }.map(\.track) }
    public var storedBytes: Int64 { records.filter { $0.state == .complete }.reduce(0) { $0 + $1.received } }
    public func handleBackgroundEvents(identifier: String, completion: @escaping () -> Void) {
        guard identifier == BackgroundDownloadTransport.identifier else { completion(); return }
        self.completion?(); self.completion = completion
        finishIfReady()
    }
    private func finishIfReady() {
        guard finishedEvents, validations == 0, !isRestoring, let done = completion else { return }
        completion = nil; finishedEvents = false; done()
    }
    private func persist() {
        guard let account else { return }
        do { try store.save(DownloadManifest(records: records, collections: collections), scope: AccountScope.key(account)) }
        catch { issue = "Couldn't save download progress. Check available storage." }
    }
    private func pump() {
        guard !isRestoring, let account, let client else { return }
        var available = max(0, 3 - records.filter { $0.state == .downloading }.count)
        for index in records.indices where records[index].state == .queued && available > 0 {
            guard var request = DownloadRequest.make(track: records[index].track, session: account, client: client) else { continue }
            request.allowsCellularAccess = allowsCellular
            records[index].state = .downloading
            persist()
            guard issue == nil else { records[index].state = .failed; continue }
            transport.start(request, attempt: records[index].attempt)
            available -= 1
        }
    }
    private func receive(_ event: DownloadEvent) async {
        if isRestoring { pendingEvents.append(event); return }
        if case .finishedBackgroundEvents = event { finishedEvents = true; finishIfReady(); return }
        let attempt: UUID
        switch event {
        case .progress(let id, _, _), .staged(let id, _, _), .failed(let id, _): attempt = id
        case .finishedBackgroundEvents: return
        }
        guard let index = records.firstIndex(where: { $0.attempt == attempt && $0.state == .downloading }), let account else {
            if case .staged(_, let url, _) = event { try? FileManager.default.removeItem(at: url) }; return
        }
        switch event {
        case .progress(_, let received, let expected): records[index].received = received; records[index].expected = expected
        case .failed(_, let unauthorized):
            records[index].state = .failed; records[index].message = unauthorized ? "Sign in again to download." : "Download failed. Check your connection and retry."
            persist(); if unauthorized { rejected(account) }; pump()
        case .staged(_, let url, let bytes):
            validations += 1
            defer { validations -= 1; finishIfReady() }
            let current = generation
            let playable = await validate(url)
            guard generation == current, let index = records.firstIndex(where: { $0.attempt == attempt && $0.state == .downloading }) else {
                try? FileManager.default.removeItem(at: url); return
            }
            do {
                guard playable else { throw CocoaError(.fileReadCorruptFile) }
                let name = try store.install(url, record: records[index], scope: AccountScope.key(account))
                records[index].filename = name; records[index].received = bytes; records[index].expected = bytes
                records[index].state = .complete; records[index].message = nil
            } catch {
                try? FileManager.default.removeItem(at: url)
                records[index].state = .failed; records[index].message = "Couldn't save playable audio. Check available storage and retry."
            }
            persist(); pump()
        case .finishedBackgroundEvents: break
        }
    }
}
