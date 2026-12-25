import AVFoundation
import AudioToolbox
import CoreMedia
import Foundation
import MediaToolbox
import os

/// Normalized (`a0 == 1`) double-precision biquad coefficients, in Audio EQ Cookbook form.
public struct BiquadCoefficients: Sendable, Equatable {
    public let b0, b1, b2, a1, a2: Double

    public init(b0: Double, b1: Double, b2: Double, a1: Double, a2: Double) {
        self.b0 = b0
        self.b1 = b1
        self.b2 = b2
        self.a1 = a1
        self.a2 = a2
    }

    public static let unity = BiquadCoefficients(b0: 1, b1: 0, b2: 0, a1: 0, a2: 0)

    public static func lowShelf(frequency: Double, sampleRate: Double, gainDB: Double, slope: Double = 1.0) -> BiquadCoefficients {
        guard valid(frequency: frequency, sampleRate: sampleRate, gainDB: gainDB) else { return .unity }
        let a = pow(10.0, gainDB / 40.0)
        let w0 = 2.0 * .pi * frequency / sampleRate
        let cosW0 = cos(w0)
        let sinW0 = sin(w0)
        let alpha = sinW0 / 2.0 * sqrt((a + 1.0 / a) * (1.0 / slope - 1.0) + 2.0)
        let sqrtA2 = 2.0 * sqrt(a) * alpha
        let b0 = a * ((a + 1.0) - (a - 1.0) * cosW0 + sqrtA2)
        let b1 = 2.0 * a * ((a - 1.0) - (a + 1.0) * cosW0)
        let b2 = a * ((a + 1.0) - (a - 1.0) * cosW0 - sqrtA2)
        let a0 = (a + 1.0) + (a - 1.0) * cosW0 + sqrtA2
        let a1 = -2.0 * ((a - 1.0) + (a + 1.0) * cosW0)
        let a2 = (a + 1.0) + (a - 1.0) * cosW0 - sqrtA2
        return BiquadCoefficients(b0: b0 / a0, b1: b1 / a0, b2: b2 / a0, a1: a1 / a0, a2: a2 / a0)
    }

    public static func peaking(frequency: Double, sampleRate: Double, gainDB: Double, q: Double = 1.4142135623730951) -> BiquadCoefficients {
        guard valid(frequency: frequency, sampleRate: sampleRate, gainDB: gainDB) else { return .unity }
        let a = pow(10.0, gainDB / 40.0)
        let w0 = 2.0 * .pi * frequency / sampleRate
        let cosW0 = cos(w0)
        let alpha = sin(w0) / (2.0 * q)
        let b0 = 1.0 + alpha * a
        let b1 = -2.0 * cosW0
        let b2 = 1.0 - alpha * a
        let a0 = 1.0 + alpha / a
        let a1 = -2.0 * cosW0
        let a2 = 1.0 - alpha / a
        return BiquadCoefficients(b0: b0 / a0, b1: b1 / a0, b2: b2 / a0, a1: a1 / a0, a2: a2 / a0)
    }

    public static func highShelf(frequency: Double, sampleRate: Double, gainDB: Double, slope: Double = 1.0) -> BiquadCoefficients {
        guard valid(frequency: frequency, sampleRate: sampleRate, gainDB: gainDB) else { return .unity }
        let a = pow(10.0, gainDB / 40.0)
        let w0 = 2.0 * .pi * frequency / sampleRate
        let cosW0 = cos(w0)
        let sinW0 = sin(w0)
        let alpha = sinW0 / 2.0 * sqrt((a + 1.0 / a) * (1.0 / slope - 1.0) + 2.0)
        let sqrtA2 = 2.0 * sqrt(a) * alpha
        let b0 = a * ((a + 1.0) + (a - 1.0) * cosW0 + sqrtA2)
        let b1 = -2.0 * a * ((a - 1.0) + (a + 1.0) * cosW0)
        let b2 = a * ((a + 1.0) + (a - 1.0) * cosW0 - sqrtA2)
        let a0 = (a + 1.0) - (a - 1.0) * cosW0 + sqrtA2
        let a1 = 2.0 * ((a - 1.0) - (a + 1.0) * cosW0)
        let a2 = (a + 1.0) - (a - 1.0) * cosW0 - sqrtA2
        return BiquadCoefficients(b0: b0 / a0, b1: b1 / a0, b2: b2 / a0, a1: a1 / a0, a2: a2 / a0)
    }

    private static func valid(frequency: Double, sampleRate: Double, gainDB: Double) -> Bool {
        sampleRate > 0 && frequency > 0 && frequency < sampleRate * 0.45 && abs(gainDB) >= 0.01
    }
}

/// A fixed 10-band double-precision biquad cascade. All mutable state lives on the audio render thread once a tap is
/// attached, so its methods allocate nothing while processing. Tests drive it directly on the main actor.
public final class EqualizerDSP: @unchecked Sendable {
    private static let bandCount = EqualizerSettings.bandCount
    private static let softClipThreshold = 0.95
    private static let softClipKnee = 0.05

    private var coefficients = [BiquadCoefficients](repeating: .unity, count: EqualizerDSP.bandCount)
    private var z1: [Double] = []
    private var z2: [Double] = []
    private var sampleRate: Double = 44_100
    private var channelCount = 2
    private var preampLinear: Double = 1
    private var isActive = false
    private var settings = EqualizerSettings()

    public init() {}

    /// Recomputes the coefficient bank for the current sample rate and channel count, resetting the delay lines.
    public func prepare(sampleRate: Double, channelCount: Int) {
        self.sampleRate = sampleRate > 0 ? sampleRate : 44_100
        self.channelCount = max(1, channelCount)
        let count = self.channelCount * Self.bandCount
        z1 = [Double](repeating: 0, count: count)
        z2 = [Double](repeating: 0, count: count)
        recomputeCoefficients()
    }

    /// Applies new equalizer settings in place (no allocation), recomputing the coefficient bank.
    public func update(settings: EqualizerSettings) {
        self.settings = settings
        isActive = settings.isEnabled && !settings.isEffectivelyFlat
        preampLinear = pow(10.0, settings.preampDB / 20.0)
        recomputeCoefficients()
    }

    public func resetState() {
        for i in z1.indices {
            z1[i] = 0
            z2[i] = 0
        }
    }

    private func recomputeCoefficients() {
        for i in 0..<Self.bandCount {
            let frequency = EqualizerSettings.frequenciesHz[i]
            let gain = settings.bandGainsDB.indices.contains(i) ? settings.bandGainsDB[i] : 0
            if i == 0 {
                coefficients[i] = .lowShelf(frequency: frequency, sampleRate: sampleRate, gainDB: gain)
            } else if i == Self.bandCount - 1 {
                coefficients[i] = .highShelf(frequency: frequency, sampleRate: sampleRate, gainDB: gain)
            } else {
                coefficients[i] = .peaking(frequency: frequency, sampleRate: sampleRate, gainDB: gain)
            }
        }
    }

    /// Processes one channel of Float32 samples in place. A no-op when the equalizer is inactive.
    public func processBuffer(_ samples: UnsafeMutablePointer<Float>, frameCount: Int, channel: Int, stride: Int = 1) {
        guard isActive, frameCount > 0, channel >= 0, channel < channelCount else { return }
        let zBase = channel * Self.bandCount
        for frame in 0..<frameCount {
            let index = frame * stride
            var y = Double(samples[index]) * preampLinear
            for band in 0..<Self.bandCount {
                let stateIndex = zBase + band
                let c = coefficients[band]
                let output = c.b0 * y + z1[stateIndex]
                z1[stateIndex] = c.b1 * y - c.a1 * output + z2[stateIndex]
                z2[stateIndex] = c.b2 * y - c.a2 * output
                y = output
            }
            let magnitude = abs(y)
            if magnitude > Self.softClipThreshold {
                let excess = magnitude - Self.softClipThreshold
                y = copysign(Self.softClipThreshold + Self.softClipKnee * tanh(excess / Self.softClipKnee), y)
            }
            samples[index] = Float(y)
        }
    }

    /// Processes a whole `AudioBufferList`, handling interleaved and non-interleaved Float32 layouts.
    public func processAudioBufferList(_ bufferList: UnsafeMutablePointer<AudioBufferList>, frameCount: Int,
                                       isNonInterleaved: Bool, channelCount: Int) {
        guard isActive, frameCount > 0 else { return }
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        if isNonInterleaved {
            let count = min(buffers.count, channelCount)
            for channel in 0..<count {
                guard let data = buffers[channel].mData?.assumingMemoryBound(to: Float.self) else { continue }
                processBuffer(data, frameCount: frameCount, channel: channel, stride: 1)
            }
        } else {
            guard let first = buffers.first, let data = first.mData?.assumingMemoryBound(to: Float.self) else { return }
            for channel in 0..<channelCount {
                processBuffer(data.advanced(by: channel), frameCount: frameCount, channel: channel, stride: channelCount)
            }
        }
    }
}

/// A lock-free bridge between the main thread (settings updates) and the render thread (snapshot reads). The render
/// thread uses `snapshotIfAvailable()`, which never blocks; it just sees the previous revision if a write is in flight.
public final class EqualizerTapState: @unchecked Sendable {
    private let lock: OSAllocatedUnfairLock<(revision: UInt64, settings: EqualizerSettings)>

    public init(_ settings: EqualizerSettings = EqualizerSettings()) {
        lock = OSAllocatedUnfairLock(initialState: (revision: 0, settings: settings))
    }

    public func update(_ settings: EqualizerSettings) {
        lock.withLock { state in
            state.revision &+= 1
            state.settings = settings
        }
    }

    public func snapshotIfAvailable() -> (revision: UInt64, settings: EqualizerSettings)? {
        lock.withLockIfAvailable { $0 }
    }
}

/// Builds the `AVAudioMix` that attaches a `MTAudioProcessingTap` to an audio track, running the real-time equalizer.
public enum EqualizerAudioTap {
    final class TapContext: @unchecked Sendable {
        let state: EqualizerTapState
        let dsp = EqualizerDSP()
        var appliedRevision: UInt64 = 0
        var sampleRate: Double = 44_100
        var channelCount = 2
        var isNonInterleaved = true
        var isFloat32 = true

        init(state: EqualizerTapState) {
            self.state = state
        }
    }

    public static func makeAudioMix(for track: AVAssetTrack, state: EqualizerTapState) -> AVAudioMix? {
        let context = TapContext(state: state)
        var tapOut: MTAudioProcessingTap?
        let status = withExtendedLifetime(context) { () -> OSStatus in
            var callbacks = MTAudioProcessingTapCallbacks(
                version: kMTAudioProcessingTapCallbacksVersion_0,
                clientInfo: Unmanaged.passUnretained(context).toOpaque(),
                init: { _, clientInfo, tapStorageOut in
                    guard let clientInfo else { return }
                    _ = Unmanaged<TapContext>.fromOpaque(clientInfo).retain()
                    tapStorageOut.pointee = clientInfo
                },
                finalize: { tap in
                    let storage = MTAudioProcessingTapGetStorage(tap)
                    Unmanaged<TapContext>.fromOpaque(storage).release()
                },
                prepare: { tap, _, processingFormat in
                    guard let context = equalizerTapContext(from: tap) else { return }
                    let asbd = processingFormat.pointee
                    context.isFloat32 = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0 && asbd.mBitsPerChannel == 32
                    context.isNonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
                    context.sampleRate = asbd.mSampleRate
                    context.channelCount = Int(asbd.mChannelsPerFrame)
                    context.dsp.prepare(sampleRate: asbd.mSampleRate, channelCount: context.channelCount)
                    if let snapshot = context.state.snapshotIfAvailable() {
                        context.dsp.update(settings: snapshot.settings)
                        context.appliedRevision = snapshot.revision
                    }
                },
                unprepare: { tap in
                    guard let context = equalizerTapContext(from: tap) else { return }
                    context.dsp.resetState()
                },
                process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
                    let status = MTAudioProcessingTapGetSourceAudio(tap, numberFrames, bufferListInOut, flagsOut, nil, numberFramesOut)
                    guard status == noErr, numberFramesOut.pointee > 0 else { return }
                    guard let context = equalizerTapContext(from: tap), context.isFloat32 else { return }
                    if let snapshot = context.state.snapshotIfAvailable(), snapshot.revision != context.appliedRevision {
                        context.dsp.update(settings: snapshot.settings)
                        context.appliedRevision = snapshot.revision
                    }
                    context.dsp.processAudioBufferList(bufferListInOut, frameCount: Int(numberFramesOut.pointee),
                                                       isNonInterleaved: context.isNonInterleaved, channelCount: context.channelCount)
                }
            )
            return MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tapOut)
        }
        guard status == noErr, let tapOut else { return nil }

        let inputParameters = AVMutableAudioMixInputParameters(track: track)
        inputParameters.audioTapProcessor = tapOut
        let mix = AVMutableAudioMix()
        mix.inputParameters = [inputParameters]
        return mix
    }
}

private func equalizerTapContext(from tap: MTAudioProcessingTap) -> EqualizerAudioTap.TapContext? {
    Unmanaged<EqualizerAudioTap.TapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
}
