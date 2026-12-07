#if os(iOS) || os(tvOS)
import AVFoundation
import Foundation
import os

/// `AudioSessionController` on `AVAudioSession`: the `.playback` category (keeps playing with the screen locked
/// and with the silent switch on, together with the `audio` background mode in Info.plist) plus interruption,
/// route-change and media-services-reset handling.
@MainActor
public final class AVAudioSessionController: AudioSessionController {
    private static let logger = Logger(subsystem: "com.gigliodev.ephyrio", category: "AudioSession")

    public var onEvent: (@MainActor (AudioSessionEvent) -> Void)?

    private var observers: [NSObjectProtocol] = []
    /// Tracks whether our own session is currently active in CoreAudio, so resuming after a pause or external
    /// CarPlay tuner takeover can force a genuine inactive -> active transition instead of a no-op `setActive(true)`.
    private var isSessionActive = false
    /// Set when an interruption, route/override change, secondary-audio hint or media-services reset suggests
    /// another audio source (such as a car's native FM/DAB radio) may have taken hardware focus.
    private var needsReclaim = false

    public init(notificationCenter: NotificationCenter = .default) {
        let session = AVAudioSession.sharedInstance()
        observers.append(notificationCenter.addObserver(
            forName: AVAudioSession.interruptionNotification, object: session, queue: .main
        ) { @Sendable [weak self] note in
            let event = Self.interruptionEvent(from: note.userInfo)
            MainActor.assumeIsolated {
                guard let self, let event else { return }
                if case .interruptionBegan = event {
                    self.isSessionActive = false
                    self.needsReclaim = true
                }
                self.onEvent?(event)
            }
        })
        observers.append(notificationCenter.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: session, queue: .main
        ) { @Sendable [weak self] note in
            let event = Self.routeChangeEvent(from: note.userInfo)
            let reclaim = Self.shouldMarkReclaim(forRouteChangeInfo: note.userInfo)
            MainActor.assumeIsolated {
                guard let self else { return }
                if reclaim { self.needsReclaim = true }
                if let event { self.onEvent?(event) }
            }
        })
        observers.append(notificationCenter.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: session, queue: .main
        ) { @Sendable [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isSessionActive = false
                self.needsReclaim = true
                self.configureCategory(on: AVAudioSession.sharedInstance())
                self.onEvent?(.mediaServicesReset)
            }
        })
        observers.append(notificationCenter.addObserver(
            forName: AVAudioSession.silenceSecondaryAudioHintNotification, object: session, queue: .main
        ) { @Sendable [weak self] note in
            let began = Self.secondaryAudioHintBegan(from: note.userInfo)
            MainActor.assumeIsolated {
                if began { self?.needsReclaim = true }
            }
        })
    }

    public func activate() {
        activate(forceReclaim: false)
    }

    public func activate(forceReclaim: Bool) {
        let session = AVAudioSession.sharedInstance()
        if Self.shouldCycleActivation(
            isSessionActive: isSessionActive,
            forceReclaim: forceReclaim,
            needsReclaim: needsReclaim,
            otherAudioPlaying: session.isOtherAudioPlaying
        ) {
            // Bounce inactive -> active without `.notifyOthersOnDeactivation` so iOS/CarPlay issues a fresh
            // MainAudio takeover to the car head unit (interrupting native FM/DAB radio) without auto-resuming
            // other paused apps on the phone.
            do {
                try session.setActive(false, options: [])
            } catch {
                Self.logger.info("Audio session pre-reclaim deactivation failed: \(error.localizedDescription, privacy: .public)")
            }
            isSessionActive = false
        }

        configureCategory(on: session)
        if activateSession(on: session) {
            isSessionActive = true
            needsReclaim = false
        } else {
            isSessionActive = false
            needsReclaim = true
        }
    }

    public func deactivate() {
        isSessionActive = false
        needsReclaim = false
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            Self.logger.info("Audio session deactivation failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Session configuration

    private func configureCategory(on session: AVAudioSession) {
        do {
            // Long-form audio routing is what music apps should use (AirPlay 2 buffering, CarPlay routing);
            // explicit empty options ensure `.mixWithOthers` is never left enabled.
            try session.setCategory(.playback, mode: .default, policy: .longFormAudio, options: [])
        } catch {
            Self.logger.info("Long-form audio category failed, falling back to default policy: \(error.localizedDescription, privacy: .public)")
            do {
                try session.setCategory(.playback, mode: .default, options: [])
            } catch {
                Self.logger.error("Fallback playback category failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func activateSession(on session: AVAudioSession) -> Bool {
        do {
            try session.setActive(true, options: [])
            return true
        } catch {
            Self.logger.info("Primary audio session activation failed, retrying with default policy: \(error.localizedDescription, privacy: .public)")
            // Some CarPlay/accessory handovers reject `.longFormAudio` transiently; fall back to `.default` policy and retry.
            try? session.setCategory(.playback, mode: .default, options: [])
            do {
                try session.setActive(true, options: [])
                return true
            } catch {
                Self.logger.error("Fallback audio session activation failed: \(error.localizedDescription, privacy: .public)")
                return false
            }
        }
    }

    // MARK: Decisions (pure, so they can be tested without a real interruption)

    /// Calling `setActive(true)` on an already-active `AVAudioSession` is a no-op in CoreAudio and does not ask
    /// a CarPlay head unit to switch audio focus away from native FM/DAB radio. Cycling inactive -> active when
    /// starting/resuming playback (or after a route/audio-focus change) forces a real focus takeover while
    /// avoiding audible glitches on ordinary next/previous skips while already playing.
    nonisolated static func shouldCycleActivation(
        isSessionActive: Bool,
        forceReclaim: Bool,
        needsReclaim: Bool,
        otherAudioPlaying: Bool
    ) -> Bool {
        isSessionActive && (forceReclaim || needsReclaim || otherAudioPlaying)
    }

    nonisolated static func interruptionEvent(from userInfo: [AnyHashable: Any]?) -> AudioSessionEvent? {
        guard let rawType = (userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber)?.uintValue,
              let type = AVAudioSession.InterruptionType(rawValue: rawType)
        else { return nil }
        switch type {
        case .began:
            if let rawReason = (userInfo?[AVAudioSessionInterruptionReasonKey] as? NSNumber)?.uintValue,
               rawReason == 1 {
                // Raw value 1 is legacy `AVAudioSession.InterruptionReason.appWasSuspended` (deprecated in iOS/tvOS 16):
                // app suspension is not an active audio interruption.
                return nil
            }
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

    /// Route changes on CarPlay or external outputs can indicate the head unit changed active audio routing
    /// without sending a formal interruption; mark the session so the next playback start forces a fresh claim.
    nonisolated static func shouldMarkReclaim(forRouteChangeInfo userInfo: [AnyHashable: Any]?) -> Bool {
        guard let rawReason = (userInfo?[AVAudioSessionRouteChangeReasonKey] as? NSNumber)?.uintValue,
              let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason)
        else { return false }
        switch reason {
        case .newDeviceAvailable, .oldDeviceUnavailable, .categoryChange, .override, .routeConfigurationChange:
            return true
        default:
            return false
        }
    }

    nonisolated static func secondaryAudioHintBegan(from userInfo: [AnyHashable: Any]?) -> Bool {
        guard let rawType = (userInfo?[AVAudioSessionSilenceSecondaryAudioHintTypeKey] as? NSNumber)?.uintValue,
              let type = AVAudioSession.SilenceSecondaryAudioHintType(rawValue: rawType)
        else { return false }
        return type == .begin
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
