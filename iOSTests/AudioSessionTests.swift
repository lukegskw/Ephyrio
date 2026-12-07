import AVFoundation
import Foundation
import Testing
import JellyCore
@testable import Ephyrio

/// Hosted tests: they run inside the app, so the real `AVAudioSession` and the app's own Info.plist are in play.
@MainActor
@Test func activatingTheControllerSelectsThePlaybackCategory() {
    let controller = AVAudioSessionController()
    controller.activate()
    defer { controller.deactivate() }

    let session = AVAudioSession.sharedInstance()
    #expect(session.category == .playback, "music must use .playback to survive the lock screen and the silent switch")
    #expect(session.mode == .default)
}

@Test func theAppDeclaresTheAudioBackgroundMode() {
    let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]
    #expect(modes?.contains("audio") == true, "without this the music stops when the screen locks")
}

@Test func theAppDeclaresLongFormAudioRouteSharingPolicy() {
    let policy = Bundle.main.object(forInfoDictionaryKey: "AVInitialRouteSharingPolicy") as? String
    #expect(policy == "LongFormAudio", "cold CarPlay/Siri launches should start with long-form audio routing")
}

@Test func writeReviewURLTargetsTheConfiguredAppStoreID() {
    #expect(AppStoreReview.writeReviewURL.absoluteString == "https://apps.apple.com/app/id6835109205?action=write-review")
}
