#if os(iOS) || os(tvOS)
import AVFoundation
import Foundation

/// `AudioSessionController` on `AVAudioSession`: the `.playback` category (keeps playing with the screen locked
/// and with the silent switch on, together with the `audio` background mode in Info.plist) plus interruption and
/// route-change handling.
@MainActor
public final class AVAudioSessionController: AudioSessionController {
    public var onEvent: (@MainActor (AudioSessionEvent) -> Void)?

    private var observers: [NSObjectProtocol] = []

    public init(notificationCenter: NotificationCenter = .default) {
        let session = AVAudioSession.sharedInstance()
        observers.append(notificationCenter.addObserver(
            forName: AVAudioSession.interruptionNotification, object: session, queue: .main
        ) { @Sendable [weak self] note in
            let event = Self.interruptionEvent(from: note.userInfo)
            MainActor.assumeIsolated { if let event { self?.onEvent?(event) } }
        })
        observers.append(notificationCenter.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: session, queue: .main
        ) { @Sendable [weak self] note in
            let event = Self.routeChangeEvent(from: note.userInfo)
            MainActor.assumeIsolated { if let event { self?.onEvent?(event) } }
        })
    }

    public func activate() {
        let session = AVAudioSession.sharedInstance()
        do {
            // Long-form audio routing is what music apps should use (AirPlay 2 buffering); fall back if refused.
            try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
        } catch {
            try? session.setCategory(.playback, mode: .default)
        }
        try? session.setActive(true)
    }

    public func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: Decisions (pure, so they can be tested without a real interruption)

    nonisolated static func interruptionEvent(from userInfo: [AnyHashable: Any]?) -> AudioSessionEvent? {
        guard let rawType = (userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber)?.uintValue,
              let type = AVAudioSession.InterruptionType(rawValue: rawType)
        else { return nil }
        switch type {
        case .began:
            return .interruptionBegan
        case .ended:
            let rawOptions = (userInfo?[AVAudioSessionInterruptionOptionKey] as? NSNumber)?.uintValue ?? 0
            return .interruptionEnded(shouldResume: AVAudioSession.InterruptionOptions(rawValue: rawOptions).contains(.shouldResume))
        @unknown default:
            return nil
        }
    }

    nonisolated static func routeChangeEvent(from userInfo: [AnyHashable: Any]?) -> AudioSessionEvent? {
        guard let rawReason = (userInfo?[AVAudioSessionRouteChangeReasonKey] as? NSNumber)?.uintValue,
              let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason)
        else { return nil }
        let previous = (userInfo?[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription)?
            .outputs.map(\.portType)
        return shouldPause(forRouteChange: reason, previousOutputs: previous) ? .outputDeviceLost : nil
    }

    /// Pause when the output we were playing through disappears, so the music does not suddenly blast from the
    /// speaker. Losing the built-in speaker or receiver is not a reason. If the previous route is unknown, assume
    /// an external one was lost: a needless pause is better than an embarrassing one.
    nonisolated static func shouldPause(forRouteChange reason: AVAudioSession.RouteChangeReason, previousOutputs: [AVAudioSession.Port]?) -> Bool {
        guard reason == .oldDeviceUnavailable else { return false }
        guard let previousOutputs, !previousOutputs.isEmpty else { return true }
        let builtIn: Set<AVAudioSession.Port> = [.builtInSpeaker, .builtInReceiver]
        return previousOutputs.contains { !builtIn.contains($0) }
    }
}
#endif
