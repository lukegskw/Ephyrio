import Foundation

/// What the system audio session tells the player.
public enum AudioSessionEvent: Sendable, Equatable {
    /// A phone call, alarm, Siri or another app took over the audio.
    case interruptionBegan
    /// The interruption is over. `shouldResume` is the system's hint that resuming is appropriate.
    case interruptionEnded(shouldResume: Bool)
    /// The output we were using went away (headphones unplugged, Bluetooth or CarPlay disconnected).
    case outputDeviceLost
    /// The system audio daemon restarted; categories and player render pipelines must be rebuilt.
    case mediaServicesReset
}

/// The platform audio session under `PlayerEngine`, so audio policy is separate from playback logic and testable.
/// iOS and tvOS use `AVAudioSessionController`; macOS has no audio session and passes none.
@MainActor
public protocol AudioSessionController: AnyObject {
    var onEvent: (@MainActor (AudioSessionEvent) -> Void)? { get set }
    /// Claims the audio session for music playback. Call before playing; safe to call repeatedly.
    func activate()
    /// Claims the audio session, optionally forcing an inactive-to-active transition when starting or resuming
    /// playback so CarPlay head units reliably switch away from native FM/DAB radio.
    func activate(forceReclaim: Bool)
    /// Gives the audio back to other apps (so a paused podcast can resume). Call when playback ends.
    func deactivate()
}

public extension AudioSessionController {
    func activate(forceReclaim: Bool) { activate() }
}
