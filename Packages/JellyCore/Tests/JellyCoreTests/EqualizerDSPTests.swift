import AudioToolbox
import Foundation
import Testing
@testable import JellyCore

private let sampleRate = 44_100.0

private func sine(frequency: Double, count: Int, amplitude: Double = 0.5, phase: Double = 0) -> [Float] {
    (0..<count).map { Float(amplitude * sin(2 * .pi * frequency * Double($0) / sampleRate + phase)) }
}

private func rms(_ samples: ArraySlice<Float>) -> Double {
    guard !samples.isEmpty else { return 0 }
    let sum = samples.reduce(0.0) { $0 + Double($1) * Double($1) }
    return sqrt(sum / Double(samples.count))
}

private func rms(_ samples: [Float]) -> Double { rms(samples[...]) }

private func process(_ samples: [Float], settings: EqualizerSettings, channelCount: Int = 1) -> [Float] {
    let dsp = EqualizerDSP()
    dsp.prepare(sampleRate: sampleRate, channelCount: channelCount)
    dsp.update(settings: settings, immediate: true)
    var out = samples
    let count = out.count
    out.withUnsafeMutableBufferPointer { buffer in
        dsp.processBuffer(buffer.baseAddress!, frameCount: count, channel: 0, stride: 1)
    }
    return out
}

/// Steady-state gain in dB, skipping the filter's startup transient.
private func steadyStateGainDB(processed: [Float], original: [Float], skip: Int = 2_000) -> Double {
    let out = rms(processed[skip...])
    let input = rms(original[skip...])
    return 20 * log10(out / input)
}

/// Processes `channels` (one array per channel) through a non-interleaved stereo `AudioBufferList`, optionally applying
/// a smoothed output gain.
private func processStereo(_ channels: [[Float]], settings: EqualizerSettings, outputGain: Float? = nil) -> [[Float]] {
    let channelCount = channels.count
    let frameCount = channels[0].count

    let dsp = EqualizerDSP()
    dsp.prepare(sampleRate: sampleRate, channelCount: channelCount)
    dsp.update(settings: settings, immediate: true)
    if let outputGain { dsp.setOutputGain(outputGain) }

    let ablPointer = AudioBufferList.allocate(maximumBuffers: channelCount)
    defer { UnsafeMutableRawPointer(ablPointer.unsafeMutablePointer).deallocate() }
    ablPointer.count = channelCount

    var owned: [UnsafeMutablePointer<Float>] = []
    for ch in 0..<channelCount {
        let p = UnsafeMutablePointer<Float>.allocate(capacity: frameCount)
        for i in 0..<frameCount { p[i] = channels[ch][i] }
        owned.append(p)
        ablPointer[ch] = AudioBuffer(mNumberChannels: 1,
                                     mDataByteSize: UInt32(frameCount * MemoryLayout<Float>.size),
                                     mData: p)
    }
    dsp.processAudioBufferList(ablPointer.unsafeMutablePointer, frameCount: frameCount,
                               isNonInterleaved: true, channelCount: channelCount)
    var result: [[Float]] = []
    for p in owned {
        result.append((0..<frameCount).map { p[$0] })
        p.deallocate()
    }
    return result
}

@Suite struct EqualizerDSPTests {
    @Test func flatAndDisabledEqualizerLeaveASineUntouched() {
        let input = sine(frequency: 440, count: 8_000)
        let flat = process(input, settings: EqualizerSettings(isEnabled: true))
        let disabled = process(input, settings: EqualizerSettings(isEnabled: false))

        var maxError = 0.0
        for i in input.indices {
            maxError = max(maxError, abs(Double(flat[i] - input[i])))
            maxError = max(maxError, abs(Double(disabled[i] - input[i])))
        }
        #expect(maxError < 1e-6)
    }

    @Test func bassBoostRaisesALowToneAndLeavesHighTonesAlone() {
        var settings = EqualizerSettings(isEnabled: true)
        settings.setBand(1, gainDB: 12)   // 64 Hz

        let low = sine(frequency: 64, count: 40_000, amplitude: 0.1)
        let high = sine(frequency: 8_000, count: 40_000, amplitude: 0.1)

        #expect(steadyStateGainDB(processed: process(low, settings: settings), original: low) > 6)
        #expect(abs(steadyStateGainDB(processed: process(high, settings: settings), original: high)) < 1.5)
    }

    @Test func trebleBoostRaisesAHighToneAndLeavesLowTonesAlone() {
        var settings = EqualizerSettings(isEnabled: true)
        settings.setBand(8, gainDB: 12)   // 8 kHz

        let low = sine(frequency: 64, count: 40_000, amplitude: 0.1)
        let high = sine(frequency: 8_000, count: 40_000, amplitude: 0.1)

        #expect(steadyStateGainDB(processed: process(high, settings: settings), original: high) > 6)
        #expect(abs(steadyStateGainDB(processed: process(low, settings: settings), original: low)) < 1.5)
    }

    @Test func negativePreampHalvesTheAmplitude() {
        var settings = EqualizerSettings(isEnabled: true)
        settings.setPreamp(-6)

        let input = sine(frequency: 440, count: 20_000, amplitude: 0.5)
        let output = process(input, settings: settings)

        let ratio = rms(output[...]) / rms(input[...])
        #expect(abs(ratio - 0.5) < 0.02)
    }

    @Test func softClippingKeepsExtremeBoostsBounded() {
        var settings = EqualizerSettings(isEnabled: true)
        settings.setPreamp(12)
        settings.setBand(5, gainDB: 12)   // 1 kHz

        let input = sine(frequency: 1_000, count: 40_000, amplitude: 0.5)
        let output = process(input, settings: settings)

        #expect(output.allSatisfy { abs($0) <= 1.0 })
    }

    @Test func peakLimiterBoundsAndStereoLinksWithoutSquaringTheWave() {
        var settings = EqualizerSettings(isEnabled: true)
        settings.setPreamp(12)
        settings.setBand(5, gainDB: 12)   // 1 kHz

        let frameCount = 40_000
        let input = sine(frequency: 1_000, count: frameCount, amplitude: 0.95)
        let output = processStereo([input, input], settings: settings)

        // Strictly bounded (0.99 hard clip, limiter ceiling 0.92).
        for channel in output {
            #expect(channel.allSatisfy { abs($0) <= 0.99 })
        }

        // Stereo-linked: identical left/right stay identical (a single gain rides both channels).
        #expect(output[0] == output[1])

        // After the first transient the waveform preserves its sinusoidal shape instead of collapsing into a clipped
        // square wave: the crest factor stays near sqrt(2), and the peak envelope settles near the 0.92 ceiling.
        let skip = 4_000
        let settled = output[0][skip...]
        let peak = settled.map { abs(Double($0)) }.max() ?? 0
        let crest = peak / rms(settled)
        #expect(peak > 0.85 && peak < 0.95, "settled peak should sit near the 0.92 ceiling, got \(peak)")
        #expect(crest > 1.25, "crest factor collapsed toward a square wave: \(crest)")
    }

    @Test func smoothedOutputGainRampsWithoutClicksAndBypassesAtUnity() {
        let frameCount = 8_000
        let input = sine(frequency: 440, count: frameCount, amplitude: 0.5)

        // 1.0 with EQ disabled leaves the buffer bit-for-bit identical (zero-cost bypass).
        let unity = processStereo([input, input], settings: EqualizerSettings(isEnabled: false))
        #expect(unity[0] == input)
        #expect(unity[1] == input)

        // 0.5 gain ramps smoothly from 1.0 down to half amplitude over a constant signal.
        let constant = [Float](repeating: 0.5, count: frameCount)
        let half = processStereo([constant, constant], settings: EqualizerSettings(isEnabled: false), outputGain: 0.5)
        #expect(abs(Double(half[0][0]) - 0.5) < 0.01, "the very first sample is barely attenuated")
        #expect(abs(Double(half[0][frameCount - 1]) - 0.25) < 0.01, "the tail settles at half amplitude")
        #expect(half[0][0] > half[0][200] && half[0][200] > half[0][frameCount - 1],
                "the gain ramps monotonically instead of jumping to the target")

        // 0.0 produces silence once the ramp completes.
        let muted = processStereo([input, input], settings: EqualizerSettings(isEnabled: false), outputGain: 0.0)
        #expect(rms(muted[0][6_000...]) < 0.001, "the muted tail should be silent")
    }

    @Test func interleavedAndNonInterleavedBufferListsProcessCleanly() {
        var settings = EqualizerSettings(isEnabled: true)
        settings.setBand(5, gainDB: 12)   // 1 kHz

        let frameCount = 20_000
        let channelA = sine(frequency: 1_000, count: frameCount, amplitude: 0.1)
        let channelB = sine(frequency: 1_000, count: frameCount, amplitude: 0.1, phase: .pi / 2)

        let nonInterleaved = processBufferList([channelA, channelB], isNonInterleaved: true, settings: settings)
        let interleaved = processBufferList([channelA, channelB], isNonInterleaved: false, settings: settings)

        for channels in [nonInterleaved, interleaved] {
            for channel in channels {
                #expect(steadyStateGainDB(processed: channel, original: channelA) > 6)
            }
        }
    }

    @Test func togglingEqualizerOnMidSineRampsSmoothlyWithoutASpike() {
        let frameCount = 8_000
        let input = sine(frequency: 1_000, count: frameCount, amplitude: 0.1)

        let dsp = EqualizerDSP()
        dsp.prepare(sampleRate: sampleRate, channelCount: 1)
        dsp.update(settings: EqualizerSettings(isEnabled: false), immediate: true)

        var out = input
        // The first half is a dry pass-through (EQ off → zero-cost bypass).
        out.withUnsafeMutableBufferPointer { buffer in
            dsp.processBuffer(buffer.baseAddress!, frameCount: 4_000, channel: 0, stride: 1)
        }
        #expect(Array(out[0..<4_000]) == Array(input[0..<4_000]), "EQ off must leave the dry signal bit-for-bit identical")

        // Toggle EQ on mid-sine: the wet/dry mix ramps from 0 to 1 over ~25 ms instead of jumping.
        var enabled = EqualizerSettings(isEnabled: true)
        enabled.setBand(5, gainDB: 6)   // 1 kHz
        dsp.update(settings: enabled)

        out.withUnsafeMutableBufferPointer { buffer in
            dsp.processBuffer(buffer.baseAddress! + 4_000, frameCount: 4_000, channel: 0, stride: 1)
        }

        // No spike: the first rendered sample after the toggle is still essentially the dry sample.
        #expect(abs(Double(out[4_000]) - Double(input[4_000])) < 0.01,
                "the first sample after the toggle must not jump: \(out[4_000]) vs \(input[4_000])")

        // The tail (well past 25 ms) settles at the full +6 dB boost.
        let gainDB = 20 * log10(rms(out[7_000...]) / rms(input[7_000...]))
        #expect(gainDB > 4, "the tail should reach the +6 dB boost, got \(gainDB)")
    }

    private func processBufferList(_ channels: [[Float]], isNonInterleaved: Bool, settings: EqualizerSettings) -> [[Float]] {
        let channelCount = channels.count
        let frameCount = channels[0].count

        let dsp = EqualizerDSP()
        dsp.prepare(sampleRate: sampleRate, channelCount: channelCount)
        dsp.update(settings: settings, immediate: true)

        let bufferCount = isNonInterleaved ? channelCount : 1
        let ablPointer = AudioBufferList.allocate(maximumBuffers: max(bufferCount, 1))
        defer { UnsafeMutableRawPointer(ablPointer.unsafeMutablePointer).deallocate() }
        ablPointer.count = bufferCount

        var result: [[Float]] = []

        if isNonInterleaved {
            var owned: [UnsafeMutablePointer<Float>] = []
            for ch in 0..<channelCount {
                let p = UnsafeMutablePointer<Float>.allocate(capacity: frameCount)
                for i in 0..<frameCount { p[i] = channels[ch][i] }
                owned.append(p)
                ablPointer[ch] = AudioBuffer(mNumberChannels: 1,
                                             mDataByteSize: UInt32(frameCount * MemoryLayout<Float>.size),
                                             mData: p)
            }
            dsp.processAudioBufferList(ablPointer.unsafeMutablePointer, frameCount: frameCount,
                                       isNonInterleaved: true, channelCount: channelCount)
            for p in owned {
                result.append((0..<frameCount).map { p[$0] })
                p.deallocate()
            }
        } else {
            let interleaved = UnsafeMutablePointer<Float>.allocate(capacity: frameCount * channelCount)
            defer { interleaved.deallocate() }
            for i in 0..<frameCount {
                for ch in 0..<channelCount { interleaved[i * channelCount + ch] = channels[ch][i] }
            }
            ablPointer[0] = AudioBuffer(mNumberChannels: UInt32(channelCount),
                                        mDataByteSize: UInt32(frameCount * channelCount * MemoryLayout<Float>.size),
                                        mData: interleaved)
            dsp.processAudioBufferList(ablPointer.unsafeMutablePointer, frameCount: frameCount,
                                       isNonInterleaved: false, channelCount: channelCount)
            for ch in 0..<channelCount {
                result.append((0..<frameCount).map { interleaved[$0 * channelCount + ch] })
            }
        }

        return result
    }
}

@Suite struct DeckGainStateTests {
    private final class CallbackLog: @unchecked Sendable {
        var values: [Bool] = []
    }

    @Test func clampsGainAndTracksTapActivityAndFiresCallbacks() {
        let log = CallbackLog()
        let state = DeckGainState(initialGain: 2.0, onTapActiveChanged: { log.values.append($0) })

        #expect(state.targetGain == 1.0, "the initial gain is clamped to 1.0")
        #expect(state.isTapActive == false)
        #expect(state.targetGainIfAvailable() == 1.0)

        state.setTargetGain(-0.5)
        #expect(state.targetGain == 0.0)
        state.setTargetGain(0.4)
        #expect(abs(state.targetGain - 0.4) < 0.001)
        #expect(abs(state.targetGainIfAvailable()! - 0.4) < 0.001)

        state.setTapActive(true)
        state.setTapActive(true)    // no change → no callback
        state.setTapActive(false)
        state.setTapActive(false)   // no change → no callback
        #expect(log.values == [true, false])
        #expect(state.isTapActive == false)
    }
}

@Suite struct EqualizerSettingsTests {
    @Test func gainsAreClampedAndArraysNormalizedToTenBands() {
        let settings = EqualizerSettings(isEnabled: true, bandGainsDB: [20, -20, 0], preampDB: 99)
        #expect(settings.bandGainsDB == [12, -12, 0, 0, 0, 0, 0, 0, 0, 0])
        #expect(settings.preampDB == 12)

        let long = EqualizerSettings(bandGainsDB: (0..<20).map(Double.init))
        #expect(long.bandGainsDB.count == 10)
        #expect(long.bandGainsDB.last == 9)

        let nan = EqualizerSettings(bandGainsDB: [.nan, .infinity, 5])
        #expect(nan.bandGainsDB[0] == 0)
        #expect(nan.bandGainsDB[1] == 0)
        #expect(nan.bandGainsDB[2] == 5)
    }

    @Test func applyingAPresetCopiesItsBandsAndCustomKeepsTheCurrentOnes() {
        var settings = EqualizerSettings()
        settings.applyPreset(.bassBoost)
        #expect(settings.preset == .bassBoost)
        #expect(settings.bandGainsDB == EqualizerPreset.bassBoost.bandGainsDB)

        settings.applyPreset(.custom)
        #expect(settings.preset == .custom)
        #expect(settings.bandGainsDB == EqualizerPreset.bassBoost.bandGainsDB, "custom keeps the current curve")
    }

    @Test func setBandSwitchesToCustomAndResetRestoresFlatKeepingEnabled() {
        var settings = EqualizerSettings(isEnabled: true)
        settings.setBand(3, gainDB: 7)
        #expect(settings.preset == .custom)
        #expect(settings.bandGainsDB[3] == 7)

        settings.reset()
        #expect(settings.preset == .flat)
        #expect(settings.bandGainsDB == EqualizerPreset.flat.bandGainsDB)
        #expect(settings.preampDB == 0)
        #expect(settings.isEnabled)
    }

    @Test func setBandAndSetPreampGuardOutOfRangeIndices() {
        var settings = EqualizerSettings()
        settings.setBand(99, gainDB: 5)
        settings.setBand(-1, gainDB: 5)
        #expect(settings.bandGainsDB.allSatisfy { $0 == 0 })

        settings.setPreamp(50)
        #expect(settings.preampDB == 12)
    }

    @Test func effectivelyFlatDetectsBypass() {
        #expect(EqualizerSettings().isEffectivelyFlat)
        #expect(EqualizerSettings(isEnabled: true).isEffectivelyFlat)
        #expect(!EqualizerSettings(preampDB: 0.5).isEffectivelyFlat)
        #expect(!EqualizerSettings(bandGainsDB: [0.5] + [Double](repeating: 0, count: 9)).isEffectivelyFlat)
    }

    @Test func streamingSettingsDecodeLegacyJSONAndRoundTrip() throws {
        let legacy = Data(#"{"wifi":320,"cellular":96,"autoplay":false}"#.utf8)
        let decoded = try JSONDecoder().decode(StreamingSettings.self, from: legacy)
        #expect(decoded.crossfadeSeconds == 0)
        #expect(decoded.equalizer == EqualizerSettings())
        #expect(decoded.equalizer.isEnabled == false)

        var full = StreamingSettings(wifi: .kbps256, cellular: .kbps128, crossfadeSeconds: 6)
        full.equalizer = EqualizerSettings(isEnabled: true, preset: .rock, preampDB: -2)
        let data = try JSONEncoder().encode(full)
        let reopened = try JSONDecoder().decode(StreamingSettings.self, from: data)
        #expect(reopened == full)
    }

    @Test func crossfadeSecondsIsClampedOnDecode() throws {
        let data = Data(#"{"wifi":320,"cellular":96,"crossfadeSeconds":99}"#.utf8)
        #expect(try JSONDecoder().decode(StreamingSettings.self, from: data).crossfadeSeconds == 12)
    }
}

@Suite struct ProgressiveTranscodeURLTests {
    private func queryItems(_ url: URL) -> [String: String] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    @Test func progressiveTranscodeUsesHTTPMP3AndKeepsDirectPlayContainers() throws {
        let builder = StreamURLBuilder(serverURL: URL(string: "https://music.test")!, userID: "u", deviceID: "d", accessToken: "t")
        let url = try #require(builder.url(forTrack: "abc", preferProgressiveTranscode: true))
        let items = queryItems(url)
        #expect(items["TranscodingProtocol"] == "http")
        #expect(items["TranscodingContainer"] == "mp3")
        #expect(items["AudioCodec"] == "mp3")
        #expect(items["Container"] == "mp3,aac,m4a,m4b,flac,alac,wav")
    }

    @Test func defaultURLKeepsHLSFallback() throws {
        let builder = StreamURLBuilder(serverURL: URL(string: "https://music.test")!, userID: "u", deviceID: "d", accessToken: "t")
        let items = queryItems(try #require(builder.url(forTrack: "abc")))
        #expect(items["TranscodingProtocol"] == "hls")
        #expect(items["TranscodingContainer"] == "ts")
        #expect(items["AudioCodec"] == "aac")
    }
}
