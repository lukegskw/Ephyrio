#if os(iOS) || os(tvOS)
import AVFoundation
import Foundation
import Testing
@testable import JellyCore

private typealias Controller = AVAudioSessionController

@Suite struct AudioSessionDecisionTests {
    private func interruption(_ type: AVAudioSession.InterruptionType, options: AVAudioSession.InterruptionOptions? = nil) -> [AnyHashable: Any] {
        var info: [AnyHashable: Any] = [AVAudioSessionInterruptionTypeKey: NSNumber(value: type.rawValue)]
        if let options { info[AVAudioSessionInterruptionOptionKey] = NSNumber(value: options.rawValue) }
        return info
    }

    @Test func interruptionBeganIsReported() {
        #expect(Controller.interruptionEvent(from: interruption(.began)) == .interruptionBegan)
    }

    @Test func interruptionEndedCarriesTheShouldResumeHint() {
        #expect(Controller.interruptionEvent(from: interruption(.ended, options: .shouldResume)) == .interruptionEnded(shouldResume: true))
        #expect(Controller.interruptionEvent(from: interruption(.ended, options: [])) == .interruptionEnded(shouldResume: false))
        #expect(Controller.interruptionEvent(from: interruption(.ended)) == .interruptionEnded(shouldResume: false), "no options means no hint")
    }

    @Test func garbageOrMissingInfoIsIgnored() {
        #expect(Controller.interruptionEvent(from: nil) == nil)
        #expect(Controller.interruptionEvent(from: [:]) == nil)
        #expect(Controller.interruptionEvent(from: [AVAudioSessionInterruptionTypeKey: "began"]) == nil)
        #expect(Controller.interruptionEvent(from: [AVAudioSessionInterruptionTypeKey: NSNumber(value: 99)]) == nil)
    }

    @Test(arguments: [
        ([AVAudioSession.Port.headphones], true),
        ([.bluetoothA2DP], true),
        ([.bluetoothLE], true),
        ([.airPlay], true),
        ([.carAudio], true),
        ([.HDMI], true),
        ([.builtInSpeaker], false),
        ([.builtInReceiver], false),
        ([.builtInSpeaker, .headphones], true),
    ])
    func onlyLosingAnExternalOutputPauses(ports: [AVAudioSession.Port], expected: Bool) {
        #expect(Controller.shouldPause(forRouteChange: .oldDeviceUnavailable, previousOutputs: ports) == expected)
    }

    @Test func aRouteChangeWithAnUnknownPreviousRouteIsTreatedAsLosingAnExternalOne() {
        #expect(Controller.shouldPause(forRouteChange: .oldDeviceUnavailable, previousOutputs: nil))
        #expect(Controller.shouldPause(forRouteChange: .oldDeviceUnavailable, previousOutputs: []))
    }

    @Test(arguments: [
        AVAudioSession.RouteChangeReason.newDeviceAvailable, .categoryChange, .override, .wakeFromSleep,
        .noSuitableRouteForCategory, .routeConfigurationChange, .unknown,
    ])
    func otherRouteChangesNeverPause(reason: AVAudioSession.RouteChangeReason) {
        #expect(!Controller.shouldPause(forRouteChange: reason, previousOutputs: [.headphones]))
    }

    @Test func appWasSuspendedInterruptionReasonIsIgnored() {
        var info = interruption(.began)
        info[AVAudioSessionInterruptionReasonKey] = NSNumber(value: UInt(1))
        #expect(Controller.interruptionEvent(from: info) == nil)
    }

    @Test func activationCyclesOnlyWhenSessionIsAlreadyActiveAndNeedsTakeover() {
        #expect(!Controller.shouldCycleActivation(isSessionActive: false, forceReclaim: true, needsReclaim: true, otherAudioPlaying: true))
        #expect(!Controller.shouldCycleActivation(isSessionActive: true, forceReclaim: false, needsReclaim: false, otherAudioPlaying: false))
        #expect(Controller.shouldCycleActivation(isSessionActive: true, forceReclaim: true, needsReclaim: false, otherAudioPlaying: false))
        #expect(Controller.shouldCycleActivation(isSessionActive: true, forceReclaim: false, needsReclaim: true, otherAudioPlaying: false))
        #expect(Controller.shouldCycleActivation(isSessionActive: true, forceReclaim: false, needsReclaim: false, otherAudioPlaying: true))
    }

    @Test func routeChangesThatCanStealHardwareFocusMarkReclaim() {
        let overrideInfo: [AnyHashable: Any] = [AVAudioSessionRouteChangeReasonKey: NSNumber(value: AVAudioSession.RouteChangeReason.override.rawValue)]
        let configInfo: [AnyHashable: Any] = [AVAudioSessionRouteChangeReasonKey: NSNumber(value: AVAudioSession.RouteChangeReason.routeConfigurationChange.rawValue)]
        let wakeInfo: [AnyHashable: Any] = [AVAudioSessionRouteChangeReasonKey: NSNumber(value: AVAudioSession.RouteChangeReason.wakeFromSleep.rawValue)]
        #expect(Controller.shouldMarkReclaim(forRouteChangeInfo: overrideInfo))
        #expect(Controller.shouldMarkReclaim(forRouteChangeInfo: configInfo))
        #expect(!Controller.shouldMarkReclaim(forRouteChangeInfo: wakeInfo))
        #expect(!Controller.shouldMarkReclaim(forRouteChangeInfo: nil))
    }

    @Test func secondaryAudioSilenceHintBeginIsDetected() {
        let begin: [AnyHashable: Any] = [AVAudioSessionSilenceSecondaryAudioHintTypeKey: NSNumber(value: AVAudioSession.SilenceSecondaryAudioHintType.begin.rawValue)]
        let end: [AnyHashable: Any] = [AVAudioSessionSilenceSecondaryAudioHintTypeKey: NSNumber(value: AVAudioSession.SilenceSecondaryAudioHintType.end.rawValue)]
        #expect(Controller.secondaryAudioHintBegan(from: begin))
        #expect(!Controller.secondaryAudioHintBegan(from: end))
        #expect(!Controller.secondaryAudioHintBegan(from: nil))
    }

    @Test func routeChangeEventReadsTheReasonFromTheNotification() {
        let lost: [AnyHashable: Any] = [AVAudioSessionRouteChangeReasonKey: NSNumber(value: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue)]
        let added: [AnyHashable: Any] = [AVAudioSessionRouteChangeReasonKey: NSNumber(value: AVAudioSession.RouteChangeReason.newDeviceAvailable.rawValue)]
        #expect(Controller.routeChangeEvent(from: lost) == .outputDeviceLost)
        #expect(Controller.routeChangeEvent(from: added) == nil)
        #expect(Controller.routeChangeEvent(from: nil) == nil)
    }
}

@MainActor @Suite struct AudioSessionNotificationTests {
    /// Posts on a private center, with the session as sender like the system does, and waits for main-queue delivery.
    private func deliver(_ name: Notification.Name, _ userInfo: [AnyHashable: Any], object: Any? = AVAudioSession.sharedInstance()) async -> [AudioSessionEvent] {
        let center = NotificationCenter()
        let controller = Controller(notificationCenter: center)
        var received: [AudioSessionEvent] = []
        controller.onEvent = { received.append($0) }
        center.post(name: name, object: object, userInfo: userInfo)
        try? await Task.sleep(for: .milliseconds(100))
        withExtendedLifetime(controller) {}
        return received
    }

    @Test func interruptionNotificationsReachTheListener() async {
        let began = await deliver(AVAudioSession.interruptionNotification,
            [AVAudioSessionInterruptionTypeKey: NSNumber(value: AVAudioSession.InterruptionType.began.rawValue)])
        #expect(began == [.interruptionBegan])

        let ended = await deliver(AVAudioSession.interruptionNotification, [
            AVAudioSessionInterruptionTypeKey: NSNumber(value: AVAudioSession.InterruptionType.ended.rawValue),
            AVAudioSessionInterruptionOptionKey: NSNumber(value: AVAudioSession.InterruptionOptions.shouldResume.rawValue),
        ])
        #expect(ended == [.interruptionEnded(shouldResume: true)])
    }

    @Test func aLostOutputDeviceReachesTheListener() async {
        let events = await deliver(AVAudioSession.routeChangeNotification,
            [AVAudioSessionRouteChangeReasonKey: NSNumber(value: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue)])
        #expect(events == [.outputDeviceLost])
    }

    @Test func mediaServicesResetReachesTheListener() async {
        let events = await deliver(AVAudioSession.mediaServicesWereResetNotification, [:])
        #expect(events == [.mediaServicesReset])
    }

    @Test func notificationsFromOtherSendersAreIgnored() async {
        let events = await deliver(AVAudioSession.interruptionNotification,
            [AVAudioSessionInterruptionTypeKey: NSNumber(value: AVAudioSession.InterruptionType.began.rawValue)],
            object: NSObject())
        #expect(events.isEmpty)
    }
}
#endif
