import Foundation
import Testing
@testable import JellyCore

private let remoteClientInfo = ClientInfo(deviceName: "Test", deviceId: "dev-1", version: "1")

private func remoteSession(_ host: String, token: String = "tok") -> UserSession {
    UserSession(serverURL: URL(string: "https://\(host)/jellyfin")!, serverID: "s", userID: "user-1", userName: "lucas", accessToken: token)
}

private func remoteQuery(_ url: URL?) -> [String: String] {
    guard let url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return [:] }
    return (components.queryItems ?? []).reduce(into: [String: String]()) { $0[$1.name] = $1.value ?? "" }
}

private func remotePercentEncodedPath(_ url: URL?) -> String? {
    guard let url else { return nil }
    return URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath
}

private func remoteTrack(_ id: String, duration: TimeInterval = 200) -> Track {
    Track(id: id, title: "Song \(id)", artistName: "Artist", artists: [], albumArtistName: nil, album: nil,
          trackNumber: nil, discNumber: nil, duration: duration, year: nil, genres: [], container: nil,
          isFavorite: false, playCount: 0, image: nil)
}

@MainActor
private func eventually(_ timeout: TimeInterval = 2, _ condition: @MainActor () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}

@Suite struct RemoteControlParserTests {
    @Test func keepAliveAndForceKeepAlive() {
        #expect(RemoteControlParser.parse(Data(#"{"MessageType":"KeepAlive"}"#.utf8)) == .keepAlive)
        #expect(RemoteControlParser.parse(Data(#"{"MessageType":"ForceKeepAlive","Data":0}"#.utf8)) == .keepAlive)
        #expect(RemoteControlParser.parse(Data(#"{"MessageType":"ForceKeepAlive"}"#.utf8)) == .keepAlive)
        #expect(RemoteControlParser.parse(Data(#"{"MessageType":"ForceKeepAlive","Data":60}"#.utf8)) == .forceKeepAlive(intervalSeconds: 60))
    }

    @Test func playCommands() throws {
        let playNow = Data(#"{"MessageType":"Play","Data":{"PlayCommand":"PlayNow","ItemIds":["a","","b"],"StartIndex":2,"StartPositionTicks":25000000}}"#.utf8)
        #expect(RemoteControlParser.parse(playNow) == .play(command: .playNow, itemIDs: ["a", "b"], startIndex: 2, startPositionSeconds: 2.5))

        let playNext = Data(#"{"MessageType":"Play","Data":{"PlayCommand":"PlayNext","ItemIds":["x"]}}"#.utf8)
        #expect(RemoteControlParser.parse(playNext) == .play(command: .playNext, itemIDs: ["x"], startIndex: nil, startPositionSeconds: nil))

        let playLast = Data(#"{"MessageType":"Play","Data":{"PlayCommand":"PlayLast","ItemIds":["y","z"],"StartPositionTicks":12500000}}"#.utf8)
        #expect(RemoteControlParser.parse(playLast) == .play(command: .playLast, itemIDs: ["y", "z"], startIndex: nil, startPositionSeconds: 1.25))

        let empty = Data(#"{"MessageType":"Play","Data":{"PlayCommand":"PlayNow","ItemIds":[]}}"#.utf8)
        #expect(RemoteControlParser.parse(empty) == nil)

        let unknown = Data(#"{"MessageType":"Play","Data":{"PlayCommand":"PlayLater","ItemIds":["a"]}}"#.utf8)
        #expect(RemoteControlParser.parse(unknown) == nil)

        let missing = Data(#"{"MessageType":"Play","Data":{"ItemIds":["a"]}}"#.utf8)
        #expect(RemoteControlParser.parse(missing) == nil)
    }

    @Test func playstateCommands() {
        #expect(RemoteControlParser.parse(Data(#"{"MessageType":"Playstate","Data":{"Command":"PlayPause"}}"#.utf8)) == .playstate(command: .playPause, seekSeconds: nil))
        #expect(RemoteControlParser.parse(Data(#"{"MessageType":"Playstate","Data":{"Command":"Pause"}}"#.utf8)) == .playstate(command: .pause, seekSeconds: nil))
        #expect(RemoteControlParser.parse(Data(#"{"MessageType":"Playstate","Data":{"Command":"Unpause"}}"#.utf8)) == .playstate(command: .unpause, seekSeconds: nil))
        #expect(RemoteControlParser.parse(Data(#"{"MessageType":"Playstate","Data":{"Command":"Stop"}}"#.utf8)) == .playstate(command: .stop, seekSeconds: nil))
        #expect(RemoteControlParser.parse(Data(#"{"MessageType":"Playstate","Data":{"Command":"NextTrack"}}"#.utf8)) == .playstate(command: .nextTrack, seekSeconds: nil))
        #expect(RemoteControlParser.parse(Data(#"{"MessageType":"Playstate","Data":{"Command":"PreviousTrack"}}"#.utf8)) == .playstate(command: .previousTrack, seekSeconds: nil))
        #expect(RemoteControlParser.parse(Data(#"{"MessageType":"Playstate","Data":{"Command":"Seek","SeekPositionTicks":125000000}}"#.utf8)) == .playstate(command: .seek, seekSeconds: 12.5))
        #expect(RemoteControlParser.parse(Data(#"{"MessageType":"Playstate","Data":{"Command":"Rewind"}}"#.utf8)) == nil)
    }

    @Test func unknownMalformedOrMissingDataReturnsNil() {
        #expect(RemoteControlParser.parse(Data()) == nil)
        #expect(RemoteControlParser.parse(Data("not json".utf8)) == nil)
        #expect(RemoteControlParser.parse(Data(#"{"MessageType":"Unknown"}"#.utf8)) == nil)
        #expect(RemoteControlParser.parse(Data(#"{"MessageType":"Play"}"#.utf8)) == nil)
        #expect(RemoteControlParser.parse(Data(#"{"MessageType":"Playstate"}"#.utf8)) == nil)
        #expect(RemoteControlParser.parse(Data(#"{"MessageType":42}"#.utf8)) == nil)
    }
}

@Suite struct RemoteSessionClientTests {
    private func client(_ host: String, token: String = "tok") -> RemoteSessionClient {
        RemoteSessionClient(session: remoteSession(host, token: token), client: remoteClientInfo, urlSession: MockURLProtocol.makeSession())
    }

    @Test func reportCapabilitiesPostsFullCapabilities() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "remote-cap.test") { request in
            recorder.record(request)
            return (httpResponse(request.url), Data())
        }

        try await client("remote-cap.test").reportCapabilities()

        let sent = try #require(recorder.recorded.first)
        #expect(sent.method == "POST")
        #expect(sent.url?.path == "/jellyfin/Sessions/Capabilities/Full")
        #expect(sent.headers["Authorization"] == remoteClientInfo.authorizationHeader(token: "tok"))
        let payload = try #require(try JSONSerialization.jsonObject(with: sent.body) as? [String: Any])
        #expect(payload["PlayableMediaTypes"] as? [String] == ["Audio"])
        #expect(payload["SupportsMediaControl"] as? Bool == true)
        #expect(payload["SupportsPersistentIdentifier"] as? Bool == true)
        #expect(payload["SupportedCommands"] as? [String] == ["PlayState", "PlayNext", "PlayMediaSource", "Play"])
    }

    @Test func controllableSessionsFiltersMapsAndSorts() async throws {
        let recorder = FullRequestRecorder()
        let body = """
        [
          {"Id":"sess-tv","DeviceId":"tv-device","DeviceName":"Zeta TV","Client":"Ephyrio","UserName":"lucas","SupportsMediaControl":true,"PlayableMediaTypes":["Audio"],"NowPlayingItem":{"Name":"Song Two","Artists":["Artist B"],"AlbumArtist":"Album Artist"},"PlayState":{"IsPaused":true}},
          {"Id":"sess-mac","DeviceId":"mac-device","DeviceName":"alpha Mac","Client":"Jellyfin Web","SupportsMediaControl":true,"PlayableMediaTypes":[]},
          {"Id":"sess-own","DeviceId":"dev-1","DeviceName":"My iPhone","Client":"Ephyrio","SupportsMediaControl":true,"PlayableMediaTypes":["Audio"]},
          {"Id":"sess-no-control","DeviceId":"other","DeviceName":"Speakers","Client":"Ephyrio","SupportsMediaControl":false,"PlayableMediaTypes":["Audio"]},
          {"Id":"sess-video","DeviceId":"video","DeviceName":"Video TV","Client":"Ephyrio","SupportsMediaControl":true,"PlayableMediaTypes":["Video"]},
          {"Id":"","DeviceId":"blank","DeviceName":"Blank","Client":"Ephyrio","SupportsMediaControl":true}
        ]
        """
        MockURLProtocol.register(host: "remote-sessions.test") { request in
            recorder.record(request)
            return (httpResponse(request.url), Data(body.utf8))
        }

        let sessions = try await client("remote-sessions.test").controllableSessions()

        #expect(sessions.map(\.id) == ["sess-mac", "sess-tv"])
        let mac = try #require(sessions.first)
        #expect(mac.deviceID == "mac-device")
        #expect(mac.deviceName == "alpha Mac")
        #expect(mac.clientName == "Jellyfin Web")
        #expect(mac.userName == nil)
        #expect(mac.supportsMediaControl)
        #expect(mac.nowPlayingTitle == nil)
        #expect(mac.nowPlayingArtist == nil)
        #expect(!mac.isPaused)

        let tv = sessions[1]
        #expect(tv.id == "sess-tv")
        #expect(tv.deviceID == "tv-device")
        #expect(tv.userName == "lucas")
        #expect(tv.nowPlayingTitle == "Song Two")
        #expect(tv.nowPlayingArtist == "Artist B")
        #expect(tv.isPaused)

        let sent = try #require(recorder.recorded.first)
        #expect(sent.method == "GET")
        #expect(sent.url?.path == "/jellyfin/Sessions")
        #expect(remoteQuery(sent.url) == ["controllableByUserId": "user-1", "activeWithinSeconds": "300"])
        #expect(sent.headers["Authorization"] == remoteClientInfo.authorizationHeader(token: "tok"))
    }

    @Test func controllableSessionsAcceptsResilientFieldVariants() async throws {
        let body = """
        [
          {"Id":"sess-remote","DeviceId":"remote-device","DeviceName":"Remote Device","Client":"Ephyrio","SupportsRemoteControl":true,"PlayableMediaTypes":["Audio"]},
          {"Id":"sess-cap","DeviceId":"cap-device","DeviceName":"Capability Device","Client":"Ephyrio","Capabilities":{"SupportsMediaControl":true,"PlayableMediaTypes":["Audio"]}},
          {"Id":"sess-video-cap","DeviceId":"cap-video","DeviceName":"Video Cap","Client":"Ephyrio","SupportsMediaControl":true,"Capabilities":{"PlayableMediaTypes":["Video"]}},
          {"Id":"sess-unrelated","DeviceId":"unrelated","DeviceName":"Unrelated","Client":"Other","SupportedCommands":[{"Name":"FutureCommand"}],"SupportsMediaControl":false,"PlayableMediaTypes":["Video"],"Extra":{"Nested":[1,2,3]}},
          {"Id":"sess-unknown-enum","DeviceId":"unknown-enum","DeviceName":"Unknown Enum","Client":"Other","SupportedCommands":["FutureCommand"],"SupportsMediaControl":true,"PlayableMediaTypes":["Audio"]}
        ]
        """
        MockURLProtocol.register(host: "remote-resilient.test") { request in
            (httpResponse(request.url), Data(body.utf8))
        }

        let sessions = try await client("remote-resilient.test").controllableSessions()

        #expect(sessions.map(\.id) == ["sess-cap", "sess-remote", "sess-unknown-enum"])
    }

    @Test func webSocketRequestIncludesAuthorizationAndQuery() throws {
        let request = try #require(client("remote-ws-request.test", token: "tok+en").webSocketRequest())
        #expect(request.url?.scheme == "wss")
        #expect(remoteQuery(request.url) == ["api_key": "tok+en", "deviceId": "dev-1"])
        #expect(request.value(forHTTPHeaderField: "Authorization") == remoteClientInfo.authorizationHeader(token: "tok+en"))

        let unsupported = RemoteSessionClient(
            session: UserSession(serverURL: URL(string: "ftp://nas.local/jellyfin")!, serverID: "s", userID: "u", userName: "n", accessToken: "tok"),
            client: remoteClientInfo
        )
        #expect(unsupported.webSocketRequest() == nil)
    }

    @Test func sendPlayBuildsQueryAndOmitsOptionalValues() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "remote-play.test") { request in
            recorder.record(request)
            return (httpResponse(request.url), Data())
        }
        let client = client("remote-play.test")

        try await client.sendPlay(sessionID: "sess/id", itemIDs: ["a", "", "b"], command: .playNow, startIndex: 2, startPositionSeconds: 2.5)
        try await client.sendPlay(sessionID: "sess/id", itemIDs: ["a"], command: .playNext, startIndex: -1, startPositionSeconds: 0)

        #expect(recorder.recorded.count == 2)
        let first = try #require(recorder.recorded.first)
        #expect(first.method == "POST")
        #expect(remotePercentEncodedPath(first.url) == "/jellyfin/Sessions/sess%2Fid/Playing")
        #expect(remoteQuery(first.url) == [
            "playCommand": "PlayNow",
            "itemIds": "a,b",
            "startIndex": "2",
            "startPositionTicks": "25000000",
        ])
        let second = try #require(recorder.recorded.last)
        #expect(remoteQuery(second.url) == ["playCommand": "PlayNext", "itemIds": "a"])
    }

    @Test func sendPlayCapsAt200ItemsAndRejectsEmptyInputs() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "remote-play-cap.test") { request in
            recorder.record(request)
            return (httpResponse(request.url), Data())
        }
        let client = client("remote-play-cap.test")
        let many = (0..<205).map { "id\($0)" }

        try await client.sendPlay(sessionID: "sess", itemIDs: many)

        let sent = try #require(recorder.recorded.first)
        let ids = try #require(remoteQuery(sent.url)["itemIds"]).split(separator: ",").map(String.init)
        #expect(ids.count == 200)
        #expect(ids.first == "id0")
        #expect(ids.last == "id199")

        await #expect(throws: LibraryError.invalidResponse) {
            try await client.sendPlay(sessionID: "sess", itemIDs: ["", ""])
        }
        await #expect(throws: LibraryError.invalidResponse) {
            try await client.sendPlay(sessionID: "", itemIDs: ["a"])
        }
        #expect(recorder.recorded.count == 1)
    }

    @Test func sendPlaystateBuildsPathAndSeekQuery() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "remote-state.test") { request in
            recorder.record(request)
            return (httpResponse(request.url), Data())
        }
        let client = client("remote-state.test")

        try await client.sendPlaystate(sessionID: "sess-1", command: .seek, seekSeconds: 12.5)
        try await client.sendPlaystate(sessionID: "sess-1", command: .pause, seekSeconds: 30)

        #expect(recorder.recorded.count == 2)
        let seek = try #require(recorder.recorded.first)
        #expect(seek.method == "POST")
        #expect(seek.url?.path == "/jellyfin/Sessions/sess-1/Playing/Seek")
        #expect(remoteQuery(seek.url) == ["controllingUserId": "user-1", "seekPositionTicks": "125000000"])
        let pause = try #require(recorder.recorded.last)
        #expect(pause.url?.path == "/jellyfin/Sessions/sess-1/Playing/Pause")
        #expect(remoteQuery(pause.url) == ["controllingUserId": "user-1"])

        await #expect(throws: LibraryError.invalidResponse) {
            try await client.sendPlaystate(sessionID: "", command: .stop)
        }
    }

    @Test func webSocketURLMapsSchemeAndPreservesSubPath() throws {
        let https = client("remote-ws.test", token: "tok+en")
        let secure = try #require(https.webSocketURL())
        #expect(secure.scheme == "wss")
        #expect(secure.host == "remote-ws.test")
        #expect(remotePercentEncodedPath(secure) == "/jellyfin/socket")
        #expect(URLComponents(url: secure, resolvingAgainstBaseURL: false)?.percentEncodedQuery == "api_key=tok%2Ben&deviceId=dev-1")

        let httpClient = RemoteSessionClient(
            session: UserSession(serverURL: URL(string: "http://nas.local:8096/jellyfin///")!, serverID: "s", userID: "u", userName: "n", accessToken: "tok"),
            client: remoteClientInfo
        )
        let insecure = try #require(httpClient.webSocketURL())
        #expect(insecure.scheme == "ws")
        #expect(remotePercentEncodedPath(insecure) == "/jellyfin/socket")
        #expect(URLComponents(url: insecure, resolvingAgainstBaseURL: false)?.percentEncodedQuery == "api_key=tok&deviceId=dev-1")

        let unsupported = RemoteSessionClient(
            session: UserSession(serverURL: URL(string: "ftp://nas.local/jellyfin")!, serverID: "s", userID: "u", userName: "n", accessToken: "tok"),
            client: remoteClientInfo
        )
        #expect(unsupported.webSocketURL() == nil)
    }
}

@Suite struct RemoteLibraryTracksTests {
    private func library(_ host: String) -> LibraryClient {
        LibraryClient(session: remoteSession(host), client: remoteClientInfo, urlSession: MockURLProtocol.makeSession())
    }

    @Test func tracksPreservesRequestedOrderAndDuplicates() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "remote-tracks.test") { request in
            recorder.record(request)
            let requested = (remoteQuery(request.url)["Ids"] ?? "").split(separator: ",").map(String.init)
            let known = Set(["a", "b"])
            let items = requested.filter { known.contains($0) }.reversed().map { id -> [String: String] in
                ["Id": id, "Name": "Song \(id)", "Type": "Audio"]
            }
            let data = try JSONSerialization.data(withJSONObject: ["Items": items, "TotalRecordCount": items.count])
            return (httpResponse(request.url), data)
        }

        let tracks = try await library("remote-tracks.test").tracks(ids: ["b", "a", "b", "missing", ""])

        #expect(tracks.map(\.id) == ["b", "a", "b"])
        let sent = try #require(recorder.recorded.first)
        #expect(sent.method == "GET")
        #expect(sent.url?.path == "/jellyfin/Items")
        #expect(remoteQuery(sent.url)["IncludeItemTypes"] == "Audio")
        #expect(remoteQuery(sent.url)["Ids"] == "b,a,missing")
    }

    @Test func tracksRejectsEmptyRequestsAndChunksLargeIDLists() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "remote-tracks-chunk.test") { request in
            recorder.record(request)
            let requested = (remoteQuery(request.url)["Ids"] ?? "").split(separator: ",").map(String.init)
            let items = requested.map { id -> [String: String] in ["Id": id, "Name": "Song \(id)", "Type": "Audio"] }
            let data = try JSONSerialization.data(withJSONObject: ["Items": items, "TotalRecordCount": items.count])
            return (httpResponse(request.url), data)
        }
        let library = library("remote-tracks-chunk.test")

        #expect(try await library.tracks(ids: []).isEmpty)
        #expect(try await library.tracks(ids: ["", ""]).isEmpty)
        #expect(recorder.recorded.isEmpty)

        let ids = (0..<101).map { "id\($0)" }
        let tracks = try await library.tracks(ids: ids)
        #expect(tracks.map(\.id) == ids)
        #expect(recorder.recorded.count == 2)
        let chunkCounts = recorder.recorded.map { remoteQuery($0.url)["Ids"]?.split(separator: ",").count ?? 0 }
        #expect(chunkCounts == [100, 1])
    }
}

private final class TestRemoteSocketTransport: RemoteSocketTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: AsyncStream<Data>.Continuation?
    private var connectedRequests: [URLRequest] = []
    private var sentTexts: [String] = []
    private var disconnectCount = 0

    var requests: [URLRequest] { lock.withLock { connectedRequests } }
    var urls: [URL] { lock.withLock { connectedRequests.compactMap(\.url) } }
    var sent: [String] { lock.withLock { sentTexts } }
    var disconnects: Int { lock.withLock { disconnectCount } }

    func connect(request: URLRequest) -> AsyncStream<Data> {
        AsyncStream { continuation in
            lock.withLock {
                connectedRequests.append(request)
                self.continuation = continuation
            }
        }
    }

    func send(_ data: Data) {
        let current = lock.withLock { continuation }
        current?.yield(data)
    }

    func sendText(_ text: String) async {
        lock.withLock { sentTexts.append(text) }
    }

    func disconnect() async {
        lock.withLock { disconnectCount += 1 }
    }
}

@MainActor
private final class RemoteTestBackend: PlaybackBackend {
    var volume: Float = 1
    var onEvent: (@MainActor (PlaybackEvent) -> Void)?
    private(set) var loads = 0
    private(set) var plays = 0
    private(set) var pauses = 0
    private(set) var stops = 0
    private(set) var seeks: [TimeInterval] = []

    func load(current: URL, next: URL?, autoplay: Bool) { loads += 1 }
    func setNext(_ url: URL?) {}
    func play() { plays += 1 }
    func pause() { pauses += 1 }
    func seek(to seconds: TimeInterval) async { seeks.append(seconds) }
    func stop() { stops += 1 }
}

@MainActor
private final class RemoteReceiverHarness {
    let transport: TestRemoteSocketTransport
    let backend: RemoteTestBackend
    let player: PlayerEngine
    let receiver: RemoteControlReceiver
    private var reported = 0

    init(
        tracks: [String: Track],
        keepAliveInterval: TimeInterval = 30,
        request: URLRequest = URLRequest(url: URL(string: "wss://remote.invalid/socket")!)
    ) {
        let backend = RemoteTestBackend()
        self.backend = backend
        let player = PlayerEngine(backend: backend) { URL(string: "https://remote.invalid/\($0.id)") }
        self.player = player
        let transport = TestRemoteSocketTransport()
        self.transport = transport
        let receiver = RemoteControlReceiver(transport: transport, keepAliveInterval: keepAliveInterval, reconnectDelay: { _ in throw CancellationError() })
        self.receiver = receiver
        receiver.start(
            reportCapabilities: { [weak self] in await self?.noteReport() },
            webSocketRequest: { request },
            loadTracks: { ids in ids.compactMap { tracks[$0] } },
            player: player
        )
    }

    var reportCount: Int { reported }

    func noteReport() { reported += 1 }

    func waitUntilConnected() async -> Bool {
        await eventually { self.transport.urls.count == 1 && self.receiver.isConnected }
    }

    func send(_ json: String) {
        transport.send(Data(json.utf8))
    }
}

@MainActor
@Suite struct RemoteControlReceiverTests {
    private let catalog: [String: Track] = [
        "a": remoteTrack("a"),
        "b": remoteTrack("b"),
        "c": remoteTrack("c"),
    ]

    @Test func playNowLoadsQueueSeeksAndPlays() async {
        let harness = RemoteReceiverHarness(tracks: catalog)
        #expect(await harness.waitUntilConnected())
        #expect(await eventually { harness.reportCount == 2 })
        #expect(harness.transport.urls.first?.absoluteString == "wss://remote.invalid/socket")

        harness.send(#"{"MessageType":"Play","Data":{"PlayCommand":"PlayNow","ItemIds":["a","b"],"StartIndex":1,"StartPositionTicks":25000000}}"#)
        #expect(await eventually { harness.player.currentTrack?.id == "b" && harness.player.elapsed == 2.5 })
        #expect(harness.player.queue.map(\.id) == ["a", "b"])
        #expect(harness.player.currentIndex == 1)
        #expect(harness.player.isPlaying)
        #expect(harness.backend.loads == 1)
        #expect(harness.backend.seeks == [2.5])
    }

    @Test func playNextAndPlayLastEditTheQueue() async {
        let harness = RemoteReceiverHarness(tracks: catalog)
        #expect(await harness.waitUntilConnected())
        harness.player.play([remoteTrack("x")])

        harness.send(#"{"MessageType":"Play","Data":{"PlayCommand":"PlayNext","ItemIds":["a"]}}"#)
        #expect(await eventually { harness.player.queue.map(\.id) == ["x", "a"] })

        harness.send(#"{"MessageType":"Play","Data":{"PlayCommand":"PlayLast","ItemIds":["b","c"]}}"#)
        #expect(await eventually { harness.player.queue.map(\.id) == ["x", "a", "b", "c"] })
        #expect(harness.player.currentTrack?.id == "x")
        #expect(harness.player.isPlaying)
    }

    @Test func playstatePauseUnpauseAndPlayPause() async {
        let harness = RemoteReceiverHarness(tracks: catalog)
        #expect(await harness.waitUntilConnected())
        harness.player.play([remoteTrack("a"), remoteTrack("b")])

        harness.send(#"{"MessageType":"Playstate","Data":{"Command":"Pause"}}"#)
        #expect(await eventually { !harness.player.isPlaying })

        harness.send(#"{"MessageType":"Playstate","Data":{"Command":"Unpause"}}"#)
        #expect(await eventually { harness.player.isPlaying })

        harness.send(#"{"MessageType":"Playstate","Data":{"Command":"PlayPause"}}"#)
        #expect(await eventually { !harness.player.isPlaying })

        harness.send(#"{"MessageType":"Playstate","Data":{"Command":"PlayPause"}}"#)
        #expect(await eventually { harness.player.isPlaying })
    }

    @Test func playstateNextPreviousSeekAndStop() async {
        let harness = RemoteReceiverHarness(tracks: catalog)
        #expect(await harness.waitUntilConnected())
        harness.player.play([remoteTrack("a"), remoteTrack("b"), remoteTrack("c")])

        harness.send(#"{"MessageType":"Playstate","Data":{"Command":"NextTrack"}}"#)
        #expect(await eventually { harness.player.currentTrack?.id == "b" })

        harness.send(#"{"MessageType":"Playstate","Data":{"Command":"PreviousTrack"}}"#)
        #expect(await eventually { harness.player.currentTrack?.id == "a" })

        harness.send(#"{"MessageType":"Playstate","Data":{"Command":"Seek","SeekPositionTicks":50000000}}"#)
        #expect(await eventually { harness.player.elapsed == 5 })
        #expect(harness.backend.seeks.contains(5))

        harness.send(#"{"MessageType":"Playstate","Data":{"Command":"Stop"}}"#)
        #expect(await eventually { harness.player.currentTrack == nil && harness.player.queue.isEmpty })
        #expect(!harness.player.isPlaying)
        #expect(harness.backend.stops >= 1)
    }

    @Test func keepAliveRepliesToTheServer() async {
        let harness = RemoteReceiverHarness(tracks: catalog)
        #expect(await harness.waitUntilConnected())
        #expect(await eventually { harness.transport.sent.count == 1 })
        let baseline = harness.transport.sent.count

        harness.send(#"{"MessageType":"KeepAlive"}"#)
        #expect(await eventually { harness.transport.sent.count == baseline + 1 })
        harness.send(#"{"MessageType":"ForceKeepAlive","Data":60}"#)
        #expect(await eventually { harness.transport.sent.count == baseline + 2 && harness.reportCount == 3 })
        #expect(harness.transport.sent.allSatisfy { $0 == #"{"MessageType":"KeepAlive"}"# })
    }

    @Test func connectSendsAuthorizationAndReportsCapabilitiesAgain() async {
        let url = URL(string: "wss://remote.invalid/socket?api_key=tok&deviceId=dev-1")!
        var request = URLRequest(url: url)
        request.setValue(remoteClientInfo.authorizationHeader(token: "tok"), forHTTPHeaderField: "Authorization")
        let harness = RemoteReceiverHarness(tracks: catalog, request: request)
        #expect(await harness.waitUntilConnected())
        #expect(await eventually { harness.reportCount == 2 })
        let connected = harness.transport.requests.first
        #expect(connected?.url == url)
        #expect(connected?.value(forHTTPHeaderField: "Authorization") == remoteClientInfo.authorizationHeader(token: "tok"))
    }

    @Test func sendsPeriodicKeepAliveHeartbeats() async {
        let harness = RemoteReceiverHarness(tracks: catalog, keepAliveInterval: 0.05)
        #expect(await harness.waitUntilConnected())
        #expect(await eventually { harness.transport.sent.count >= 3 })
        #expect(harness.transport.sent.allSatisfy { $0 == #"{"MessageType":"KeepAlive"}"# })
        harness.receiver.stop()
    }

    @Test func stopDisconnectsAndClearsConnectedState() async {
        let harness = RemoteReceiverHarness(tracks: catalog)
        #expect(await harness.waitUntilConnected())

        harness.receiver.stop()
        #expect(!harness.receiver.isConnected)
        #expect(await eventually { harness.transport.disconnects == 1 })
    }
}

private struct RemotePlayCall: Equatable, Sendable {
    let sessionID: String
    let itemIDs: [String]
    let command: RemotePlayCommand
    let startIndex: Int?
    let startPosition: TimeInterval?
}

private struct RemotePlaystateCall: Equatable, Sendable {
    let sessionID: String
    let command: RemotePlaystateCommand
    let seekSeconds: TimeInterval?
}

private actor RemoteCallRecorder {
    private(set) var plays: [RemotePlayCall] = []
    private(set) var playstates: [RemotePlaystateCall] = []

    func recordPlay(_ call: RemotePlayCall) {
        plays.append(call)
    }

    func recordPlaystate(_ call: RemotePlaystateCall) {
        playstates.append(call)
    }
}

@MainActor
@Suite struct RemoteSessionControllerTests {
    private func makeSession(id: String = "sess-tv", name: String = "Living Room Apple TV") -> RemoteSession {
        RemoteSession(id: id, deviceID: "tv-device", deviceName: name, clientName: "Ephyrio", userName: "lucas", supportsMediaControl: true)
    }

    private func makePlayer() -> (PlayerEngine, RemoteTestBackend) {
        let backend = RemoteTestBackend()
        let player = PlayerEngine(backend: backend) { URL(string: "https://remote.invalid/\($0.id)") }
        return (player, backend)
    }

    @Test func refreshPublishesSessionsAndReportsFailure() async {
        let sessions = [makeSession()]
        let controller = RemoteSessionController(
            fetchSessions: { sessions },
            sendPlay: { _, _, _, _, _ in },
            sendPlaystate: { _, _, _ in }
        )
        await controller.refresh()
        #expect(controller.sessions == sessions)
        #expect(!controller.isLoading)
        #expect(controller.lastError == nil)

        let failing = RemoteSessionController(
            fetchSessions: { throw LibraryError.unreachable(.notConnectedToInternet) },
            sendPlay: { _, _, _, _, _ in },
            sendPlaystate: { _, _, _ in }
        )
        await failing.refresh()
        #expect(failing.sessions.isEmpty)
        #expect(!failing.isLoading)
        #expect(failing.lastError == UserFacingError.message(LibraryError.unreachable(.notConnectedToInternet)))
    }

    @Test func handoffSendsQueueAndPausesLocalPlayer() async {
        let recorder = RemoteCallRecorder()
        let controller = RemoteSessionController(
            fetchSessions: { [] },
            sendPlay: { sessionID, itemIDs, command, startIndex, startPosition in
                await recorder.recordPlay(RemotePlayCall(sessionID: sessionID, itemIDs: itemIDs, command: command,
                                                         startIndex: startIndex, startPosition: startPosition))
            },
            sendPlaystate: { sessionID, command, seekSeconds in
                await recorder.recordPlaystate(RemotePlaystateCall(sessionID: sessionID, command: command, seekSeconds: seekSeconds))
            }
        )
        let (player, backend) = makePlayer()
        player.play([remoteTrack("a"), remoteTrack("b")], startingAt: 1)
        backend.onEvent?(.timeChanged(elapsed: 42.5, duration: 200))
        let session = makeSession()

        let handedOff = await controller.handoff(to: session, from: player)

        #expect(handedOff)
        #expect(controller.activeSessionID == session.id)
        #expect(controller.lastError == nil)
        #expect(!player.isPlaying)
        let plays = await recorder.plays
        #expect(plays == [RemotePlayCall(sessionID: session.id, itemIDs: ["a", "b"], command: .playNow,
                                         startIndex: 1, startPosition: 42.5)])
    }

    @Test func handoffFailureLeavesPlaybackUntouched() async {
        let controller = RemoteSessionController(
            fetchSessions: { [] },
            sendPlay: { _, _, _, _, _ in throw LibraryError.unreachable(.timedOut) },
            sendPlaystate: { _, _, _ in }
        )
        let (player, _) = makePlayer()
        player.play([remoteTrack("a")])

        let handedOff = await controller.handoff(to: makeSession(), from: player)

        #expect(!handedOff)
        #expect(player.isPlaying)
        #expect(player.currentTrack?.id == "a")
        #expect(controller.activeSessionID == nil)
        #expect(controller.lastError == UserFacingError.message(LibraryError.unreachable(.timedOut)))
    }

    @Test func handoffWithEmptyQueueDoesNothing() async {
        let recorder = RemoteCallRecorder()
        let controller = RemoteSessionController(
            fetchSessions: { [] },
            sendPlay: { sessionID, itemIDs, command, startIndex, startPosition in
                await recorder.recordPlay(RemotePlayCall(sessionID: sessionID, itemIDs: itemIDs, command: command,
                                                         startIndex: startIndex, startPosition: startPosition))
            },
            sendPlaystate: { _, _, _ in }
        )
        let (player, _) = makePlayer()

        let handedOff = await controller.handoff(to: makeSession(), from: player)

        #expect(!handedOff)
        #expect(await recorder.plays.isEmpty)
        #expect(controller.activeSessionID == nil)
    }

    @Test func sendPlaystateUpdatesActiveSessionAndHandlesFailure() async {
        let recorder = RemoteCallRecorder()
        let controller = RemoteSessionController(
            fetchSessions: { [] },
            sendPlay: { _, _, _, _, _ in },
            sendPlaystate: { sessionID, command, seekSeconds in
                if command == .previousTrack { throw LibraryError.invalidResponse }
                await recorder.recordPlaystate(RemotePlaystateCall(sessionID: sessionID, command: command, seekSeconds: seekSeconds))
            }
        )
        let (player, _) = makePlayer()
        player.play([remoteTrack("a")])
        let session = makeSession()
        #expect(await controller.handoff(to: session, from: player))

        let sent = await controller.send(.nextTrack, to: session)
        #expect(sent)
        #expect(controller.activeSessionID == session.id)
        #expect(controller.lastError == nil)
        #expect(await recorder.playstates == [RemotePlaystateCall(sessionID: session.id, command: .nextTrack, seekSeconds: nil)])

        let failed = await controller.send(.previousTrack, to: session)
        #expect(!failed)
        #expect(controller.activeSessionID == session.id)
        #expect(controller.lastError == UserFacingError.message(LibraryError.invalidResponse))

        let stopped = await controller.send(.stop, to: session)
        #expect(stopped)
        #expect(controller.activeSessionID == nil)
        #expect(controller.lastError == nil)
    }

    @Test func clearResetsPublishedState() async {
        let controller = RemoteSessionController(
            fetchSessions: { [RemoteSession(id: "sess", deviceID: "d", deviceName: "TV", clientName: "Ephyrio", supportsMediaControl: true)] },
            sendPlay: { _, _, _, _, _ in },
            sendPlaystate: { _, _, _ in throw LibraryError.invalidResponse }
        )
        let (player, _) = makePlayer()
        player.play([remoteTrack("a")])
        let session = RemoteSession(id: "sess", deviceID: "d", deviceName: "TV", clientName: "Ephyrio", supportsMediaControl: true)
        await controller.refresh()
        #expect(await controller.handoff(to: session, from: player))
        #expect(!(await controller.send(.nextTrack, to: session)))
        #expect(controller.lastError != nil)

        controller.clear()

        #expect(controller.sessions.isEmpty)
        #expect(controller.activeSessionID == nil)
        #expect(controller.lastError == nil)
        #expect(!controller.isLoading)
    }
}
