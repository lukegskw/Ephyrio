import Foundation
import Testing
@testable import JellyCore

final class TestDownloadTransport: DownloadTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var callback: (@Sendable (DownloadEvent) -> Void)?
    private var started: [(URLRequest, UUID)] = []
    var existing: [DownloadTaskInfo] = []
    var starts: [(URLRequest, UUID)] { lock.withLock { started } }
    func setEvents(_ callback: @escaping @Sendable (DownloadEvent) -> Void) { lock.withLock { self.callback = callback } }
    func start(_ request: URLRequest, attempt: UUID) { lock.withLock { started.append((request, attempt)) } }
    func cancel(_ attempt: UUID) {}
    func resume(_ attempt: UUID) {}
    func tasks() async -> [DownloadTaskInfo] { existing }
    func emit(_ event: DownloadEvent) { lock.withLock { callback }?(event) }
}

@MainActor @Suite struct DownloadTests {
    @Test func progressFloodsAreCoalescedPerAttemptWithoutDelayingCompletion() {
        var throttle = DownloadProgressThrottle()
        let first = UUID(), second = UUID()
        #expect((0..<1_000).filter { _ in throttle.accepts(first, at: 10) }.count == 1)
        let independent = throttle.accepts(second, at: 10)
        let tooSoon = throttle.accepts(first, at: 10.19)
        let next = throttle.accepts(first, at: 10.21)
        #expect(independent && !tooSoon && next)
        throttle.finish(first)
        let restarted = throttle.accepts(first, at: 10.21)
        #expect(restarted)
    }
    @Test func realAudioFromAnExtensionlessDownloadIsValidatedAndInstalled() async throws {
        let root = temporary(); defer { try? FileManager.default.removeItem(at: root) }
        let transport = TestDownloadTransport()
        let manager = DownloadManager(store: DownloadFileStore(root: root), transport: transport)
        await manager.activate(session(), client: client)
        let wav = Track(id: "wav", title: "Downloaded audio", artistName: "Fixture", container: "wav")
        manager.enqueue([wav])
        let attempt = try #require(manager.records.first?.attempt)
        let incoming = root.appendingPathComponent("incoming")
        try FileManager.default.createDirectory(at: incoming, withIntermediateDirectories: true)
        let file = incoming.appendingPathComponent(attempt.uuidString + "_" + UUID().uuidString)
        var data = Data("RIFF".utf8)
        func u32(_ value: UInt32) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
        func u16(_ value: UInt16) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
        let samples = Data(repeating: 0, count: 44_100)
        data += u32(UInt32(36 + samples.count)); data += Data("WAVEfmt ".utf8); data += u32(16)
        data += u16(1); data += u16(1); data += u32(22_050); data += u32(44_100); data += u16(2); data += u16(16)
        data += Data("data".utf8); data += u32(UInt32(samples.count)); data += samples
        try data.write(to: file)
        transport.emit(.staged(attempt, file, bytes: Int64(data.count)))
        #expect(await until { manager.records.first?.state == .complete || manager.records.first?.state == .failed })
        #expect(manager.records.first?.state == .complete)
        let local = try #require(manager.localURL(for: wav))
        #expect(local.pathExtension == "wav" && manager.readyTracks == [wav])
        #expect(await DownloadedAudioValidator.isPlayable(local))
    }

    private let client = ClientInfo(deviceName: "Test", deviceId: "test", version: "1")
    private let track = Track(id: "a", title: "Song", artistName: "Artist", container: "mp3")
    private func session(_ user: String = "user") -> UserSession {
        UserSession(serverURL: URL(string: "https://downloads.invalid/jellyfin")!, serverID: "s", userID: user,
                    userName: "Test", accessToken: "secret-fixture")
    }
    private func temporary() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
    private func until(_ condition: @MainActor () -> Bool) async -> Bool {
        let end = ContinuousClock.now + .seconds(3)
        while !condition(), ContinuousClock.now < end { await Task.yield() }
        return condition()
    }
    private func queryItems(_ request: URLRequest) -> [String: String] {
        Dictionary(uniqueKeysWithValues: (URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? [])
            .map { ($0.name, $0.value ?? "") })
    }
    @Test func requestsUseHeadersAndFiniteAudioRatherThanTokenURLsOrHLS() throws {
        let original = try #require(DownloadRequest.make(track: track, session: session(), client: client))
        #expect(original.url?.path == "/jellyfin/Items/a/Download")
        #expect(original.value(forHTTPHeaderField: "Authorization")?.contains("secret-fixture") == true)
        #expect(!original.url!.absoluteString.contains("secret-fixture"))
        let opus = Track(id: "other", title: "Other", artistName: "Artist", container: "opus")
        let transcode = try #require(DownloadRequest.make(track: opus, session: session(), client: client))
        #expect(transcode.url?.path.hasSuffix("/stream.mp3") == true)
        #expect(DownloadRequest.fileExtension(for: opus) == "mp3")
    }
    @Test func transcodedDownloadsRequestTheChosenBitrateAndKeepTheTokenInTheHeader() throws {
        let flac = Track(id: "flac", title: "Lossless", artistName: "Artist", container: "flac")
        let opus = Track(id: "opus", title: "Opus", artistName: "Artist", container: "opus")

        let originalClips = try #require(DownloadRequest.make(track: flac, session: session(), client: client, quality: .original))
        #expect(originalClips.url?.path == "/jellyfin/Items/flac/Download")
        #expect(DownloadRequest.fileExtension(for: flac, quality: .original) == "flac")
        #expect(queryItems(originalClips).isEmpty)

        let at192 = try #require(DownloadRequest.make(track: flac, session: session(), client: client, quality: .kbps192))
        #expect(at192.url?.path == "/jellyfin/Audio/flac/stream.mp3")
        #expect(queryItems(at192)["AudioCodec"] == "mp3")
        #expect(queryItems(at192)["AudioBitRate"] == "192000")
        #expect(queryItems(at192)["Static"] == "false")
        #expect(queryItems(at192)["UserId"] == "user")
        #expect(queryItems(at192)["DeviceId"] == "test")
        #expect(at192.value(forHTTPHeaderField: "Authorization")?.contains("secret-fixture") == true)
        #expect(!at192.url!.absoluteString.contains("secret-fixture"))
        #expect(DownloadRequest.fileExtension(for: flac, quality: .kbps192) == "mp3")

        let originalOpus = try #require(DownloadRequest.make(track: opus, session: session(), client: client, quality: .original))
        #expect(originalOpus.url?.path == "/jellyfin/Audio/opus/stream.mp3")
        #expect(queryItems(originalOpus)["AudioBitRate"] == "320000")
        #expect(DownloadRequest.fileExtension(for: opus, quality: .original) == "mp3")

        let at320 = try #require(DownloadRequest.make(track: opus, session: session(), client: client, quality: .kbps320))
        #expect(at320.url?.path == "/jellyfin/Audio/opus/stream.mp3")
        #expect(queryItems(at320)["AudioBitRate"] == "320000")
        #expect(queryItems(at320)["AudioCodec"] == "mp3")
        #expect(queryItems(at320)["Static"] == "false")
        #expect(at320.value(forHTTPHeaderField: "Authorization")?.contains("secret-fixture") == true)
        #expect(!at320.url!.absoluteString.contains("secret-fixture"))

        let flacAt320 = try #require(DownloadRequest.make(track: flac, session: session(), client: client, quality: .kbps320))
        #expect(flacAt320.url?.path == "/jellyfin/Audio/flac/stream.mp3")
        #expect(queryItems(flacAt320)["AudioBitRate"] == "320000")
        #expect(DownloadRequest.fileExtension(for: flac, quality: .kbps320) == "mp3")
        let opusAt192 = try #require(DownloadRequest.make(track: opus, session: session(), client: client, quality: .kbps192))
        #expect(opusAt192.url?.path == "/jellyfin/Audio/opus/stream.mp3")
        #expect(queryItems(opusAt192)["AudioBitRate"] == "192000")
        #expect(DownloadRequest.fileExtension(for: opus, quality: .kbps192) == "mp3")
    }
    @Test func inFlightTranscodeKeepsItsMP3ExtensionWhenQualityChanges() async throws {
        let root = temporary(); defer { try? FileManager.default.removeItem(at: root) }
        let transport = TestDownloadTransport()
        let quality = DownloadQualityBox(.kbps192)
        let manager = DownloadManager(store: DownloadFileStore(root: root), transport: transport,
                                      validate: { _ in true }, quality: { quality.value })
        await manager.activate(session(), client: client)
        let flac = Track(id: "flac", title: "Lossless", artistName: "Artist", container: "flac")
        manager.enqueue([flac])
        let start = try #require(transport.starts.first)
        #expect(start.0.url?.path == "/jellyfin/Audio/flac/stream.mp3")
        #expect(manager.records.first?.targetExtension == "mp3")

        quality.value = .original
        let attempt = start.1
        let staged = temporary(); try Data([1, 2, 3]).write(to: staged)
        transport.emit(.staged(attempt, staged, bytes: 3))
        #expect(await until { manager.records.first?.state == .complete })
        let local = try #require(manager.localURL(for: flac))
        #expect(local.pathExtension == "mp3")
        #expect(manager.localURL(for: flac, session: session())?.pathExtension == "mp3")
    }
    @Test func artistCollectionsRoundTripAndCancelWithAlbumsAndPlaylists() async throws {
        let artist = Artist(id: "ar-1", name: "Artist")
        let sources: [DownloadCollection.Source] = [
            .album(Album(id: "al-1", title: "Album", artistName: "Artist")),
            .playlist(Playlist(id: "pl-1", name: "Playlist")),
            .artist(artist),
        ]
        for source in sources {
            let data = try JSONEncoder().encode(source)
            let decoded = try JSONDecoder().decode(DownloadCollection.Source.self, from: data)
            // Albums and playlists from older manifests decode unchanged; artists round-trip too.
            #expect(decoded == source)
        }
        let collection = DownloadCollection(source: .artist(artist), tracks: [track])
        #expect(collection.id == "artist-ar-1")
        #expect(collection.title == "Artist")

        let root = temporary(); defer { try? FileManager.default.removeItem(at: root) }
        let transport = TestDownloadTransport()
        let manager = DownloadManager(store: DownloadFileStore(root: root), transport: transport, validate: { _ in true })
        await manager.activate(session(), client: client)
        manager.enqueue([track], collection: collection)
        #expect(manager.collections == [collection] && transport.starts.count == 1)
        manager.cancelCollection(collection.id)
        #expect(manager.records.allSatisfy { $0.state == .cancelled })
    }
    @Test func progressCancellationLateCallbacksAndAccountIsolation() async throws {
        let root = temporary(); defer { try? FileManager.default.removeItem(at: root) }
        let transport = TestDownloadTransport()
        let manager = DownloadManager(store: DownloadFileStore(root: root), transport: transport, validate: { _ in true })
        await manager.activate(session(), client: client)
        manager.enqueue([track, track])
        #expect(manager.records.count == 1 && transport.starts.count == 1)
        let attempt = try #require(transport.starts.first?.1)
        transport.emit(.progress(attempt, received: 30, expected: 100))
        #expect(await until { manager.records.first?.progress == 0.3 })
        manager.cancel(manager.records[0].id)
        let staged = temporary(); try Data([1, 2, 3]).write(to: staged)
        transport.emit(.staged(attempt, staged, bytes: 3))
        #expect(await until { !FileManager.default.fileExists(atPath: staged.path) })
        #expect(manager.records.first?.state == .cancelled)
        manager.retry(manager.records[0].id)
        #expect(transport.starts.count == 2 && manager.records[0].attempt != attempt)
        await manager.activate(session("other"), client: client)
        #expect(manager.records.isEmpty && manager.localURL(for: track) == nil)
        let text = try String(contentsOf: root.appendingPathComponent(AccountScope.key(session())).appendingPathComponent("manifest.json"), encoding: .utf8)
        #expect(!text.contains("secret-fixture") && !text.contains("https://"))
    }
    @Test func completedFilesRestorePreserveCollectionDuplicatesAndRejectMissingFiles() async throws {
        let root = temporary(); defer { try? FileManager.default.removeItem(at: root) }
        let store = DownloadFileStore(root: root); let transport = TestDownloadTransport()
        let manager = DownloadManager(store: store, transport: transport, validate: { _ in true })
        await manager.activate(session(), client: client)
        manager.enqueue([track, track], collection: DownloadCollection(source: .album(Album(id: "al", title: "Album", artistName: "Artist")), tracks: [track, track]))
        let staged = temporary(); try Data([1, 2, 3]).write(to: staged)
        transport.emit(.staged(manager.records[0].attempt, staged, bytes: 3))
        var finished = 0
        manager.handleBackgroundEvents(identifier: BackgroundDownloadTransport.identifier) { finished += 1 }
        transport.emit(.finishedBackgroundEvents)
        #expect(await until { finished == 1 })
        #expect(manager.records[0].state == .complete && manager.collections[0].tracks.count == 2)
        let local = try #require(manager.localURL(for: track))
        #expect(manager.localURL(for: track, session: session()) == local)
        #expect(manager.localURL(for: track, session: session("another-account")) == nil)
        let restored = DownloadManager(store: store, transport: TestDownloadTransport(), validate: { _ in true })
        await restored.activate(session(), client: client)
        #expect(restored.readyTracks == [track] && restored.storedBytes == 3)
        #expect(restored.availability == DownloadAvailability(tracks: [track], bytes: 3))
        let pending = Track(id: "pending", title: "Another song", artistName: "Artist")
        restored.enqueue([pending])
        // Rendering availability is independent of hot progress records.
        #expect(restored.availability == DownloadAvailability(tracks: [track], bytes: 3))
        try FileManager.default.removeItem(at: local)
        #expect(restored.localURL(for: track) == nil && restored.readyTracks.isEmpty)
        await restored.refreshAvailability()
        #expect(restored.availability.tracks.isEmpty && restored.storedBytes == 0)
        restored.enqueue([track]); #expect(restored.records[0].state == .downloading)
        await restored.activate(session("other"), client: client)
        #expect(restored.availability == DownloadAvailability())
    }
    @Test func unplayableFilesAndForeignFilenamesAreNeverPublished() async throws {
        let root = temporary(); defer { try? FileManager.default.removeItem(at: root) }
        let transport = TestDownloadTransport(); let store = DownloadFileStore(root: root)
        let manager = DownloadManager(store: store, transport: transport, validate: { _ in false })
        await manager.activate(session(), client: client); manager.enqueue([track])
        let staged = temporary(); try Data([1]).write(to: staged)
        transport.emit(.staged(manager.records[0].attempt, staged, bytes: 1))
        #expect(await until { manager.records[0].state == .failed })
        #expect(manager.records[0].message?.contains("couldn't be read") == true)
        #expect(manager.records[0].message?.contains("storage") == false)
        #expect(manager.localURL(for: track) == nil && !FileManager.default.fileExists(atPath: staged.path))
        var record = DownloadRecord(track: track); record.state = .complete; record.filename = "../outside.mp3"; record.received = 1
        #expect(store.file(record, scope: AccountScope.key(session())) == nil)
        #expect(AccountScope.key(session()) != AccountScope.key(session("other")))
    }
}

@MainActor private final class DownloadQualityBox {
    var value: StreamQuality
    init(_ value: StreamQuality) { self.value = value }
}

private actor DownloadRestoreGate {
    var calls = 0
    var released = false
    var pending: [CheckedContinuation<Void, Never>] = []
    func wait() async {
        calls += 1
        if !released { await withCheckedContinuation { pending.append($0) } }
    }
    var waiting: Bool { !pending.isEmpty }
    func release() { released = true; let old = pending; pending = []; old.forEach { $0.resume() } }
}
private struct GatedDownloadTransport: DownloadTransport {
    let gate: DownloadRestoreGate
    func setEvents(_ callback: @escaping @Sendable (DownloadEvent) -> Void) {}
    func start(_ request: URLRequest, attempt: UUID) {}
    func cancel(_ attempt: UUID) {}
    func resume(_ attempt: UUID) {}
    func tasks() async -> [DownloadTaskInfo] { await gate.wait(); return [] }
}

extension DownloadTests {
    @Test func overlappingRestoresShareOneTaskAndNeverOverwriteTheManifestWithAnEmptyCatalog() async throws {
        let root = temporary(); defer { try? FileManager.default.removeItem(at: root) }
        let store = DownloadFileStore(root: root), gate = DownloadRestoreGate()
        var record = DownloadRecord(track: track)
        let staged = temporary(); try Data([1, 2, 3]).write(to: staged)
        record.filename = try store.install(staged, record: record, scope: AccountScope.key(session()))
        record.state = .complete; record.received = 3
        try store.save(DownloadManifest(records: [record]), scope: AccountScope.key(session()))
        let manager = DownloadManager(store: store, transport: GatedDownloadTransport(gate: gate), validate: { _ in true })
        let first = Task { await manager.activate(session(), client: client) }
        let end = ContinuousClock.now + .seconds(3)
        while !(await gate.waiting), ContinuousClock.now < end { await Task.yield() }
        #expect(await gate.waiting)
        let second = Task { await manager.activate(session(), client: client) }
        await gate.release(); await first.value; await second.value
        #expect(await gate.calls == 1)
        #expect(manager.readyTracks == [track] && manager.storedBytes == 3)
        #expect(try store.load(AccountScope.key(session())).records.count == 1)
    }
    @Test func signingOutDuringRestorePersistsCancellationWithoutLosingCompletedFiles() async throws {
        let root = temporary(); defer { try? FileManager.default.removeItem(at: root) }
        let store = DownloadFileStore(root: root), gate = DownloadRestoreGate()
        try store.save(DownloadManifest(records: [DownloadRecord(track: track)]), scope: AccountScope.key(session()))
        let manager = DownloadManager(store: store, transport: GatedDownloadTransport(gate: gate), validate: { _ in true })
        let first = Task { await manager.activate(session(), client: client) }
        let end = ContinuousClock.now + .seconds(3)
        while !(await gate.waiting), ContinuousClock.now < end { await Task.yield() }
        let logout = Task { await manager.deactivate() }
        await gate.release(); await first.value; await logout.value
        #expect(manager.records.isEmpty)
        #expect(try store.load(AccountScope.key(session())).records.first?.state == .cancelled)
    }
    @Test func collectionCancellationStopsEveryMemberBeforeStartingQueuedMembers() async {
        let root = temporary(); defer { try? FileManager.default.removeItem(at: root) }
        let transport = TestDownloadTransport()
        let manager = DownloadManager(store: DownloadFileStore(root: root), transport: transport, validate: { _ in true })
        await manager.activate(session(), client: client)
        let tracks = (0..<8).map { Track(id: "\($0)", title: "Song \($0)", artistName: "Artist") }
        let collection = DownloadCollection(source: .playlist(Playlist(id: "playlist", name: "Playlist")), tracks: tracks)
        manager.enqueue(tracks, collection: collection)
        #expect(transport.starts.count == 3)
        manager.cancelCollection(collection.id)
        #expect(manager.records.allSatisfy { $0.state == .cancelled } && transport.starts.count == 3)
        manager.enqueue(tracks, collection: collection)
        #expect(transport.starts.count == 6 && manager.records.count == 8)
    }
    @Test func unreadableManifestsAreNotOverwrittenByNewJobsAndCanBeExplicitlyCleared() async throws {
        let root = temporary(); defer { try? FileManager.default.removeItem(at: root) }
        let store = DownloadFileStore(root: root), key = AccountScope.key(session()), transport = TestDownloadTransport()
        try FileManager.default.createDirectory(at: store.folder(key), withIntermediateDirectories: true)
        let file = store.folder(key).appendingPathComponent("manifest.json")
        let broken = Data("broken".utf8); try broken.write(to: file)
        let manager = DownloadManager(store: store, transport: transport, validate: { _ in true })
        await manager.activate(session(), client: client); manager.enqueue([track])
        #expect(manager.issue != nil && transport.starts.isEmpty)
        #expect(try Data(contentsOf: file) == broken)
        manager.removeAll(); manager.enqueue([track])
        #expect(manager.issue == nil && transport.starts.count == 1)
    }
}

extension DownloadTests {
    @Test func aCompletedTransferInterruptedBeforeManifestSaveIsRecoveredWithoutRedownloading() async throws {
        for alreadyInstalled in [false, true] {
            let root = temporary(); defer { try? FileManager.default.removeItem(at: root) }
            let store = DownloadFileStore(root: root), transport = TestDownloadTransport()
            var record = DownloadRecord(track: track); record.state = .downloading
            let incoming = root.appendingPathComponent("incoming")
            try FileManager.default.createDirectory(at: incoming, withIntermediateDirectories: true)
            let staged = incoming.appendingPathComponent(record.attempt.uuidString + "_" + UUID().uuidString)
            try Data([1, 2, 3]).write(to: staged)
            if alreadyInstalled { _ = try store.install(staged, record: record, scope: AccountScope.key(session())) }
            try store.save(DownloadManifest(records: [record]), scope: AccountScope.key(session()))
            let manager = DownloadManager(store: store, transport: transport, validate: { _ in true })
            await manager.activate(session(), client: client)
            #expect(manager.readyTracks == [track] && transport.starts.isEmpty)
            let local = try #require(manager.localURL(for: track))
            // A second delivery after the commit must never remove the now-published audio file.
            transport.emit(.staged(record.attempt, local, bytes: 3)); await Task.yield()
            #expect(FileManager.default.fileExists(atPath: local.path))
        }
    }
    @Test func downloadStateHelpersTrackProgressAndCollectionLifecycle() async throws {
        let root = temporary(); defer { try? FileManager.default.removeItem(at: root) }
        let transport = TestDownloadTransport()
        let manager = DownloadManager(store: DownloadFileStore(root: root), transport: transport, validate: { _ in true })
        await manager.activate(session(), client: client)
        let first = Track(id: "first", title: "First", artistName: "Artist")
        let second = Track(id: "second", title: "Second", artistName: "Artist")
        let collection = DownloadCollection(source: .album(Album(id: "album-states", title: "Album", artistName: "Artist")),
                                             tracks: [first, second])
        #expect(manager.collectionDownloadState(for: [first, second]) == .notDownloaded)
        #expect(manager.collectionDownloadState(collectionID: collection.id) == .notDownloaded)
        #expect(!manager.isTrackDownloaded(first.id))
        #expect(manager.trackDownloadState(for: first.id) == nil)
        #expect(!manager.hasActiveDownloads(in: collection))
        manager.enqueue([first, second], collection: collection)
        #expect(manager.collectionDownloadState(for: [first, second]) == .downloading(completed: 0, total: 2))
        #expect(manager.collectionDownloadState(collectionID: collection.id) == .downloading(completed: 0, total: 2))
        #expect(manager.hasActiveDownloads(in: collection))
        #expect(manager.trackDownloadState(for: first.id) == .downloading)
        let firstAttempt = try #require(manager.records.first(where: { $0.track.id == first.id })?.attempt)
        let firstStaged = temporary(); try Data([1, 2, 3]).write(to: firstStaged)
        transport.emit(.staged(firstAttempt, firstStaged, bytes: 3))
        #expect(await until { manager.records.first(where: { $0.track.id == first.id })?.state == .complete })
        #expect(manager.isTrackDownloaded(first.id) && !manager.isTrackDownloaded(second.id))
        #expect(manager.trackDownloadState(for: first.id) == .complete)
        #expect(manager.trackDownloadState(for: second.id) == .downloading)
        #expect(manager.collectionDownloadState(for: [first, second]) == .downloading(completed: 1, total: 2))
        #expect(manager.hasActiveDownloads(in: collection))
        let secondAttempt = try #require(manager.records.first(where: { $0.track.id == second.id })?.attempt)
        let secondStaged = temporary(); try Data([4, 5, 6]).write(to: secondStaged)
        transport.emit(.staged(secondAttempt, secondStaged, bytes: 3))
        #expect(await until { manager.records.first(where: { $0.track.id == second.id })?.state == .complete })
        #expect(manager.collectionDownloadState(for: [first, second]) == .downloaded)
        #expect(manager.collectionDownloadState(collectionID: collection.id) == .downloaded)
        #expect(!manager.hasActiveDownloads(in: collection))
        #expect(manager.trackDownloadState(for: second.id) == .complete)
    }
    @Test func downloadStateHelpersHandlePartialCancelledFailedAndMissingFiles() async throws {
        let root = temporary(); defer { try? FileManager.default.removeItem(at: root) }
        let transport = TestDownloadTransport()
        let manager = DownloadManager(store: DownloadFileStore(root: root), transport: transport, validate: { _ in true })
        await manager.activate(session(), client: client)
        let first = Track(id: "partial-first", title: "First", artistName: "Artist")
        let second = Track(id: "partial-second", title: "Second", artistName: "Artist")
        let third = Track(id: "failed-third", title: "Third", artistName: "Artist")
        let collection = DownloadCollection(source: .playlist(Playlist(id: "playlist-states", name: "Playlist")),
                                             tracks: [first, second])
        manager.enqueue([first, second], collection: collection)
        let firstAttempt = try #require(manager.records.first(where: { $0.track.id == first.id })?.attempt)
        let firstStaged = temporary(); try Data([1, 2, 3]).write(to: firstStaged)
        transport.emit(.staged(firstAttempt, firstStaged, bytes: 3))
        #expect(await until { manager.records.first(where: { $0.track.id == first.id })?.state == .complete })
        let secondRecord = try #require(manager.records.first(where: { $0.track.id == second.id }))
        manager.cancel(secondRecord.id)
        #expect(manager.trackDownloadState(for: second.id) == .cancelled)
        #expect(!manager.hasActiveDownloads(in: collection))
        #expect(manager.collectionDownloadState(for: [first, second]) == .partial(completed: 1, total: 2))
        #expect(manager.collectionDownloadState(collectionID: collection.id) == .partial(completed: 1, total: 2))
        manager.enqueue([third])
        let thirdAttempt = try #require(manager.records.first(where: { $0.track.id == third.id })?.attempt)
        transport.emit(.failed(thirdAttempt, unauthorized: false, retryable: false, retryAfter: nil))
        #expect(await until { manager.records.first(where: { $0.track.id == third.id })?.state == .failed })
        #expect(manager.trackDownloadState(for: third.id) == .failed)
        #expect(!manager.isTrackDownloaded(third.id))
        #expect(manager.collectionDownloadState(for: [third]) == .notDownloaded)
        #expect(manager.collectionDownloadState(for: [first, third]) == .partial(completed: 1, total: 2))
        #expect(manager.collectionDownloadState(for: []) == .notDownloaded)
        let local = try #require(manager.localURL(for: first))
        try FileManager.default.removeItem(at: local)
        await manager.refreshAvailability()
        #expect(manager.trackDownloadState(for: first.id) == nil)
        #expect(!manager.isTrackDownloaded(first.id))
        #expect(manager.collectionDownloadState(for: [first, second]) == .notDownloaded)
    }
}
