import AVFoundation
import Foundation
import Testing
import JellyCore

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
