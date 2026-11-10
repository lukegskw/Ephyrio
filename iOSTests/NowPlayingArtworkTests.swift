import CoreGraphics
import Foundation
import MediaPlayer
import Testing
@testable import JellyBeat

/// A 1x1 PNG.
private let tinyPNG = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==")!

/// The system asks for the cover from its own background queue (to draw the lock screen). A closure that is bound to
/// the main actor makes the Swift 6 runtime stop the whole app there (`_dispatch_assert_queue_fail`), which is the
/// crash the owner saw when playing. Hosted test: it runs the real app code.
@MainActor
@Test func theCoverCanBeRequestedFromABackgroundThread() async throws {
    let artwork = try #require(NowPlayingArtwork.make(from: tinyPNG))
    nonisolated(unsafe) let handedOver = artwork

    let image = await Task.detached { handedOver.image(at: CGSize(width: 20, height: 20)) }.value

    #expect(image != nil, "the system must be able to fetch the cover off the main thread")
}

@MainActor
@Test func unreadableCoverDataGivesNoArtwork() {
    #expect(NowPlayingArtwork.make(from: Data([1, 2, 3])) == nil)
}
