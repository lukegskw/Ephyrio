import Foundation
import Testing
import JellyCore

/// Hosted test: the iOS-only branch of `FilePlaybackStateStore` writes with data protection
/// (`completeFileProtectionUntilFirstUserAuthentication`), which the macOS package tests never exercise.
/// It uses a temporary file, never the app's real saved state.
@MainActor
@Test func theSavedPlaybackStateSurvivesTheFileWithDataProtectionOnIOS() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("jellybeat-hosted-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = FilePlaybackStateStore(fileURL: directory.appendingPathComponent("playback-state.json"))

    let track = try JSONDecoder().decode(Track.self, from: Data("""
    {"id":"t1","title":"Song","artistName":"Artist","artists":[],"duration":200,"genres":[],"isFavorite":false,"playCount":0}
    """.utf8))
    var queue = PlaybackQueue()
    queue.replace(with: [track], startAt: 0)
    let saved = SavedPlayback(userID: "user-1", queue: queue, position: 12.5)

    store.save(saved)

    #expect(store.load() == saved)
    store.clear()
    #expect(store.load() == nil)
}
