import Foundation
import Testing
import JellyCore

/// Hosted test: runs inside the app, so the Keychain is available. Covers the iOS-specific attributes
/// (`AfterFirstUnlockThisDeviceOnly`) that the macOS package test does not exercise.
@Test func keychainRoundTripOnIOS() throws {
    let store = KeychainSecretStore(service: "com.gigliodev.jellybeat.tests.\(UUID().uuidString)")
    defer { try? store.remove("k") }

    #expect(try store.data(for: "k") == nil)
    try store.set(Data("one".utf8), for: "k")
    #expect(try store.data(for: "k") == Data("one".utf8))
    try store.set(Data("two".utf8), for: "k")
    #expect(try store.data(for: "k") == Data("two".utf8))
    try store.remove("k")
    #expect(try store.data(for: "k") == nil)
}
