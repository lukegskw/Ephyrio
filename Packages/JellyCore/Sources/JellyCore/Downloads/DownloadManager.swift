import Foundation
import Observation

@MainActor @Observable public final class DownloadManager {
    public private(set) var records: [DownloadRecord] = []
    public private(set) var collections: [DownloadCollection] = []
    public private(set) var availability = DownloadAvailability()
    public private(set) var isRestoring = true
    public private(set) var issue: String?
    public var allowsCellular = false {
        didSet {
            guard oldValue != allowsCellular, account != nil, !isRestoring else { return }
            for index in records.indices where records[index].state == .downloading {
                transport.cancel(records[index].attempt)
                if let scopeKey { store.removeIncomplete(records[index], scope: scopeKey) }
                records[index].attempt = UUID(); records[index].state = .queued
                records[index].received = 0; records[index].expected = 0
            }
            persist(); pump()
        }
    }
    @ObservationIgnored private let retryPolicy: RetryPolicy
    @ObservationIgnored private var retries: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var failures: [UUID: Int] = [:]
    @ObservationIgnored private let store: DownloadFileStore
    @ObservationIgnored private let transport: any DownloadTransport
    @ObservationIgnored private let validate: @Sendable (URL) async -> Bool
    @ObservationIgnored private var restorationTask: Task<Void, Never>?
    @ObservationIgnored private var requestedSession: UserSession?
    @ObservationIgnored private var activationID = UUID()
    @ObservationIgnored private var manifestReadable = true
    @ObservationIgnored private var scopeKey: String?
    @ObservationIgnored private var account: UserSession?
    @ObservationIgnored private var client: ClientInfo?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var availableIDs: Set<String> = []
    @ObservationIgnored private var availabilityRevision = 0
    @ObservationIgnored private var completion: (() -> Void)?
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var pendingEvents: [DownloadEvent] = []
    @ObservationIgnored private var validations = 0
    @ObservationIgnored private var finishedEvents = false
    @ObservationIgnored private let rejected: @MainActor (UserSession) -> Void
    @ObservationIgnored private let downloadQuality: @MainActor () -> StreamQuality

    public init(store: DownloadFileStore = .standard, transport: (any DownloadTransport)? = nil,
                retry: RetryPolicy = .standard,
                validate: @escaping @Sendable (URL) async -> Bool = { await DownloadedAudioValidator.isPlayable($0) },
                rejected: @escaping @MainActor (UserSession) -> Void = { _ in },
                quality: @escaping @MainActor () -> StreamQuality = { .original }) {
        self.retryPolicy = retry
        self.store = store
        self.transport = transport ?? BackgroundDownloadTransport(incoming: store.root.appendingPathComponent("incoming"))
        self.validate = validate
        self.rejected = rejected
        self.downloadQuality = quality
        let (events, continuation) = AsyncStream<DownloadEvent>.makeStream()
        self.transport.setEvents { @Sendable event in continuation.yield(event) }
        eventTask = Task { @MainActor [weak self] in
            for await event in events { guard !Task.isCancelled else { break }; await self?.receive(event) }
        }
    }
    deinit { eventTask?.cancel(); retries.values.forEach { $0.cancel() } }
    public func activate(_ session: UserSession, client: ClientInfo) async {
        if let restorationTask, requestedSession == session { await restorationTask.value; return }
        if restorationTask == nil, account == session, !isRestoring, manifestReadable, issue == nil { return }
        let previous = restorationTask
        let ticket = UUID(); activationID = ticket; requestedSession = session
        let task = Task { @MainActor [weak self] in
            if let previous { await previous.value }
            guard let self, self.activationID == ticket else { return }
            await self.restoreAccount(session, client: client)
        }
        restorationTask = task
        await task.value
        if activationID == ticket { restorationTask = nil; requestedSession = nil }
    }
    private func restoreAccount(_ session: UserSession, client: ClientInfo) async {
        var buffered = pendingEvents
        pendingEvents = []
        deactivateNow()
        account = session; scopeKey = AccountScope.key(session); self.client = client; isRestoring = true; manifestReadable = false
        let current = generation
        let key = AccountScope.key(session); let store = store
        do {
            let saved = try await Task.detached {
                let manifest = try store.load(key)
                let available = Set(manifest.records.compactMap { store.file($0, scope: key) == nil ? nil : $0.track.id })
                return (manifest, store.recoveryEvents(manifest.records, scope: key), available)
            }.value
            guard generation == current else { return }
            records = saved.0.records; collections = saved.0.collections; manifestReadable = true
            availableIDs = saved.2
            buffered += saved.1
        } catch { issue = "Couldn't read saved downloads. Your files have not been deleted." }
        let tasks = await transport.tasks()
        guard generation == current else { return }
        let attempts = Set(records.filter { $0.state == .queued || $0.state == .downloading }.map(\.attempt))
        for task in tasks { if let id = task.attempt, !attempts.contains(id) { transport.cancel(id) } }
        let delivered = (buffered + pendingEvents).compactMap { event -> UUID? in if case .staged(let id, _, _) = event { id } else { nil } }
        let existing = Set(tasks.compactMap(\.attempt) + delivered)
        for index in records.indices where records[index].state == .downloading || records[index].state == .queued {
            records[index].state = existing.contains(records[index].attempt) ? .downloading : .queued
        }
        isRestoring = false
        for event in buffered + pendingEvents { await receive(event) }
        pendingEvents = []
        for task in tasks { if let id = task.attempt, attempts.contains(id) { transport.resume(id) } }
        persist(); pump()
    }
    public func deactivate() async {
        if let restorationTask { await restorationTask.value }
        restorationTask = nil; requestedSession = nil; activationID = UUID()
        deactivateNow()
    }
    private func deactivateNow() {
        for event in pendingEvents {
            if case .staged(_, let url, _) = event { store.discardStaging(url) }
            if case .finishedBackgroundEvents = event { finishedEvents = true }
        }
        pendingEvents = []
        retries.values.forEach { $0.cancel() }; retries = [:]; failures = [:]
        generation += 1
        for index in records.indices where records[index].state == .downloading || records[index].state == .queued {
            transport.cancel(records[index].attempt)
            if let scopeKey { store.removeIncomplete(records[index], scope: scopeKey) }
            records[index].state = .cancelled
            records[index].attempt = UUID()
        }
        persist()
        account = nil; scopeKey = nil; client = nil; records = []; collections = []; isRestoring = false; issue = nil; manifestReadable = true
        availableIDs = []; updateAvailability()
        finishIfReady()
    }
    public func enqueue(_ tracks: [Track], collection: DownloadCollection? = nil) {
        guard account != nil, manifestReadable, !isRestoring else { return }
        issue = nil
        if let collection {
            collections.removeAll { $0.id == collection.id }; collections.append(collection)
        }
        for track in tracks where !track.id.isEmpty {
            if let index = records.firstIndex(where: { $0.track.id == track.id }) {
                if records[index].state == .failed || records[index].state == .cancelled || (records[index].state == .complete && localURL(for: track) == nil) {
                    retries.removeValue(forKey: records[index].id)?.cancel(); failures[records[index].id] = nil
                    if let account { try? store.remove(records[index], scope: AccountScope.key(account)) }
                    records[index].attempt = UUID(); records[index].state = .queued; records[index].message = nil
                    records[index].received = 0; records[index].expected = 0; records[index].filename = nil
                    records[index].targetExtension = nil
                }
            } else { records.append(DownloadRecord(track: track)) }
        }
        persist(); pump()
    }
    public func cancelCollection(_ id: String) {
        guard let collection = collections.first(where: { $0.id == id }) else { return }
        let ids = Set(collection.tracks.map(\.id))
        for index in records.indices where ids.contains(records[index].track.id) && records[index].state != .complete {
            retries.removeValue(forKey: records[index].id)?.cancel()
            transport.cancel(records[index].attempt)
            if let scopeKey { store.removeIncomplete(records[index], scope: scopeKey) }
            records[index].attempt = UUID(); records[index].state = .cancelled
        }
        persist(); pump()
    }
    public func cancel(_ id: UUID) {
        guard let index = records.firstIndex(where: { $0.id == id }), records[index].state != .complete else { return }
        retries.removeValue(forKey: id)?.cancel()
        transport.cancel(records[index].attempt)
        if let scopeKey { store.removeIncomplete(records[index], scope: scopeKey) }
        records[index].attempt = UUID(); records[index].state = .cancelled
        persist(); pump()
    }
    public func retry(_ id: UUID) {
        guard let record = records.first(where: { $0.id == id }) else { return }
        enqueue([record.track])
    }
    public func remove(_ id: UUID) {
        guard let session = account, let record = records.first(where: { $0.id == id }) else { return }
        retries.removeValue(forKey: id)?.cancel(); failures[id] = nil
        transport.cancel(record.attempt)
        do { try store.remove(record, scope: AccountScope.key(session)) }
        catch { issue = "Couldn't remove this downloaded file."; return }
        records.removeAll { $0.id == id }; persist(); pump()
    }
    public func removeAll() {
        guard let account else { return }
        retries.values.forEach { $0.cancel() }; retries = [:]; failures = [:]
        records.forEach { transport.cancel($0.attempt) }
        do {
            try store.clear(scope: AccountScope.key(account)); records = []; collections = []; issue = nil; manifestReadable = true
            availableIDs = []; updateAvailability()
        }
        catch { issue = "Couldn't clear downloads." }
    }
    public func localURL(for track: Track, session: UserSession) -> URL? {
        guard scopeKey == AccountScope.key(session) else { return nil }
        return localURL(for: track)
    }
    public func localURL(for track: Track) -> URL? {
        guard let scopeKey, let record = records.first(where: { $0.track.id == track.id }) else { return nil }
        return store.file(record, scope: scopeKey)
    }
    public var readyTracks: [Track] {
        guard let scopeKey else { return [] }
        return records.compactMap { store.file($0, scope: scopeKey) == nil ? nil : $0.track }
    }
    public var storedBytes: Int64 { availability.bytes }
    public func isTrackDownloaded(_ trackID: String) -> Bool {
        availability.trackIDs.contains(trackID)
    }
    public func trackDownloadState(for trackID: String) -> DownloadState? {
        if availability.trackIDs.contains(trackID) { return .complete }
        if let record = records.first(where: { $0.track.id == trackID }) {
            return record.state == .complete ? nil : record.state
        }
        return nil
    }
    public func collectionDownloadState(for tracks: [Track]) -> CollectionDownloadState {
        let ids = Set(tracks.map(\.id).filter { !$0.isEmpty })
        if ids.isEmpty { return .notDownloaded }
        let completed = ids.filter { availability.trackIDs.contains($0) }.count
        let hasActive = records.contains { ids.contains($0.track.id) && ($0.state == .queued || $0.state == .downloading) }
        if hasActive { return .downloading(completed: completed, total: ids.count) }
        if completed == ids.count { return .downloaded }
        if completed > 0 { return .partial(completed: completed, total: ids.count) }
        return .notDownloaded
    }
    public func collectionDownloadState(collectionID: String) -> CollectionDownloadState {
        guard let collection = collections.first(where: { $0.id == collectionID }) else { return .notDownloaded }
        return collectionDownloadState(for: collection.tracks)
    }
    public func hasActiveDownloads(in collection: DownloadCollection) -> Bool {
        let ids = Set(collection.tracks.map(\.id))
        return records.contains { ids.contains($0.track.id) && ($0.state == .queued || $0.state == .downloading) }
    }
    /// Check files away from scrolling/rendering. An older scan cannot discard a newly completed transfer.
    public func refreshAvailability() async {
        guard let scopeKey, !isRestoring else { return }
        let current = generation, revision = availabilityRevision, records = records, store = store
        let ids = await Task.detached {
            Set(records.compactMap { store.file($0, scope: scopeKey) == nil ? nil : $0.track.id })
        }.value
        guard generation == current, availabilityRevision == revision else { return }
        availableIDs = ids; updateAvailability()
    }
    private func updateAvailability() {
        let completed = records.filter { $0.state == .complete && availableIDs.contains($0.track.id) }
        availableIDs = Set(completed.map { $0.track.id })
        let value = DownloadAvailability(tracks: completed.map(\.track), bytes: completed.reduce(0) { $0 + $1.received })
        if availability != value { availability = value; availabilityRevision += 1 }
    }
    public func restoreSavedDownloads() async {
        guard let account, let client else { return }
        await activate(account, client: client)
    }
    public func handleBackgroundEvents(identifier: String, completion: @escaping () -> Void) {
        guard identifier == BackgroundDownloadTransport.identifier else { completion(); return }
        self.completion?(); self.completion = completion
        finishIfReady()
    }
    private func finishIfReady() {
        guard finishedEvents, validations == 0, retries.isEmpty, !isRestoring, let done = completion else { return }
        completion = nil; finishedEvents = false; done()
    }
    @discardableResult private func persist() -> Bool {
        updateAvailability()
        guard let account, manifestReadable else { return false }
        do { try store.save(DownloadManifest(records: records, collections: collections), scope: AccountScope.key(account)); return true }
        catch { issue = "Couldn't save download progress. Check available storage."; return false }
    }
    private func pump() {
        guard !isRestoring, manifestReadable, let account, let client else { return }
        var available = max(0, 3 - records.filter { $0.state == .downloading }.count)
        let chosenQuality = downloadQuality()
        for index in records.indices where records[index].state == .queued && available > 0 {
            guard var request = DownloadRequest.make(track: records[index].track, session: account, client: client,
                                                     quality: chosenQuality) else { continue }
            // Remember what this attempt actually asked for before any asynchronous delivery can arrive.
            records[index].targetExtension = DownloadRequest.fileExtension(for: records[index].track, quality: chosenQuality)
            request.allowsCellularAccess = allowsCellular
            records[index].state = .downloading
            guard persist() else { records[index].state = .failed; continue }
            transport.start(request, attempt: records[index].attempt)
            available -= 1
        }
    }
    private func scheduleRetry(_ record: DownloadRecord, retryAfter: String?) {
        let count = failures[record.id, default: 0]
        guard count < retryPolicy.delays.count else { return }
        failures[record.id] = count + 1
        let lifetime = generation, policy = retryPolicy
        retries[record.id] = Task { @MainActor [weak self] in
            defer {
                if let self {
                    if self.records.contains(where: { $0.id == record.id && $0.attempt == record.attempt }) {
                        self.retries[record.id] = nil
                    }
                    self.finishIfReady()
                }
            }
            do {
                guard try await policy.pause(afterFailure: count, error: LibraryError.httpStatus(503), retryAfter: retryAfter) else { return }
                guard let self, self.generation == lifetime,
                      let index = self.records.firstIndex(where: { $0.id == record.id && $0.attempt == record.attempt && $0.state == .failed }) else { return }
                self.records[index].attempt = UUID(); self.records[index].state = .queued
                self.records[index].received = 0; self.records[index].expected = 0; self.records[index].message = nil
                self.retries[record.id] = nil
                self.persist(); self.pump()
            } catch {}
        }
    }
    private func receive(_ event: DownloadEvent) async {
        if isRestoring { pendingEvents.append(event); return }
        if case .finishedBackgroundEvents = event { finishedEvents = true; finishIfReady(); return }
        let attempt: UUID
        switch event {
        case .progress(let id, _, _), .staged(let id, _, _), .failed(let id, _, _, _): attempt = id
        case .finishedBackgroundEvents: return
        }
        guard let index = records.firstIndex(where: { $0.attempt == attempt && ($0.state == .downloading || $0.state == .queued) }), let account else {
            if case .staged(_, let url, _) = event { store.discardStaging(url) }; return
        }
        switch event {
        case .progress(_, let received, let expected): records[index].state = .downloading; records[index].received = received; records[index].expected = expected
        case .failed(_, let unauthorized, let retryable, let retryAfter):
            records[index].state = .failed; records[index].message = unauthorized ? "Sign in again to download." : "Download failed. Check your connection and retry."
            persist()
            if unauthorized { rejected(account); return }
            if retryable { scheduleRetry(records[index], retryAfter: retryAfter) }
            pump()
        case .staged(_, let url, let bytes):
            records[index].state = .downloading
            validations += 1
            defer { validations -= 1; finishIfReady() }
            let typed: URL
            do { typed = try store.prepareForValidation(url, record: records[index]) }
            catch {
                store.discardStaging(url)
                records[index].state = .failed
                records[index].message = "Couldn't prepare downloaded audio. Retry the download."
                persist(); pump(); return
            }
            let current = generation
            let playable = await validate(typed)
            guard generation == current, let index = records.firstIndex(where: { $0.attempt == attempt && $0.state == .downloading }) else {
                store.discardStaging(typed); return
            }
            do {
                guard playable else { throw CocoaError(.fileReadCorruptFile) }
                let name = try store.install(typed, record: records[index], scope: AccountScope.key(account))
                records[index].filename = name; records[index].received = bytes; records[index].expected = bytes
                records[index].state = .complete; records[index].message = nil
                availableIDs.insert(records[index].track.id)
            } catch {
                store.discardStaging(typed)
                records[index].state = .failed
                if !playable { records[index].message = "The downloaded audio couldn't be read. Retry the download." }
                else if (error as NSError).domain == NSCocoaErrorDomain && (error as NSError).code == NSFileWriteOutOfSpaceError {
                    records[index].message = "Not enough storage to save this download. Free some space and retry."
                } else { records[index].message = "Couldn't save downloaded audio. Retry the download." }
            }
            persist(); pump()
        case .finishedBackgroundEvents: break
        }
    }
}
