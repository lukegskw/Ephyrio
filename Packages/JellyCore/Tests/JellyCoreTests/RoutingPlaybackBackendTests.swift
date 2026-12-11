import Foundation
import Testing
@testable import JellyCore

@MainActor
private final class SpyPlaybackBackend: PlaybackBackend {
    var onEvent: (@MainActor (PlaybackEvent) -> Void)?
    var volume: Float = 1.0

    var loadCalls: [(current: URL, next: URL?, autoplay: Bool)] = []
    var setNextCalls: [URL?] = []
    var playCount = 0
    var pauseCount = 0
    var stopCount = 0
    var seekCalls: [TimeInterval] = []

    func load(current: URL, next: URL?, autoplay: Bool) {
        loadCalls.append((current, next, autoplay))
    }

    func setNext(_ url: URL?) {
        setNextCalls.append(url)
    }

    func play() { playCount += 1 }
    func pause() { pauseCount += 1 }
    func seek(to seconds: TimeInterval) async { seekCalls.append(seconds) }
    func stop() { stopCount += 1 }
}

@MainActor
private func waitUntil(_ predicate: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .seconds(2))
    while !predicate(), ContinuousClock.now < deadline {
        try? await Task.sleep(for: .milliseconds(10))
    }
    return predicate()
}

@Suite @MainActor struct RoutingPlaybackBackendTests {
    @Test func delegatesToLocalAndIsolatesEventsAcrossRemoteHandoff() async throws {
        let local = SpyPlaybackBackend()
        let remote = SpyPlaybackBackend()
        let router = RoutingPlaybackBackend(local: local)

        var received: [PlaybackEvent] = []
        router.onEvent = { received.append($0) }

        let trackA = try #require(URL(string: "https://srv.test/Audio/a/universal"))
        let trackB = try #require(URL(string: "https://srv.test/Audio/b/universal"))

        // Initially routes to local.
        router.load(current: trackA, next: trackB, autoplay: true)
        #expect(local.loadCalls.count == 1)
        #expect(remote.loadCalls.isEmpty)
        local.onEvent?(.timeChanged(elapsed: 10, duration: 200))
        #expect(received == [.timeChanged(elapsed: 10, duration: 200)])

        // Activate remote: pauses local, loads remote, seeks to position, ignores late local events.
        router.activateRemote(remote, currentURL: trackA, nextURL: trackB, position: 42, shouldPlay: true)
        #expect(router.isUsingRemote)
        #expect(local.pauseCount == 1)
        #expect(remote.loadCalls.count == 1)
        #expect(remote.loadCalls.first?.autoplay == true)
        try #require(await waitUntil { remote.seekCalls == [42] })

        local.onEvent?(.finishedQueue)
        remote.onEvent?(.timeChanged(elapsed: 45, duration: 200))
        #expect(received == [.timeChanged(elapsed: 10, duration: 200), .timeChanged(elapsed: 45, duration: 200)])

        // Deactivate remote: detaches remote, loads local paused, seeks to position, ignores late remote events.
        router.deactivateRemote(resumeURL: trackA, nextURL: trackB, position: 75)
        #expect(!router.isUsingRemote)
        #expect(local.loadCalls.count == 2)
        #expect(local.loadCalls.last?.autoplay == false)
        try #require(await waitUntil { local.seekCalls == [75] })

        remote.onEvent?(.advancedToNext)
        local.onEvent?(.activityChanged(.paused))
        #expect(received.last == .activityChanged(.paused))
        #expect(!received.contains(.advancedToNext))
    }

    @Test func volumeAndCommandsForwardToCurrentlyActiveBackend() {
        let local = SpyPlaybackBackend()
        let remote = SpyPlaybackBackend()
        let router = RoutingPlaybackBackend(local: local)

        router.volume = 0.4
        #expect(local.volume == 0.4)

        let url = URL(string: "https://srv.test/Audio/x/universal")!
        router.activateRemote(remote, currentURL: url, nextURL: nil, position: 0, shouldPlay: false)
        router.volume = 0.85
        router.play()
        router.pause()
        router.setNext(nil)
        router.stop()

        #expect(remote.volume == 0.85)
        #expect(local.volume == 0.4)
        #expect(remote.playCount == 1)
        #expect(remote.pauseCount == 1)
        #expect(remote.setNextCalls.count == 1)
        #expect(remote.stopCount == 1)
    }
}

@Suite struct CastStreamURLBuilderTests {
    @Test func castUrlUsesProgressiveMp3FallbackSubPathAndApiKey() throws {
        let builder = StreamURLBuilder(
            serverURL: URL(string: "https://music.test/jellyfin")!,
            userID: "user-1",
            deviceID: "dev-1",
            accessToken: "a+b/c=d&e"
        )

        let url = try #require(builder.castURL(forTrack: "tr/1", quality: .kbps192))
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let params = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })

        #expect(url.absoluteString.contains("/jellyfin/Audio/tr%2F1/universal?"))
        #expect(params["Container"] == "mp3,aac,m4a,flac,wav")
        #expect(params["TranscodingContainer"] == "mp3")
        #expect(params["TranscodingProtocol"] == "http")
        #expect(params["AudioCodec"] == "mp3")
        #expect(params["MaxStreamingBitrate"] == "192000")
        #expect(url.absoluteString.hasSuffix("&ApiKey=a%2Bb%2Fc%3Dd%26e"))
    }
}
