import CoreAudioTypes
import Foundation
import Testing
@testable import JellyCore

private func track(_ id: String, container: String?) -> Track {
    Track(id: id, title: "Song \(id)", artistName: "Artist", artists: [], albumArtistName: nil, album: nil,
          trackNumber: nil, discNumber: nil, duration: 200, year: nil, genres: [], container: container,
          isFavorite: false, playCount: 0, image: nil)
}

private func fileURL(_ name: String) -> URL {
    URL(fileURLWithPath: "/tmp/\(name)")
}

@Suite struct StreamInfoBaselineTests {
    @Test func flacAtOriginalDirectPlaysLosslessly() {
        let info = StreamInfo.baseline(track: track("a", container: "flac"), localURL: nil, quality: .original)
        #expect(info.delivery == .directPlay)
        #expect(info.codec == "FLAC")
        #expect(info.isLossless)
        #expect(info.compactFormatLabel == "FLAC")
    }

    @Test func flacAtLimitedBitrateTranscodesToAAC() {
        let info = StreamInfo.baseline(track: track("a", container: "flac"), localURL: nil, quality: .kbps192)
        #expect(info.delivery == .transcode)
        #expect(info.codec == "AAC")
        #expect(info.bitrateKbps == 192)
        #expect(!info.isLossless)
        #expect(info.compactFormatLabel == "AAC 192 kbps")
    }

    @Test func opusAtOriginalStillTranscodes() {
        let info = StreamInfo.baseline(track: track("a", container: "opus"), localURL: nil, quality: .original)
        #expect(info.delivery == .transcode)
        #expect(info.codec == "AAC")
        #expect(info.bitrateKbps == nil)
    }

    @Test func aLocalFlacFileIsOfflineAndLossless() {
        let info = StreamInfo.baseline(track: track("a", container: nil), localURL: fileURL("foo.flac"), quality: .original)
        #expect(info.delivery == .offline)
        #expect(info.codec == "FLAC")
        #expect(info.isLossless)
    }

    @Test func aLocalTranscodedFileUsesItsOwnExtension() {
        let info = StreamInfo.baseline(track: track("a", container: "flac"), localURL: fileURL("foo.mp3"), quality: .original)
        #expect(info.delivery == .offline)
        #expect(info.codec == "MP3")
        #expect(!info.isLossless)
    }

    @Test func chromecastTranscodesToMP3AtTheRequestedBitrate() {
        let info = StreamInfo.baseline(track: track("a", container: "flac"), localURL: nil,
                                       quality: .kbps192, transcodeCodec: "MP3")
        #expect(info.delivery == .transcode)
        #expect(info.codec == "MP3")
        #expect(info.compactFormatLabel == "MP3 192 kbps")
    }
}

@Suite struct StreamInfoMergingTests {
    @Test func mergingAddsSampleRateAndBitDepthAndMarksVerified() {
        let baseline = StreamInfo(delivery: .directPlay, codec: "FLAC")
        let merged = baseline.merging(StreamMetrics(codec: "FLAC", sampleRateHz: 96000, bitDepth: 24))
        #expect(merged.isVerified)
        #expect(merged.sampleRateHz == 96000)
        #expect(merged.bitDepth == 24)
        #expect(merged.formattedSampleRate == "96 kHz")
        #expect(merged.technicalSummary == "24-bit / 96 kHz")
    }

    @Test func mergingKeepsWAVWhenTheLiveFormatReportsPCM() {
        let baseline = StreamInfo(delivery: .directPlay, codec: "WAV")
        let merged = baseline.merging(StreamMetrics(codec: "PCM", sampleRateHz: 44100, bitDepth: 16))
        #expect(merged.codec == "WAV")
        #expect(merged.technicalSummary == "16-bit / 44.1 kHz")
    }

    @Test func mergingUpgradesDirectPlayToTranscodeWhenHLS() {
        let baseline = StreamInfo(delivery: .directPlay, codec: "FLAC")
        let merged = baseline.merging(StreamMetrics(codec: "AAC", bitrateKbps: 192, isHLS: true))
        #expect(merged.delivery == .transcode)
        #expect(merged.codec == "AAC")
    }

    @Test func mergingUpgradesTranscodeEstimateToDirectPlayWhenLiveCodecIsLossless() {
        let baseline = StreamInfo(delivery: .transcode, codec: "AAC")
        let merged = baseline.merging(StreamMetrics(codec: "FLAC", sampleRateHz: 44100, bitDepth: 16, isHLS: false))
        #expect(merged.delivery == .directPlay)
        #expect(merged.codec == "FLAC")
        #expect(merged.isLossless)
    }

    @Test func mergingNeverChangesOfflineDelivery() {
        let baseline = StreamInfo(delivery: .offline, codec: "FLAC")
        let merged = baseline.merging(StreamMetrics(codec: "PCM", isHLS: true))
        #expect(merged.delivery == .offline)
    }

    @Test func compactFormatLabelShowsBitrateOnlyForTranscodes() {
        let directMP3 = StreamInfo(delivery: .directPlay, codec: "MP3", bitrateKbps: 320, isVerified: true)
        #expect(directMP3.compactFormatLabel == "MP3")
        #expect(directMP3.technicalSummary == "320 kbps")

        let offlineMP3 = StreamInfo(delivery: .offline, codec: "MP3", bitrateKbps: 320, isVerified: true)
        #expect(offlineMP3.compactFormatLabel == "MP3")

        let transcodeAAC = StreamInfo(delivery: .transcode, codec: "AAC", bitrateKbps: 192, isVerified: true)
        #expect(transcodeAAC.compactFormatLabel == "AAC 192 kbps")
    }

    @Test func mergingKeepsVerifiedNonHLSBitrateStableAcrossSubsequentUpdates() {
        let baseline = StreamInfo(delivery: .directPlay, codec: "MP3")
        let first = baseline.merging(StreamMetrics(codec: "MP3", bitrateKbps: 320, sampleRateHz: 44100))
        let afterPauseResume = first.merging(StreamMetrics(codec: "MP3", bitrateKbps: 287, sampleRateHz: 44100))
        #expect(first.bitrateKbps == 320)
        #expect(afterPauseResume.bitrateKbps == 320)
    }

    @Test(arguments: [
        (44100, "44.1 kHz"), (48000, "48 kHz"), (88200, "88.2 kHz"), (192000, "192 kHz"),
    ])
    func formatsSampleRatesCleanly(sampleRate: Int, expected: String) {
        let info = StreamInfo(delivery: .directPlay, sampleRateHz: sampleRate)
        #expect(info.formattedSampleRate == expected)
    }
}

@Suite struct StreamMetricsTests {
    @Test func normalizesContainerStrings() {
        #expect(StreamMetrics.normalizedCodec("  flac ") == "FLAC")
        #expect(StreamMetrics.normalizedCodec("M4A") == "AAC")
        #expect(StreamMetrics.normalizedCodec("m4b") == "AAC")
        #expect(StreamMetrics.normalizedCodec("aif") == "AIFF")
        #expect(StreamMetrics.normalizedCodec("ogg") == "OGG")
        #expect(StreamMetrics.normalizedCodec("wma") == "WMA")
        #expect(StreamMetrics.normalizedCodec("webm") == "WEBM")
        #expect(StreamMetrics.normalizedCodec("") == nil)
        #expect(StreamMetrics.normalizedCodec("   ") == nil)
        #expect(StreamMetrics.normalizedCodec(nil) == nil)
    }

    @Test func mapsAudioFormatIDsToCodecNames() {
        #expect(StreamMetrics.codecName(for: kAudioFormatFLAC) == "FLAC")
        #expect(StreamMetrics.codecName(for: kAudioFormatAppleLossless) == "ALAC")
        #expect(StreamMetrics.codecName(for: kAudioFormatMPEG4AAC) == "AAC")
        #expect(StreamMetrics.codecName(for: kAudioFormatMPEG4AAC_HE) == "AAC")
        #expect(StreamMetrics.codecName(for: kAudioFormatMPEGLayer3) == "MP3")
        #expect(StreamMetrics.codecName(for: kAudioFormatLinearPCM) == "PCM")
        #expect(StreamMetrics.codecName(for: kAudioFormatOpus) == "OPUS")
        #expect(StreamMetrics.codecName(for: 0xDEAD) == nil)
    }

    @Test func detectsHLSFromPathOnlyNeverFromHostnameOrQuery() {
        // Tailscale `*.ts.net` hostnames and universal-endpoint query params must never be misclassified as HLS.
        #expect(!StreamMetrics.isHLSURI("https://jellyfin.tail1234.ts.net/Audio/abc/universal?TranscodingProtocol=hls&TranscodingContainer=ts"))
        #expect(!StreamMetrics.isHLSURI("https://music.example.ts.net/Audio/abc/stream.flac"))
        #expect(!StreamMetrics.isHLSURI(nil))
        #expect(!StreamMetrics.isHLSURI(""))

        // Real HLS playlists and transport-stream segments in the path must be detected.
        #expect(StreamMetrics.isHLSURI("https://jellyfin.tail1234.ts.net/Audio/abc/main.m3u8?ApiKey=tok"))
        #expect(StreamMetrics.isHLSURI("https://jellyfin.example.com/Audio/abc/hls1/main/0.ts?ApiKey=tok"))
        #expect(StreamMetrics.isHLSURI("https://jellyfin.example.com/Audio/abc/hls/segment"))
    }
}

@MainActor
private final class StreamInfoBackend: PlaybackBackend {
    var volume: Float = 1
    var onEvent: (@MainActor (PlaybackEvent) -> Void)?
    struct Load: Equatable { let current: URL; let next: URL?; let autoplay: Bool }
    private(set) var loads: [Load] = []
    private(set) var seeks: [TimeInterval] = []
    private(set) var playCount = 0
    func load(current: URL, next: URL?, autoplay: Bool) { loads.append(.init(current: current, next: next, autoplay: autoplay)) }
    func setNext(_ url: URL?) {}
    func play() { playCount += 1 }
    func pause() {}
    func seek(to seconds: TimeInterval) async { seeks.append(seconds) }
    func stop() {}
    func emit(_ event: PlaybackEvent) { onEvent?(event) }
}

@MainActor @Suite struct PlayerEngineStreamInfoTests {
    private func makeEngine() -> (PlayerEngine, StreamInfoBackend) {
        let backend = StreamInfoBackend()
        let engine = PlayerEngine(backend: backend) { _ in URL(string: "https://music.test/x")! }
        return (engine, backend)
    }

    @Test func playSetsTheBaselineStreamInfoImmediately() {
        let (engine, _) = makeEngine()
        engine.play([track("a", container: "flac")])
        #expect(engine.streamInfo == StreamInfo(delivery: .directPlay, codec: "FLAC"))
    }

    @Test func streamMetricsChangedMergesLiveMeasurements() {
        let (engine, backend) = makeEngine()
        engine.play([track("a", container: "flac")])
        backend.emit(.streamMetricsChanged(StreamMetrics(codec: "FLAC", sampleRateHz: 96000, bitDepth: 24)))
        #expect(engine.streamInfo?.isVerified == true)
        #expect(engine.streamInfo?.technicalSummary == "24-bit / 96 kHz")
    }

    @Test func advancingResetsStreamInfoToTheNextTracksBaseline() {
        let (engine, backend) = makeEngine()
        engine.play([track("a", container: "flac"), track("b", container: "mp3")])
        backend.emit(.streamMetricsChanged(StreamMetrics(codec: "FLAC", sampleRateHz: 96000, bitDepth: 24)))
        #expect(engine.streamInfo?.isVerified == true)

        backend.emit(.advancedToNext)

        #expect(engine.currentTrack?.id == "b")
        #expect(engine.streamInfo == StreamInfo(delivery: .directPlay, codec: "MP3"))
        #expect(engine.streamInfo?.isVerified == false)
    }

    @Test func stopClearsStreamInfo() {
        let (engine, _) = makeEngine()
        engine.play([track("a", container: "flac")])
        engine.stop()
        #expect(engine.streamInfo == nil)
    }

    @Test func refreshStreamInfoRecomputesTheBaseline() {
        let (engine, backend) = makeEngine()
        engine.play([track("a", container: "flac")])
        backend.emit(.streamMetricsChanged(StreamMetrics(codec: "FLAC", sampleRateHz: 96000, bitDepth: 24)))
        #expect(engine.streamInfo?.isVerified == true)

        engine.refreshStreamInfo()

        #expect(engine.streamInfo == StreamInfo(delivery: .directPlay, codec: "FLAC"))
        #expect(engine.streamInfo?.isVerified == false)
    }

    @Test func aCustomProviderControlsTheBaseline() {
        let backend = StreamInfoBackend()
        let engine = PlayerEngine(
            backend: backend,
            streamInfoProvider: { _, _ in StreamInfo(delivery: .transcode, codec: "AAC", bitrateKbps: 128) }
        ) { _ in URL(string: "https://music.test/x")! }
        engine.play([track("a", container: "flac")])
        #expect(engine.streamInfo == StreamInfo(delivery: .transcode, codec: "AAC", bitrateKbps: 128))
    }

    @Test func reloadCurrentStreamForQualityChangeAppliesImmediatelyWhilePlayingOrPaused() async {
        let settings = StreamingSettingsModel(store: InMemoryStreamingSettings())
        let backend = StreamInfoBackend()
        let engine = PlayerEngine(
            backend: backend,
            streamInfoProvider: { track, local in
                StreamInfo.baseline(track: track, localURL: local, quality: settings.quality(for: .wifi))
            },
            streamURL: { track in
                let suffix = settings.quality(for: .wifi) == .original ? "original" : "192"
                return URL(string: "https://music.test/\(track.id)/\(suffix)")!
            }
        )
        settings.onQualityChanged = { network in
            if network == .wifi { engine.reloadCurrentStreamForQualityChange() }
        }
        engine.play([track("a", container: "flac"), track("b", container: "flac")])
        backend.emit(.timeChanged(elapsed: 45, duration: 200))
        #expect(engine.streamInfo?.delivery == .directPlay)

        // Switching quality while playing reloads silently, seeks to the saved position, and resumes.
        settings.setQuality(.kbps192, for: .wifi)
        await Task.yield()
        await Task.yield()
        #expect(engine.streamInfo == StreamInfo(delivery: .transcode, codec: "AAC", bitrateKbps: 192))
        #expect(backend.loads.last?.current.absoluteString == "https://music.test/a/192")
        #expect(backend.loads.last?.next?.absoluteString == "https://music.test/b/192")
        #expect(backend.loads.last?.autoplay == false, "deferred until the silent seek completes")
        #expect(backend.seeks == [45])
        #expect(backend.playCount == 1)
        #expect(engine.isPlaying)
        #expect(engine.elapsed == 45)

        // Switching quality while paused reloads paused at the same position without resuming playback.
        engine.pause()
        settings.setQuality(.original, for: .wifi)
        await Task.yield()
        await Task.yield()
        #expect(engine.streamInfo == StreamInfo(delivery: .directPlay, codec: "FLAC"))
        #expect(backend.loads.last?.current.absoluteString == "https://music.test/a/original")
        #expect(backend.seeks == [45, 45])
        #expect(backend.playCount == 1, "must stay paused")
        #expect(!engine.isPlaying)
        #expect(engine.elapsed == 45)
    }
}
