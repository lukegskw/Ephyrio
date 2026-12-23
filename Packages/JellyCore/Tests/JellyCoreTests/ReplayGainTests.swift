import Foundation
import JellyfinAPI
import Testing
@testable import JellyCore

@MainActor
private final class GainBackend: PlaybackBackend {
    var onEvent: (@MainActor (PlaybackEvent) -> Void)?
    var volume: Float = 1
    var normalizationGain: Float = 1
    private(set) var gainsAtLoad: [Float] = []

    func load(current: URL, next: URL?, autoplay: Bool) {
        gainsAtLoad.append(normalizationGain)
    }
    func setNext(_ url: URL?) {}
    func play() {}
    func pause() {}
    func seek(to seconds: TimeInterval) async {}
    func stop() {}
    func emit(_ event: PlaybackEvent) { onEvent?(event) }
}

private func gainTrack(_ id: String, gain: Double? = nil, albumGain: Double? = nil) -> Track {
    Track(id: id, title: "Song \(id)", artistName: "Artist", duration: 200,
          normalizationGain: gain, albumNormalizationGain: albumGain)
}

private func gainURL(_ id: String) -> URL {
    URL(string: "https://audio.test/\(id)")!
}

@MainActor @Suite struct ReplayGainTests {
    @Test func trackMapsNormalizationAndAlbumNormalizationGains() throws {
        let dto = BaseItemDto(albumNormalizationGain: -4.5, id: "trk", name: "Song", normalizationGain: -6.25, type: .audio)
        let track = try #require(Track(dto))
        #expect(track.normalizationGain == -6.25)
        #expect(track.albumNormalizationGain == -4.5)

        let bare = try #require(Track(BaseItemDto(id: "bare", name: "Bare", type: .audio)))
        #expect(bare.normalizationGain == nil)
        #expect(bare.albumNormalizationGain == nil)
    }

    @Test func trackDecodesLegacyPayloadWithoutGains() throws {
        let json = #"{"id":"legacy","title":"Legacy","artistName":"Artist","artists":[],"duration":10,"genres":[],"isFavorite":false,"playCount":0}"#
        let track = try JSONDecoder().decode(Track.self, from: Data(json.utf8))
        #expect(track.normalizationGain == nil)
        #expect(track.albumNormalizationGain == nil)
    }

    @Test func favoriteUpdatePreservesNormalizationGains() {
        let track = gainTrack("f", gain: -1, albumGain: -2)
        let favorite = track.settingFavorite(true)
        #expect(favorite.isFavorite)
        #expect(favorite.normalizationGain == -1)
        #expect(favorite.albumNormalizationGain == -2)
    }

    @Test func linearGainCoversModesClampingAndMissingGains() {
        let both = gainTrack("both", gain: -6.020599913279624, albumGain: -12.041199826559248)
        #expect(PlayerEngine.linearGain(for: nil, mode: .track) == 1)
        #expect(PlayerEngine.linearGain(for: both, mode: .off) == 1)
        #expect(abs(PlayerEngine.linearGain(for: both, mode: .track) - 0.5) < 0.001)
        #expect(abs(PlayerEngine.linearGain(for: both, mode: .album) - 0.25) < 0.001)

        let trackOnly = gainTrack("track", gain: -6.020599913279624)
        #expect(abs(PlayerEngine.linearGain(for: trackOnly, mode: .album) - 0.5) < 0.001)

        let albumOnly = gainTrack("album", albumGain: -12.041199826559248)
        #expect(abs(PlayerEngine.linearGain(for: albumOnly, mode: .track) - 0.25) < 0.001)

        let missing = gainTrack("missing")
        #expect(PlayerEngine.linearGain(for: missing, mode: .track) == 1)
        #expect(PlayerEngine.linearGain(for: missing, mode: .album) == 1)

        #expect(PlayerEngine.linearGain(for: gainTrack("positive", gain: 6), mode: .track) == 1)
        #expect(PlayerEngine.linearGain(for: gainTrack("extreme", gain: -100), mode: .track) == 0.05)
        #expect(PlayerEngine.linearGain(for: gainTrack("nan", gain: .nan), mode: .track) == 1)
        #expect(PlayerEngine.linearGain(for: gainTrack("infinity", gain: .infinity), mode: .track) == 1)
    }

    @Test func engineAppliesAndResetsGainWithoutChangingVolume() {
        let backend = GainBackend()
        let engine = PlayerEngine(backend: backend) { gainURL($0.id) }
        let first = gainTrack("a", gain: -6.020599913279624, albumGain: -12.041199826559248)
        let second = gainTrack("b", gain: -6.020599913279624, albumGain: -3.010299956639812)
        let third = gainTrack("c", albumGain: -12.041199826559248)

        engine.setVolume(0.6)
        engine.setReplayGainMode(.track)
        #expect(engine.replayGainMode == .track)
        #expect(backend.normalizationGain == 1)
        #expect(abs(engine.volume - 0.6) < 0.001)

        engine.play([first, second, third])
        #expect(backend.gainsAtLoad.count == 1)
        #expect(abs(backend.gainsAtLoad[0] - 0.5) < 0.001)
        #expect(abs(backend.normalizationGain - 0.5) < 0.001)
        #expect(abs(backend.volume - 0.6) < 0.001)

        engine.setReplayGainMode(.album)
        #expect(abs(backend.normalizationGain - 0.25) < 0.001)
        engine.setReplayGainMode(.off)
        #expect(backend.normalizationGain == 1)
        engine.setReplayGainMode(.track)
        #expect(abs(backend.normalizationGain - 0.5) < 0.001)

        backend.emit(.advancedToNext)
        #expect(engine.currentTrack?.id == "b")
        #expect(abs(backend.normalizationGain - 0.5) < 0.001)

        backend.emit(.advancedToNext)
        #expect(engine.currentTrack?.id == "c")
        #expect(abs(backend.normalizationGain - 0.25) < 0.001)

        engine.stop()
        #expect(backend.normalizationGain == 1)
        #expect(abs(engine.volume - 0.6) < 0.001)
        #expect(abs(backend.volume - 0.6) < 0.001)
    }

    @Test func realBackendKeepsUserVolumeAndNormalizationGainSeparate() {
        let backend = AVQueuePlayerBackend()
        backend.volume = 0.8
        backend.normalizationGain = 0.5
        #expect(abs(backend.volume - 0.8) < 0.001)
        #expect(abs(backend.normalizationGain - 0.5) < 0.001)
        backend.volume = 2
        #expect(backend.volume == 1)
        backend.normalizationGain = -1
        #expect(backend.normalizationGain == 0)
        backend.volume = 0.4
        #expect(abs(backend.volume - 0.4) < 0.001)
    }

    @Test func routingForwardsNormalizationGainOnlyToLocalBackend() {
        let local = GainBackend()
        let remote = GainBackend()
        let router = RoutingPlaybackBackend(local: local)
        router.normalizationGain = 0.4
        #expect(local.normalizationGain == 0.4)

        router.activateRemote(remote, currentURL: gainURL("a"), nextURL: nil, position: 0, shouldPlay: true)
        router.normalizationGain = 0.25
        #expect(local.normalizationGain == 0.25)
        #expect(remote.normalizationGain == 1)
        #expect(router.normalizationGain == 0.25)
    }

    @Test func replayGainPersistsAndLegacyPayloadDefaultsToOff() {
        let suite = "ephyrio.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = UserDefaultsStreamingSettingsStore(defaults: defaults)
        let model = StreamingSettingsModel(store: store)
        #expect(model.replayGain == .off)

        model.setReplayGain(.album)
        #expect(model.replayGain == .album)
        #expect(StreamingSettingsModel(store: store).replayGain == .album)

        defaults.set(Data(#"{"wifi":320,"cellular":96,"autoplay":false,"downloadQuality":128}"#.utf8), forKey: "streamingSettings.v1")
        let legacy = store.load()
        #expect(legacy.replayGain == .off)
        #expect(legacy.wifi == .kbps320)
        #expect(legacy.cellular == .kbps96)
        #expect(!legacy.autoplay)
        #expect(legacy.downloadQuality == .kbps128)
    }

    @Test func replayGainChangesNotifyTheCallback() {
        let model = StreamingSettingsModel(store: InMemoryStreamingSettings())
        var received: [ReplayGainMode] = []
        model.onReplayGainChanged = { received.append($0) }
        model.setReplayGain(.track)
        model.setReplayGain(.album)
        #expect(received == [.track, .album])
        #expect(model.replayGain == .album)
    }
}
