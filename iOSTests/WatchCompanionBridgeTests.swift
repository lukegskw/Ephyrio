import Foundation
import JellyCore
import Testing
import UIKit
@testable import Ephyrio

@MainActor
private final class FakeWatchSessionTransport: WatchSessionTransport {
    var isReachable = true
    var onCommand: (@MainActor (WatchCommand) -> Void)?
    var onReachabilityChanged: (@MainActor (Bool) -> Void)?

    var activated = false
    var sentStates: [WatchStatePayload] = []

    func activate() {
        activated = true
    }

    func sendState(_ data: Data) {
        if let decoded = WatchBridgeWire.decodeState(data) {
            sentStates.append(decoded)
        }
    }
}

@MainActor
private final class StubWatchCastDriver: ChromecastDriver {
    var onDevicesChanged: (@MainActor ([CastDevice]) -> Void)?
    var onSessionConnected: (@MainActor (CastDevice, any PlaybackBackend) -> Void)?
    var onSessionDisconnected: (@MainActor (String?) -> Void)?
    var onVolumeChanged: (@MainActor (Double) -> Void)?
    var setVolumes: [Double] = []

    func startDiscovery() {}
    func connect(deviceID: String) {}
    func disconnect() {}
    func setVolume(_ volume: Double) { setVolumes.append(volume) }
}

@MainActor
private final class StubWatchBackend: PlaybackBackend {
    var volume: Float = 1
    var onEvent: (@MainActor (PlaybackEvent) -> Void)?
    var playCalls = 0
    var pauseCalls = 0
    var seekTargets: [TimeInterval] = []

    func load(current: URL, next: URL?, autoplay: Bool) {}
    func setNext(_ url: URL?) {}
    func play() { playCalls += 1 }
    func pause() { pauseCalls += 1 }
    func seek(to seconds: TimeInterval) async { seekTargets.append(seconds) }
    func stop() {}
}

@MainActor
@Suite struct WatchCompanionBridgeTests {
    private static func makeTrack(_ index: Int, favorite: Bool = false) -> Track {
        Track(
            id: "track-\(index)",
            title: "Song \(index)",
            artistName: "Artist \(index)",
            duration: 180,
            isFavorite: favorite
        )
    }

    private static func makePlaylist(_ index: Int) -> Playlist {
        Playlist(id: "pl-\(index)", name: "Playlist \(index)", trackCount: index + 1)
    }

    @Test func wireCodecsRoundTripStateAndEveryCommand() throws {
        let queueID = UUID()
        let state = WatchStatePayload(
            playback: WatchPlaybackSnapshot(
                isSignedIn: true,
                trackID: "t1",
                title: "Low Tide",
                artist: "Nova Reyes",
                isPlaying: true,
                isShuffled: true,
                repeatMode: .one,
                isFavorite: true,
                elapsed: 42,
                duration: 222,
                volume: 0.75,
                castDeviceName: "Living Room",
                artworkData: Data([0x01, 0x02]),
                queue: [WatchQueueEntry(id: queueID, trackID: "t1", title: "Low Tide", artist: "Nova Reyes")],
                currentQueueID: queueID
            ),
            browse: WatchBrowseSnapshot(
                recentlyPlayed: [WatchBrowseItem(id: "t1", kind: .track, title: "Low Tide", subtitle: "Nova Reyes")],
                favorites: [WatchBrowseItem(id: "t2", kind: .track, title: "Glass Tides", subtitle: "Nova Reyes")],
                playlists: [WatchBrowseItem(id: "pl1", kind: .playlist, title: "Mix", subtitle: "5")]
            ),
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )

        let stateData = try #require(WatchBridgeWire.encodeState(state))
        #expect(WatchBridgeWire.decodeState(stateData) == state)

        let commands: [WatchCommand] = [
            .togglePlayPause,
            .next,
            .previous,
            .seek(95.5),
            .setShuffle(true),
            .cycleRepeat,
            .toggleFavorite,
            .jumpToQueueItem(queueID),
            .setVolume(0.45),
            .playTrack("t1"),
            .playPlaylist("pl1"),
            .requestRefresh,
        ]
        for command in commands {
            let encoded = try #require(WatchBridgeWire.encodeCommand(command))
            #expect(WatchBridgeWire.decodeCommand(encoded) == command)
        }
    }

    @Test func bridgePushesStateHandlesCommandsAndRejectsSignedOutMutations() async throws {
        let transport = FakeWatchSessionTransport()
        let backend = StubWatchBackend()
        let engine = PlayerEngine(backend: backend) { track in
            URL(string: "https://example.invalid/audio/\(track.id)")
        }
        let castDriver = StubWatchCastDriver()
        let chromecast = ChromecastService(driver: castDriver)

        var signedIn = true
        var signingOut = false
        var playedTracks: [String] = []
        var playedPlaylists: [String] = []
        var favoriteWrites: [(String, Bool)] = []

        let tracks = [Self.makeTrack(0), Self.makeTrack(1), Self.makeTrack(2)]
        let playlists = [Self.makePlaylist(1)]

        let bridge = WatchCompanionBridge(
            transport: transport,
            player: engine,
            chromecast: chromecast,
            isSignedIn: { signedIn },
            isSigningOut: { signingOut },
            toggleFavorite: { id, wanted in
                favoriteWrites.append((id, wanted))
                engine.setFavorite(wanted, forTrackID: id)
                return true
            },
            playTrack: { track in playedTracks.append(track.id) },
            playPlaylist: { playlist in playedPlaylists.append(playlist.id) },
            loadBrowse: { (tracks, [tracks[1]], playlists) },
            loadArtworkData: { _ in nil }
        )

        engine.play(tracks)
        bridge.start()
        try await Task.sleep(for: .milliseconds(50))

        #expect(transport.activated)
        let initial = try #require(transport.sentStates.last)
        #expect(initial.playback.isSignedIn)
        #expect(initial.playback.trackID == "track-0")
        #expect(initial.playback.queue.count == 3)
        #expect(initial.browse.recentlyPlayed.count == 3)
        #expect(initial.browse.playlists.first?.id == "pl-1")

        bridge.handle(.next)
        #expect(engine.currentTrack?.id == "track-1")

        bridge.handle(.previous)
        #expect(engine.currentTrack?.id == "track-0")

        let thirdQueueID = engine.queueItems[2].id
        bridge.handle(.jumpToQueueItem(thirdQueueID))
        #expect(engine.currentTrack?.id == "track-2")

        bridge.handle(.setShuffle(true))
        #expect(engine.isShuffled)
        bridge.handle(.cycleRepeat)
        #expect(engine.repeatMode == .all)

        bridge.handle(.togglePlayPause)
        #expect(!engine.isPlaying)

        bridge.handle(.toggleFavorite)
        try await Task.sleep(for: .milliseconds(40))
        #expect(favoriteWrites.contains { $0.0 == "track-2" && $0.1 == true })

        bridge.handle(.setVolume(0.4))
        #expect(abs(engine.volume - 0.4) < 0.001)

        castDriver.onSessionConnected?(CastDevice(id: "cast-1", name: "Studio", modelName: nil), StubWatchBackend())
        bridge.handle(.setVolume(0.65))
        #expect(abs((castDriver.setVolumes.last ?? 0) - 0.65) < 0.001)
        bridge.pushSnapshotNow()
        #expect(transport.sentStates.last?.playback.castDeviceName == "Studio")

        bridge.handle(.playTrack("track-1"))
        bridge.handle(.playPlaylist("pl-1"))
        try await Task.sleep(for: .milliseconds(40))
        #expect(playedTracks == ["track-1"])
        #expect(playedPlaylists == ["pl-1"])

        signedIn = false
        signingOut = true
        bridge.notifySessionChanged()
        #expect(transport.sentStates.last?.playback.isSignedIn == false)

        let before = engine.currentIndex
        bridge.handle(.next)
        #expect(engine.currentIndex == before)
    }

    @Test func windowedQueueCapsLargeQueuesAroundCurrentIndex() {
        let tracks = (0..<80).map { Self.makeTrack($0) }
        let items = tracks.map { QueueItem(track: $0) }
        let window = WatchCompanionBridge.windowedQueue(items: items, currentIndex: 45)

        #expect(window.count == 30)
        #expect(window.contains { $0.id == items[45].id })
    }

    @Test func thumbnailJPEGScalesAtOneXAndFitsWatchTransferBudget() throws {
        let size = CGSize(width: 1000, height: 1000)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let source = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let colors: [UIColor] = [.systemGreen, .systemYellow, .systemBlue, .systemRed, .systemPurple]
            for stripe in 0..<20 {
                colors[stripe % colors.count].setFill()
                context.fill(CGRect(x: stripe * 50, y: 0, width: 50, height: 1000))
            }
        }
        let raw = try #require(source.pngData())
        let thumbnail = try #require(WatchCompanionBridge.thumbnailJPEG(from: raw))
        #expect(thumbnail.count <= 24_000)

        let decoded = try #require(UIImage(data: thumbnail)?.cgImage)
        #expect(decoded.width == 200)
        #expect(decoded.height == 200)
    }
}
