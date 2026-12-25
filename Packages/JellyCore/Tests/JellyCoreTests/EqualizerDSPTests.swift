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
    dsp.update(settings: settings)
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

    private func processBufferList(_ channels: [[Float]], isNonInterleaved: Bool, settings: EqualizerSettings) -> [[Float]] {
        let channelCount = channels.count
        let frameCount = channels[0].count

        let dsp = EqualizerDSP()
        dsp.prepare(sampleRate: sampleRate, channelCount: channelCount)
        dsp.update(settings: settings)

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
