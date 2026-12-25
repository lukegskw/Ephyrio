import Foundation
import Testing
@testable import JellyCore

private func track(_ id: String, duration: TimeInterval = 200, container: String? = nil) -> Track {
    Track(id: id, title: "Song \(id)", artistName: "Artist", artists: [], duration: duration, container: container)
}

private func gainTrack(_ id: String, gain: Double? = nil) -> Track {
    Track(id: id, title: "Song \(id)", artistName: "Artist", duration: 200, normalizationGain: gain)
}

private func url(_ id: String) -> URL { URL(string: "https://music.test/\(id)")! }

@MainActor
private final class RecordingBackend: PlaybackBackend {
    var onEvent: (@MainActor (PlaybackEvent) -> Void)?
    var volume: Float = 1
    var normalizationGain: Float = 1
    var nextNormalizationGain: Float = 1
    var crossfadeDuration: TimeInterval = 0
    var equalizerSettings = EqualizerSettings()

    struct Load: Equatable { let current: URL; let next: URL?; let autoplay: Bool }
    private(set) var loads: [Load] = []
    private(set) var nextSets: [URL?] = []
    private(set) var seeks: [TimeInterval] = []

    func load(current: URL, next: URL?, autoplay: Bool) { loads.append(.init(current: current, next: next, autoplay: autoplay)) }
    func setNext(_ url: URL?) { nextSets.append(url) }
    func play() {}
    func pause() {}
    func seek(to seconds: TimeInterval) async { seeks.append(seconds) }
    func stop() {}
    func emit(_ event: PlaybackEvent) { onEvent?(event) }
}

@Suite struct CrossfadeSettingsTests {
    @Test func equalPowerGainsAreCosineAndSineAndSumToUnityPower() {
        let start = CrossfadeSettings.equalPowerGains(progress: 0)
        #expect(abs(start.outgoing - 1) < 1e-6)
        #expect(abs(start.incoming) < 1e-6)

        let end = CrossfadeSettings.equalPowerGains(progress: 1)
        #expect(abs(end.outgoing) < 1e-6)
        #expect(abs(end.incoming - 1) < 1e-6)

        let mid = CrossfadeSettings.equalPowerGains(progress: 0.5)
        let power = Double(mid.outgoing) * Double(mid.outgoing) + Double(mid.incoming) * Double(mid.incoming)
        #expect(abs(power - 1.0) < 1e-6)

        #expect(CrossfadeSettings.equalPowerGains(progress: -1).outgoing == 1)
        #expect(CrossfadeSettings.equalPowerGains(progress: 2).incoming == 1)
    }

    @Test func effectiveDurationRejectsOffAndShortTracksAndCapsAt35Percent() {
        #expect(CrossfadeSettings.effectiveDuration(requested: 0, trackDuration: 300) == nil)
        #expect(CrossfadeSettings.effectiveDuration(requested: -1, trackDuration: 300) == nil)
        #expect(CrossfadeSettings.effectiveDuration(requested: 5, trackDuration: .infinity) == nil)

        // Too short to overlap cleanly: < max(requested*2, 8).
        #expect(CrossfadeSettings.effectiveDuration(requested: 5, trackDuration: 9) == nil)
        #expect(CrossfadeSettings.effectiveDuration(requested: 12, trackDuration: 20) == nil)

        // Caps at 35% of the track's length.
        #expect(CrossfadeSettings.effectiveDuration(requested: 12, trackDuration: 100) == 12)
        #expect(CrossfadeSettings.effectiveDuration(requested: 12, trackDuration: 30) == 10.5)
    }
}

@MainActor @Suite struct PlayerEngineCrossfadeTests {
    private func makeEngine(streamInfo: @escaping @MainActor (Track, URL?) -> StreamInfo)
        -> (PlayerEngine, RecordingBackend) {
        let backend = RecordingBackend()
        let engine = PlayerEngine(
            backend: backend,
            streamInfoProvider: streamInfo,
            streamURL: { url($0.id) }
        )
        return (engine, backend)
    }

    @Test func forwardsCrossfadeEqualizerAndNormalizationGains() {
        let (engine, backend) = makeEngine(streamInfo: { _, _ in StreamInfo(delivery: .directPlay, codec: "FLAC") })
        engine.play([track("a"), track("b")])

        engine.setCrossfadeDuration(8)
        #expect(engine.crossfadeDuration == 8)
        #expect(backend.crossfadeDuration == 8)

        engine.setCrossfadeDuration(99)
        #expect(engine.crossfadeDuration == 12, "clamped to the maximum")
        #expect(backend.crossfadeDuration == 12)

        let eq = EqualizerSettings(isEnabled: true, preset: .rock, preampDB: -2)
        engine.setEqualizerSettings(eq)
        #expect(engine.equalizerSettings == eq)
        #expect(backend.equalizerSettings == eq)
    }

    @Test func forwardsTheNextTracksNormalizationGain() {
        let (engine, backend) = makeEngine(streamInfo: { _, _ in StreamInfo(delivery: .directPlay, codec: "FLAC") })
        engine.setReplayGainMode(.track)
        engine.play([gainTrack("a", gain: -6.020599913279624), gainTrack("b", gain: -12.041199826559248)])

        #expect(abs(backend.normalizationGain - 0.5) < 0.001)
        #expect(abs(backend.nextNormalizationGain - 0.25) < 0.001)
    }

    @Test func enablingTheEqualizerOnADirectPlayTrackDoesNotReload() {
        let (engine, backend) = makeEngine(streamInfo: { _, _ in StreamInfo(delivery: .directPlay, codec: "FLAC") })
        engine.play([track("a")])
        #expect(backend.loads.count == 1)

        engine.setEqualizerSettings(EqualizerSettings(isEnabled: true))

        #expect(backend.loads.count == 1, "a direct-play FLAC needs no reload")
    }

    @Test func enablingTheEqualizerOnAnHLSATranscodeReloadsAtTheCurrentPosition() throws {
        let backend = RecordingBackend()
        var eqEnabled = false
        let engine = PlayerEngine(
            backend: backend,
            streamInfoProvider: { _, _ in
                StreamInfo(delivery: .transcode, codec: eqEnabled ? "MP3" : "AAC")
            },
            streamURL: { track in
                if eqEnabled {
                    return URL(string: "https://music.test/Audio/\(track.id)/stream.mp3?AudioCodec=mp3&AudioBitRate=192000&Static=false")!
                }
                return URL(string: "https://music.test/Audio/\(track.id)/universal?TranscodingProtocol=hls")!
            }
        )
        engine.play([track("a")])
        #expect(backend.loads.count == 1)

        backend.emit(.timeChanged(elapsed: 42, duration: 100))
        eqEnabled = true
        engine.setEqualizerSettings(EqualizerSettings(isEnabled: true))

        #expect(backend.loads.count == 2, "an HLS/AAC transcode reloads as progressive MP3")
        let reloaded = try #require(backend.loads.last?.current)
        #expect(StreamURLBuilder.isProgressiveTranscodeURL(reloaded))
        #expect(reloaded.absoluteString.contains("StartTimeTicks=420000000"),
                "the position is baked into the reload URL as StartTimeTicks")
        #expect(engine.elapsed == 42, "the reload resumes at the previous position")
        #expect(backend.seeks.isEmpty, "no separate seek is needed after the reload")
    }

    @Test func enablingTheEqualizerOnAProgressiveMP3TranscodeDoesNotReload() {
        let (engine, backend) = makeEngine(streamInfo: { _, _ in StreamInfo(delivery: .transcode, codec: "MP3") })
        engine.play([track("a")])
        #expect(backend.loads.count == 1)

        engine.setEqualizerSettings(EqualizerSettings(isEnabled: true))

        #expect(backend.loads.count == 1, "already a progressive MP3 stream")
    }
}

@Suite @MainActor struct RoutingPlaybackBackendCrossfadeTests {
    @Test func forwardsCrossfadeEqualizerAndNextGainOnlyToLocal() {
        let local = RecordingBackend()
        let remote = RecordingBackend()
        let router = RoutingPlaybackBackend(local: local)

        router.crossfadeDuration = 5
        router.equalizerSettings = EqualizerSettings(isEnabled: true, preset: .jazz)
        router.nextNormalizationGain = 0.4

        #expect(local.crossfadeDuration == 5)
        #expect(local.equalizerSettings.isEnabled)
        #expect(local.equalizerSettings.preset == .jazz)
        #expect(local.nextNormalizationGain == 0.4)

        router.activateRemote(remote, currentURL: url("x"), nextURL: nil, position: 0, shouldPlay: false)
        router.crossfadeDuration = 7
        router.equalizerSettings = EqualizerSettings()
        router.nextNormalizationGain = 0.9

        #expect(local.crossfadeDuration == 7)
        #expect(remote.crossfadeDuration == 0, "the remote deck has no crossfade")
        #expect(local.nextNormalizationGain == 0.9)
        #expect(remote.nextNormalizationGain == 1)
    }
}
