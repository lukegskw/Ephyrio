import Foundation
import Testing

/// Hosted test: runs inside the app, so `Bundle.main` is JellyBeat itself.
@Test func hostAppHasExpectedBundleID() {
    #expect(Bundle.main.bundleIdentifier == "com.gigliodev.jellybeat")
}
