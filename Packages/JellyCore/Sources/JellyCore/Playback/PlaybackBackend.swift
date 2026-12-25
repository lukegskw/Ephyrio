import Foundation

public enum PlaybackActivity: Sendable, Equatable {
    case paused
    case buffering
    case playing
}

/// What an audio backend reports to the `PlayerEngine`.
public enum PlaybackEvent: Sendable, Equatable {
    /// The preloaded next item started on its own (the current one ended): gapless-style advance.
    case advancedToNext
    /// The last loaded item ended and nothing is left.
    case finishedQueue
    case activityChanged(PlaybackActivity)
    case timeChanged(elapsed: TimeInterval, duration: TimeInterval?)
    /// Live measurements of the playing item (codec, bitrate, sample rate, HLS).
    case streamMetricsChanged(StreamMetrics)
    /// The current item cannot be played (bad URL, network, unsupported format).
    case itemFailed(String)
}

/// The audio layer under `PlayerEngine`. The real one wraps `AVQueuePlayer`; tests use a fake.
/// A backend only knows URLs: queue logic (indexes, shuffle, repeat) lives in the engine.
@MainActor
public protocol PlaybackBackend: AnyObject {
    var onEvent: (@MainActor (PlaybackEvent) -> Void)? { get set }
    /// App-local gain, independent of the device's system volume.
    var volume: Float { get set }
    var normalizationGain: Float { get set }
    /// The normalization gain to apply when the preloaded next track becomes current.
    var nextNormalizationGain: Float { get set }
    /// Seconds of crossfade overlap, `0` for the gapless path.
    var crossfadeDuration: TimeInterval { get set }
    /// The real-time equalizer applied to the audio output.
    var equalizerSettings: EqualizerSettings { get set }
    /// The server-tagged duration of the currently loaded track, when known (0 otherwise). The backend uses it to keep
    /// crossfade and seek timing accurate even when the item's own `duration` estimate is unreliable.
    var currentTrackDuration: TimeInterval { get set }

    /// Replaces everything with `current`, plus an optional preloaded `next`.
    func load(current: URL, next: URL?, autoplay: Bool)
    /// Replaces the preloaded item that follows the current one.
    func setNext(_ url: URL?)
    func play()
    func pause()
    func seek(to seconds: TimeInterval) async
    /// Drops everything and goes silent.
    func stop()
}

public extension PlaybackBackend {
    var normalizationGain: Float {
        get { 1 }
        set {}
    }
    var nextNormalizationGain: Float {
        get { 1 }
        set {}
    }
    var crossfadeDuration: TimeInterval {
        get { 0 }
        set {}
    }
    var equalizerSettings: EqualizerSettings {
        get { EqualizerSettings() }
        set {}
    }
    var currentTrackDuration: TimeInterval {
        get { 0 }
        set {}
    }
}
