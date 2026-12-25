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

/// Per-deck gain state bridged to the audio render thread. The render thread reads the target gain with a non-blocking
/// lock (`withLockIfAvailable`), so the main thread can drag the volume (or run a crossfade) without ever stalling the
/// real-time audio callback. `onTapActiveChanged` fires on the tap's `prepare`/`unprepare`/`finalize` lifecycle
/// callbacks (never the render callback), so the backend can switch `AVPlayer.volume` between "tap-driven gain" and
/// "raw volume" without any actor hop or allocation on the audio thread.
public final class DeckGainState: @unchecked Sendable {
    private struct State {
        var targetGain: Float
        var isTapActive: Bool
    }

    private let lock: OSAllocatedUnfairLock<State>
    public var onTapActiveChanged: (@Sendable (Bool) -> Void)?

    public init(initialGain: Float = 1, onTapActiveChanged: (@Sendable (Bool) -> Void)? = nil) {
        lock = OSAllocatedUnfairLock(initialState: State(targetGain: Self.clamp(initialGain), isTapActive: false))
        self.onTapActiveChanged = onTapActiveChanged
    }

    public func setTargetGain(_ gain: Float) {
        let clamped = Self.clamp(gain)
        lock.withLock { $0.targetGain = clamped }
    }

    public var targetGain: Float {
        lock.withLock { $0.targetGain }
    }

    public var isTapActive: Bool {
        lock.withLock { $0.isTapActive }
    }

    public func setTapActive(_ active: Bool) {
        let changed = lock.withLock { state -> Bool in
            guard state.isTapActive != active else { return false }
            state.isTapActive = active
            return true
        }
        if changed {
            onTapActiveChanged?(active)
        }
    }

    /// Never blocks: the render thread uses this and simply sees the previous value if a write is in flight.
    public func targetGainIfAvailable() -> Float? {
        lock.withLockIfAvailable { $0.targetGain }
    }

    private static func clamp(_ gain: Float) -> Float {
        min(max(gain, 0), 1)
    }
}

/// A fixed 10-band double-precision biquad cascade with a stereo-linked brickwall peak limiter and a per-sample smoothed
/// output gain. All mutable state lives on the audio render thread once a tap is attached, so its methods allocate
/// nothing while processing (the scratch buffer and delay lines are pre-allocated in `prepare`). Tests drive it directly.
public final class EqualizerDSP: @unchecked Sendable {
    private static let bandCount = EqualizerSettings.bandCount
    private static let limiterCeiling: Double = 0.92
    private static let limiterReleaseSeconds: Double = 0.080

    private var coefficients = [BiquadCoefficients](repeating: .unity, count: EqualizerDSP.bandCount)
    private var z1: [Double] = []
    private var z2: [Double] = []
    private var frameScratch: [Double] = []
    private var sampleRate: Double = 44_100
    private var channelCount = 2
    private var preampLinear: Double = 1
    private var isActive = false
    private var settings = EqualizerSettings()

    // Wet/dry mix smoothing: a 25 ms one-pole ramp between the dry signal and the filtered signal so toggling the
    // equalizer never clicks or pops. `currentWetMix` lives entirely on the render thread once the tap is attached.
    private var currentWetMix: Double = 0.0
    private var targetWetMix: Double = 0.0
    private var wetSmoothingCoeff: Double = 0.999

    // Stereo-linked brickwall peak limiter: instant attack (zero overshoot), 80 ms release. A single gain rides every
    // channel so the stereo image never tilts during loud passages.
    private var limiterGain: Double = 1.0
    private var limiterReleaseCoeff: Double = 0.999

    // Per-sample smoothed output gain (volume, ReplayGain, crossfade): a 10 ms one-pole low-pass that removes every
    // zipper/click on volume drag and crossfade, and a zero-cost bypass when neither EQ nor gain is active.
    private var currentOutputGain: Double = 1.0
    private var targetOutputGain: Double = 1.0
    private var gainSmoothingCoeff: Double = 0.995

    public init() {}

    /// Recomputes the coefficient bank for the current sample rate and channel count, resetting the delay lines and
    /// pre-allocating the render-thread scratch buffers.
    public func prepare(sampleRate: Double, channelCount: Int) {
        self.sampleRate = sampleRate > 0 ? sampleRate : 44_100
        self.channelCount = max(1, channelCount)
        let count = self.channelCount * Self.bandCount
        z1 = [Double](repeating: 0, count: count)
        z2 = [Double](repeating: 0, count: count)
        frameScratch = [Double](repeating: 0, count: self.channelCount)
        limiterGain = 1.0
        limiterReleaseCoeff = exp(-1.0 / (Self.limiterReleaseSeconds * self.sampleRate))
        gainSmoothingCoeff = exp(-1.0 / (0.010 * self.sampleRate))
        wetSmoothingCoeff = exp(-1.0 / (0.025 * self.sampleRate))
        recomputeCoefficients()
    }

    /// Applies new equalizer settings in place (no allocation), recomputing the coefficient bank. `immediate` snaps the
    /// wet/dry mix straight to its target (used by the tap's `prepare` so a track starts cleanly at its final state);
    /// otherwise the mix ramps over ~25 ms to avoid a click when the EQ is toggled mid-song.
    public func update(settings: EqualizerSettings, immediate: Bool = false) {
        self.settings = settings
        let active = settings.isEnabled && !settings.isEffectivelyFlat
        let wasActive = isActive
        isActive = active
        targetWetMix = active ? 1.0 : 0.0
        if immediate {
            currentWetMix = targetWetMix
        }
        // Turning the EQ on from dry starts the 0→1 wet ramp from a clean filter: reset the delay lines and limiter so
        // stale state from an earlier track or setting never bleeds into the start of the ramp.
        if active && !wasActive {
            for i in z1.indices {
                z1[i] = 0
                z2[i] = 0
            }
            limiterGain = 1.0
        }
        preampLinear = pow(10.0, settings.preampDB / 20.0)
        recomputeCoefficients()
    }

    public func resetState() {
        for i in z1.indices {
            z1[i] = 0
            z2[i] = 0
        }
        limiterGain = 1.0
    }

    /// Sets the smoothed output gain target. `immediate` snaps the current gain too (used by the tap's `prepare` so the
    /// very first rendered sample starts at the deck's exact gain).
    public func setOutputGain(_ gain: Float, immediate: Bool = false) {
        let clamped = Double(min(max(gain, 0), 1))
        targetOutputGain = clamped
        if immediate {
            currentOutputGain = clamped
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

    @inline(__always)
    private func advanceOutputGain() {
        let diff = targetOutputGain - currentOutputGain
        if abs(diff) < 1e-6 {
            currentOutputGain = targetOutputGain
        } else {
            currentOutputGain = targetOutputGain + (currentOutputGain - targetOutputGain) * gainSmoothingCoeff
        }
    }

    @inline(__always)
    private func advanceWetMix() {
        let diff = targetWetMix - currentWetMix
        if abs(diff) < 1e-5 {
            currentWetMix = targetWetMix
        } else {
            currentWetMix = targetWetMix + (currentWetMix - targetWetMix) * wetSmoothingCoeff
        }
    }

    @inline(__always)
    private func applyEQ(_ input: Double, channel: Int) -> Double {
        var y = input * preampLinear
        let zBase = channel * Self.bandCount
        for band in 0..<Self.bandCount {
            let stateIndex = zBase + band
            let c = coefficients[band]
            let output = c.b0 * y + z1[stateIndex]
            z1[stateIndex] = c.b1 * y - c.a1 * output + z2[stateIndex]
            z2[stateIndex] = c.b2 * y - c.a2 * output
            y = output
        }
        return y
    }

    /// Processes one channel of Float32 samples in place. Mirrors `processAudioBufferList` (same limiter and output-gain
    /// smoothing) so single-channel unit tests exercise the exact same DSP behavior as the real tap.
    public func processBuffer(_ samples: UnsafeMutablePointer<Float>, frameCount: Int, channel: Int, stride: Int = 1) {
        guard frameCount > 0, channel >= 0, channel < channelCount else { return }
        let needsWet = currentWetMix > 1e-5 || targetWetMix > 1e-5
        let needsGain = abs(currentOutputGain - 1.0) > 1e-6 || abs(targetOutputGain - 1.0) > 1e-6
        guard needsWet || needsGain else { return }
        for frame in 0..<frameCount {
            advanceOutputGain()
            advanceWetMix()
            let index = frame * stride
            let dry = Double(samples[index])
            var y = dry
            if needsWet {
                let wet = applyEQ(dry, channel: channel)
                let peak = abs(wet)
                let desiredLimiter = peak > Self.limiterCeiling ? Self.limiterCeiling / peak : 1.0
                if desiredLimiter < limiterGain {
                    limiterGain = desiredLimiter
                } else {
                    limiterGain = desiredLimiter + (limiterGain - desiredLimiter) * limiterReleaseCoeff
                }
                let limitedWet = wet * limiterGain
                y = currentWetMix >= 0.9999 ? limitedWet : dry * (1.0 - currentWetMix) + limitedWet * currentWetMix
                y = min(max(y * currentOutputGain, -0.99), 0.99)
            } else {
                y *= currentOutputGain
            }
            samples[index] = Float(y)
        }
    }

    /// Processes a whole `AudioBufferList`, handling interleaved and non-interleaved Float32 layouts frame-by-frame
    /// across all channels without allocating. A fast zero-cost bypass returns immediately when the EQ is inactive and
    /// the output gain is unity.
    public func processAudioBufferList(_ bufferList: UnsafeMutablePointer<AudioBufferList>, frameCount: Int,
                                       isNonInterleaved: Bool, channelCount: Int) {
        let needsWet = currentWetMix > 1e-5 || targetWetMix > 1e-5
        let needsGain = abs(currentOutputGain - 1.0) > 1e-6 || abs(targetOutputGain - 1.0) > 1e-6
        guard frameCount > 0, needsWet || needsGain else { return }

        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        let activeChannels: Int
        if isNonInterleaved {
            activeChannels = min(buffers.count, channelCount)
        } else {
            activeChannels = channelCount
        }
        guard activeChannels > 0 else { return }

        for frame in 0..<frameCount {
            advanceOutputGain()
            advanceWetMix()

            // Read every channel into the pre-allocated scratch, applying the EQ cascade on the way.
            if isNonInterleaved {
                for channel in 0..<activeChannels {
                    guard let data = buffers[channel].mData?.assumingMemoryBound(to: Float.self) else { continue }
                    var y = Double(data[frame])
                    if needsWet { y = applyEQ(y, channel: channel) }
                    frameScratch[channel] = y
                }
            } else {
                guard let first = buffers.first, let data = first.mData?.assumingMemoryBound(to: Float.self) else { return }
                for channel in 0..<activeChannels {
                    var y = Double(data[frame * activeChannels + channel])
                    if needsWet { y = applyEQ(y, channel: channel) }
                    frameScratch[channel] = y
                }
            }

            // Stereo-linked limiter rides a single gain over all channels (instant attack, smooth release).
            if needsWet {
                var peak = 0.0
                for channel in 0..<activeChannels {
                    peak = max(peak, abs(frameScratch[channel]))
                }
                let desiredLimiter = peak > Self.limiterCeiling ? Self.limiterCeiling / peak : 1.0
                if desiredLimiter < limiterGain {
                    limiterGain = desiredLimiter
                } else {
                    limiterGain = desiredLimiter + (limiterGain - desiredLimiter) * limiterReleaseCoeff
                }
            }

            // Blend wet/dry, apply the smoothed output gain and write back.
            if isNonInterleaved {
                for channel in 0..<activeChannels {
                    guard let data = buffers[channel].mData?.assumingMemoryBound(to: Float.self) else { continue }
                    let dry = Double(data[frame])
                    let sample: Double
                    if needsWet {
                        let limitedWet = frameScratch[channel] * limiterGain
                        let blended = currentWetMix >= 0.9999
                            ? limitedWet
                            : dry * (1.0 - currentWetMix) + limitedWet * currentWetMix
                        sample = min(max(blended * currentOutputGain, -0.99), 0.99)
                    } else {
                        sample = dry * currentOutputGain
                    }
                    data[frame] = Float(sample)
                }
            } else {
                guard let first = buffers.first, let data = first.mData?.assumingMemoryBound(to: Float.self) else { return }
                for channel in 0..<activeChannels {
                    let dry = Double(data[frame * activeChannels + channel])
                    let sample: Double
                    if needsWet {
                        let limitedWet = frameScratch[channel] * limiterGain
                        let blended = currentWetMix >= 0.9999
                            ? limitedWet
                            : dry * (1.0 - currentWetMix) + limitedWet * currentWetMix
                        sample = min(max(blended * currentOutputGain, -0.99), 0.99)
                    } else {
                        sample = dry * currentOutputGain
                    }
                    data[frame * activeChannels + channel] = Float(sample)
                }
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

/// Builds the `AVAudioMix` that attaches a `MTAudioProcessingTap` to an audio track, running the real-time equalizer
/// plus the per-deck smoothed output gain.
public enum EqualizerAudioTap {
    final class TapContext: @unchecked Sendable {
        let state: EqualizerTapState
        let gainState: DeckGainState
        let dsp = EqualizerDSP()
        var appliedRevision: UInt64 = 0
        var sampleRate: Double = 44_100
        var channelCount = 2
        var isNonInterleaved = true
        var isFloat32 = true

        init(state: EqualizerTapState, gainState: DeckGainState) {
            self.state = state
            self.gainState = gainState
        }
    }

    public static func makeAudioMix(for track: AVAssetTrack, state: EqualizerTapState,
                                    gainState: DeckGainState = DeckGainState()) -> AVAudioMix? {
        let context = TapContext(state: state, gainState: gainState)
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
                    let context = Unmanaged<TapContext>.fromOpaque(storage).takeUnretainedValue()
                    context.gainState.setTapActive(false)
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
                    // The very first rendered sample starts at the deck's exact gain (0 for an incoming crossfade deck,
                    // user volume × ReplayGain for the active deck) so there is never a pop.
                    context.dsp.setOutputGain(context.gainState.targetGain, immediate: true)
                    if let snapshot = context.state.snapshotIfAvailable() {
                        context.dsp.update(settings: snapshot.settings, immediate: true)
                        context.appliedRevision = snapshot.revision
                    }
                    context.gainState.setTapActive(true)
                },
                unprepare: { tap in
                    guard let context = equalizerTapContext(from: tap) else { return }
                    context.dsp.resetState()
                    context.gainState.setTapActive(false)
                },
                process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
                    let status = MTAudioProcessingTapGetSourceAudio(tap, numberFrames, bufferListInOut, flagsOut, nil, numberFramesOut)
                    guard status == noErr, numberFramesOut.pointee > 0 else { return }
                    guard let context = equalizerTapContext(from: tap), context.isFloat32 else { return }
                    if let snapshot = context.state.snapshotIfAvailable(), snapshot.revision != context.appliedRevision {
                        context.dsp.update(settings: snapshot.settings)
                        context.appliedRevision = snapshot.revision
                    }
                    if let gain = context.gainState.targetGainIfAvailable() {
                        context.dsp.setOutputGain(gain)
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
