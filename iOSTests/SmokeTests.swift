import Foundation
import Testing

/// Hosted test: runs inside the app, so `Bundle.main` is Ephyrio itself.
@Test func hostAppHasExpectedBundleID() {
    #expect(Bundle.main.bundleIdentifier == "com.gigliodev.ephyrio")
    #expect(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String == "Ephyrio")
    #expect(Bundle.main.object(forInfoDictionaryKey: "EphyrioAppStoreID") as? String == "6835109205")
    #expect(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == "1.0.5")
}
