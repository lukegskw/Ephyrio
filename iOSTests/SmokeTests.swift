import Foundation
import Testing

/// Hosted test: runs inside the app, so `Bundle.main` is Biolume itself.
@Test func hostAppHasExpectedBundleID() {
    #expect(Bundle.main.bundleIdentifier == "com.gigliodev.biolume")
}
