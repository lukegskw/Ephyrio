import Foundation
import JellyfinAPI
import Testing
@testable import JellyCore

private let lyricsClientInfo = ClientInfo(deviceName: "Test", deviceId: "dev", version: "1")

private func lyricsLibrary(
    _ host: String,
    subPath: String = "",
    onUnauthorized: (@Sendable (UserSession) -> Void)? = nil
) -> LibraryClient {
    let session = UserSession(
        serverURL: URL(string: "https://\(host)\(subPath)")!,
        serverID: "srv-1",
        userID: "user-1",
        userName: "lucas",
        accessToken: "secret-token-xyz"
    )
    return LibraryClient(
        session: session,
        client: lyricsClientInfo,
        urlSession: MockURLProtocol.makeSession(),
        onUnauthorized: onUnauthorized
    )
}

private final class MemoryLyricsCacheStore: LyricsCacheStore, @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String: TrackLyrics] = [:]
    private(set) var saveCount = 0

    init(_ initial: [String: TrackLyrics] = [:]) {
        self.entries = initial
    }

    func load(trackID: String) -> TrackLyrics? {
        lock.withLock { entries[trackID] }
    }

    func save(_ lyrics: TrackLyrics, for trackID: String) {
        lock.withLock {
            entries[trackID] = lyrics
            saveCount += 1
        }
    }

    func clearAll() {
        lock.withLock { entries.removeAll() }
    }

    var savedTrackIDs: Set<String> {
        lock.withLock { Set(entries.keys) }
    }
}

private final class FlagBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
}

private final class CounterBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    @discardableResult
    func increment() -> Int { lock.withLock { value += 1; return value } }
    var count: Int { lock.withLock { value } }
}

private final class LyricsGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuations: [(trackID: String, continuation: CheckedContinuation<TrackLyrics?, any Error>)] = []
    private var requested: [String] = []

    func fetch(_ trackID: String) async throws -> TrackLyrics? {
        lock.withLock { requested.append(trackID) }
        return try await withCheckedThrowingContinuation { continuation in
            lock.withLock {
                continuations.append((trackID: trackID, continuation: continuation))
            }
        }
    }

    var askedIDs: [String] { lock.withLock { requested } }
    var pendingCount: Int { lock.withLock { continuations.count } }

    func hasPending(trackID: String) -> Bool {
        lock.withLock { continuations.contains { $0.trackID == trackID } }
    }

    func finish(trackID: String, with result: Result<TrackLyrics?, any Error>) {
        let match: CheckedContinuation<TrackLyrics?, any Error>? = lock.withLock {
            guard let index = continuations.firstIndex(where: { $0.trackID == trackID }) else { return nil }
            return continuations.remove(at: index).continuation
        }
        guard let match else { return }
        switch result {
        case .success(let value): match.resume(returning: value)
        case .failure(let error): match.resume(throwing: error)
        }
    }
}

@MainActor
private func waitUntil(_ predicate: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    while !predicate(), ContinuousClock.now < deadline {
        try? await Task.sleep(for: .milliseconds(15))
    }
    return predicate()
}

@Suite struct TrackLyricsMappingTests {
    @Test func syncedDtoMapsTicksSortsStablyAndDropsBlanks() throws {
        let json = Data("""
        {
          "Lyrics": [
            { "Start": 35000000, "Text": "  Line two\\r  " },
            { "Start": 10000000, "Text": "First tie" },
            { "Start": 10000000, "Text": "Second tie" },
            { "Start": 20000000, "Text": "   " },
            { "Text": "Unstamped line ignored when synced" }
          ]
        }
        """.utf8)
        let dto = try JellyfinJSON.decoder().decode(LyricDto.self, from: json)
        let lyrics = try #require(TrackLyrics(dto))

        #expect(lyrics.isSynced)
        #expect(lyrics.lines.map(\.id) == [0, 1, 2])
        #expect(lyrics.lines.map(\.text) == ["First tie", "Second tie", "Line two"])
        #expect(lyrics.lines.map(\.startTime) == [1.0, 1.0, 3.5])
    }

    @Test func unsyncedDtoPreservesOrderAndHasNoActiveLine() throws {
        let json = Data("""
        {
          "Lyrics": [
            { "Text": "Verse one" },
            { "Text": "  \\r\\n " },
            { "Text": "Chorus" }
          ]
        }
        """.utf8)
        let dto = try JellyfinJSON.decoder().decode(LyricDto.self, from: json)
        let lyrics = try #require(TrackLyrics(dto))

        #expect(!lyrics.isSynced)
        #expect(lyrics.lines.map(\.id) == [0, 1])
        #expect(lyrics.lines.map(\.text) == ["Verse one", "Chorus"])
        #expect(lyrics.lines.allSatisfy { $0.startTime == nil })
        #expect(lyrics.activeLineIndex(at: 0) == nil)
        #expect(lyrics.activeLineIndex(at: 10) == nil)
    }

    @Test func emptyOrWhitespaceOnlyLyricsMapToNil() throws {
        let json = Data(#"{"Lyrics":[{"Text":"  "},{"Start":10000000,"Text":"\r\n"}]}"#.utf8)
        let dto = try JellyfinJSON.decoder().decode(LyricDto.self, from: json)
        #expect(TrackLyrics(dto) == nil)
        #expect(TrackLyrics(LyricDto(lyrics: nil)) == nil)
    }

    @Test func activeLineIndexTracksBoundaryAndEdgeValues() {
        let lyrics = TrackLyrics(lines: [
            LyricsLine(id: 0, startTime: 2.0, text: "First"),
            LyricsLine(id: 1, startTime: 5.0, text: "Second"),
            LyricsLine(id: 2, startTime: 5.0, text: "Tie"),
            LyricsLine(id: 3, startTime: 10.5, text: "Final"),
        ])

        #expect(lyrics.activeLineIndex(at: -1) == nil)
        #expect(lyrics.activeLineIndex(at: .nan) == nil)
        #expect(lyrics.activeLineIndex(at: .infinity) == nil)
        #expect(lyrics.activeLineIndex(at: 0.0) == nil)
        #expect(lyrics.activeLineIndex(at: 1.99) == nil)
        #expect(lyrics.activeLineIndex(at: 2.0) == 0)
        #expect(lyrics.activeLineIndex(at: 4.99) == 0)
        #expect(lyrics.activeLineIndex(at: 5.0) == 2)
        #expect(lyrics.activeLineIndex(at: 10.49) == 2)
        #expect(lyrics.activeLineIndex(at: 10.5) == 3)
        #expect(lyrics.activeLineIndex(at: 400.0) == 3)
    }
}

@Suite struct LyricsClientTests {
    @Test func fetchesLyricsWithAuthAndSubPath() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "lyrics-ok.test") { request in
            recorder.record(request)
            let payload = Data(#"{"Lyrics":[{"Start":25000000,"Text":"Hello world"}]}"#.utf8)
            return (httpResponse(request.url, status: 200), payload)
        }

        let lyrics = try #require(try await lyricsLibrary("lyrics-ok.test", subPath: "/jellyfin").lyrics(trackID: "a/b"))

        #expect(lyrics.isSynced)
        #expect(lyrics.lines == [LyricsLine(id: 0, startTime: 2.5, text: "Hello world")])
        let recorded = try #require(recorder.recorded.first)
        #expect(recorded.method == "GET")
        #expect(recorded.url?.absoluteString == "https://lyrics-ok.test/jellyfin/Audio/a%2Fb/Lyrics")
        #expect(recorded.headers["Authorization"]?.contains("secret-token-xyz") == true)
    }

    @Test func returnsNilOnNotFoundWithoutRetrying() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "lyrics-404.test") { request in
            recorder.record(request)
            return (httpResponse(request.url, status: 404), Data())
        }

        let lyrics = try await lyricsLibrary("lyrics-404.test").lyrics(trackID: "missing")
        #expect(lyrics == nil)
        #expect(recorder.recorded.count == 1)
    }

    @Test func unauthorizedInvokesRejectionHandler() async {
        let rejected = FlagBox()
        MockURLProtocol.register(host: "lyrics-401.test") { request in
            (httpResponse(request.url, status: 401), Data())
        }

        let client = lyricsLibrary("lyrics-401.test") { _ in rejected.set() }
        await #expect(throws: LibraryError.unauthorized) {
            _ = try await client.lyrics(trackID: "track-1")
        }
        #expect(rejected.isSet)
    }

    @Test func malformedJsonThrowsInvalidResponse() async {
        MockURLProtocol.register(host: "lyrics-bad-json.test") { request in
            (httpResponse(request.url, status: 200), Data("not json".utf8))
        }

        await #expect(throws: LibraryError.invalidResponse) {
            _ = try await lyricsLibrary("lyrics-bad-json.test").lyrics(trackID: "track-1")
        }
    }
}

@Suite struct FileLyricsCacheStoreTests {
    private func makeTempDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("ephyrio-lyrics-tests-\(UUID().uuidString)", isDirectory: true)
    }

    @Test func roundTripsSyncedAndUnsyncedLyricsIsolatedPerAccount() throws {
        let base = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: base) }

        let serverA = URL(string: "https://a.test")!
        let serverB = URL(string: "https://b.test")!
        let storeA = FileLyricsCacheStore(directoryURL: FileLyricsCacheStore.directoryURL(serverURL: serverA, userID: "u1", baseDirectory: base))
        let storeB = FileLyricsCacheStore(directoryURL: FileLyricsCacheStore.directoryURL(serverURL: serverB, userID: "u1", baseDirectory: base))

        let synced = TrackLyrics(lines: [LyricsLine(id: 0, startTime: 4.25, text: "Synced line")])
        let unsynced = TrackLyrics(lines: [LyricsLine(id: 0, startTime: nil, text: "Plain line")])

        storeA.save(synced, for: "folder/track-1")
        storeA.save(unsynced, for: "track-2")

        #expect(storeA.load(trackID: "folder/track-1") == synced)
        #expect(storeA.load(trackID: "track-2") == unsynced)
        #expect(storeB.load(trackID: "folder/track-1") == nil)

        storeA.clearAll()
        #expect(storeA.load(trackID: "folder/track-1") == nil)
        #expect(storeA.load(trackID: "track-2") == nil)
    }

    @Test func corruptOrWrongVersionFileIsIgnoredAndRemoved() throws {
        let base = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: base) }

        let store = FileLyricsCacheStore(directoryURL: base)
        let url = store.fileURL(for: "bad-track")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        try Data(#"{"version":99,"lyrics":{"lines":[]}}"#.utf8).write(to: url)

        #expect(store.load(trackID: "bad-track") == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))

        try Data("corrupt".utf8).write(to: url)
        #expect(store.load(trackID: "bad-track") == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}

@Suite @MainActor struct LyricsModelTests {
    @Test func loadsFromServerThenServesFromMemoryAndDiskWithoutRefetch() async throws {
        let store = MemoryLyricsCacheStore()
        let expected = TrackLyrics(lines: [LyricsLine(id: 0, startTime: 1.5, text: "Line one")])
        let fetchCalls = CounterBox()
        let model = LyricsModel(cache: store) { _ in
            fetchCalls.increment()
            return expected
        }

        model.load(for: "t1")
        try #require(await waitUntil { model.state == .loaded(trackID: "t1", expected) })
        #expect(fetchCalls.count == 1)
        #expect(store.savedTrackIDs == ["t1"])

        // Switching away and back hits memory cache without calling fetch.
        model.load(for: nil)
        #expect(model.state == .idle)
        model.load(for: "t1")
        #expect(model.state == .loaded(trackID: "t1", expected))
        #expect(fetchCalls.count == 1)

        // A new model instance (e.g. cold launch / offline) hits the disk cache immediately.
        let secondModelFetches = CounterBox()
        let secondModel = LyricsModel(cache: store) { _ in
            secondModelFetches.increment()
            return nil
        }
        secondModel.load(for: "t1")
        #expect(secondModel.state == .loaded(trackID: "t1", expected))
        #expect(secondModelFetches.count == 0)
    }

    @Test func unavailableIsCachedInMemoryOnlyAndRetryRefetches() async throws {
        let store = MemoryLyricsCacheStore()
        let updated = TrackLyrics(lines: [LyricsLine(id: 0, startTime: 3.0, text: "Added later")])
        let calls = CounterBox()
        let model = LyricsModel(cache: store) { _ in
            calls.increment() == 1 ? nil : updated
        }

        model.load(for: "t1")
        try #require(await waitUntil { model.state == .unavailable(trackID: "t1") })
        #expect(store.savedTrackIDs.isEmpty)

        // Re-loading within the same session keeps the memory-cached unavailable result.
        model.load(for: nil)
        model.load(for: "t1")
        #expect(model.state == .unavailable(trackID: "t1"))
        #expect(calls.count == 1)

        // Explicit retry bypasses memory cache and fetches updated lyrics.
        model.retry()
        try #require(await waitUntil { model.state == .loaded(trackID: "t1", updated) })
        #expect(calls.count == 2)
        #expect(store.savedTrackIDs == ["t1"])
    }

    @Test func staleLateResponseNeverOverwritesNewerTrack() async throws {
        let gate = LyricsGate()
        let model = LyricsModel(cache: MemoryLyricsCacheStore()) { id in
            try await gate.fetch(id)
        }
        let oldLyrics = TrackLyrics(lines: [LyricsLine(id: 0, startTime: 1.0, text: "Old track")])
        let newLyrics = TrackLyrics(lines: [LyricsLine(id: 0, startTime: 2.0, text: "New track")])

        model.load(for: "t-old")
        try #require(await waitUntil { gate.hasPending(trackID: "t-old") })

        model.load(for: "t-new")
        try #require(await waitUntil { gate.hasPending(trackID: "t-new") })

        gate.finish(trackID: "t-new", with: .success(newLyrics))
        try #require(await waitUntil { model.state == .loaded(trackID: "t-new", newLyrics) })

        // Even though t-old resolves after t-new without honoring cancellation, generation guards discard it.
        gate.finish(trackID: "t-old", with: .success(oldLyrics))
        await Task.yield()
        #expect(model.state == .loaded(trackID: "t-new", newLyrics))
    }

    @Test func invalidateRejectsLateResponsesAndFutureLoads() async throws {
        let gate = LyricsGate()
        let model = LyricsModel(cache: MemoryLyricsCacheStore()) { id in
            try await gate.fetch(id)
        }

        model.load(for: "t1")
        try #require(await waitUntil { gate.hasPending(trackID: "t1") })

        model.invalidate()
        #expect(model.state == .idle)

        gate.finish(trackID: "t1", with: .success(TrackLyrics(lines: [LyricsLine(id: 0, startTime: 1.0, text: "Late")])))
        await Task.yield()
        #expect(model.state == .idle)

        model.load(for: "t2")
        #expect(model.state == .idle)
        #expect(gate.askedIDs == ["t1"])
    }

    @Test func failedFetchIsCredentialSafeAndRecoverableViaRetry() async throws {
        let sample = TrackLyrics(lines: [LyricsLine(id: 0, startTime: 0.5, text: "Recovered")])
        let attempt = CounterBox()
        let model = LyricsModel(cache: MemoryLyricsCacheStore()) { _ in
            if attempt.increment() == 1 {
                throw LibraryError.unreachable(.notConnectedToInternet)
            }
            return sample
        }

        model.load(for: "t1")
        try #require(await waitUntil {
            if case .failed("t1", _) = model.state { return true }
            return false
        })

        guard case .failed(_, let message) = model.state else {
            Issue.record("Expected failed state")
            return
        }
        #expect(!message.isEmpty)
        #expect(!message.contains("http"))
        #expect(!message.contains("token"))

        model.retry()
        try #require(await waitUntil { model.state == .loaded(trackID: "t1", sample) })
        #expect(attempt.count == 2)
    }

    @Test func clearCacheRemovesMemoryAndDiskEntries() async throws {
        let store = MemoryLyricsCacheStore()
        let calls = CounterBox()
        let sample = TrackLyrics(lines: [LyricsLine(id: 0, startTime: 1.0, text: "Cached")])
        let model = LyricsModel(cache: store) { _ in
            calls.increment()
            return sample
        }

        model.load(for: "t1")
        try #require(await waitUntil { model.state == .loaded(trackID: "t1", sample) })

        model.clearCache()
        #expect(model.state == .idle)
        #expect(store.savedTrackIDs.isEmpty)

        model.load(for: "t1")
        try #require(await waitUntil { calls.count == 2 && model.state == .loaded(trackID: "t1", sample) })
    }
}
