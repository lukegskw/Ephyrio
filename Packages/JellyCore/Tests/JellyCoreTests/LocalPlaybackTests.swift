import Foundation
import Testing
@testable import JellyCore

@MainActor @Suite struct LocalPlaybackTests {
    @Test func localAudioWinsForCurrentAndPreloadedTracksAndMissingFilesFallBack() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = directory.appendingPathComponent("first.mp3"), next = directory.appendingPathComponent("next.mp3")
        try Data([1]).write(to: first); try Data([2]).write(to: next)
        let backend = FakeBackend()
        let player = PlayerEngine(backend: backend, localURL: { $0.id == "first" ? first : next }) {
            URL(string: "https://stream.invalid/\($0.id)")
        }
        let tracks = [Track(id: "first", title: "First", artistName: "Artist"), Track(id: "next", title: "Next", artistName: "Artist")]
        player.play(tracks)
        #expect(backend.loads.last?.current == first && backend.loads.last?.next == next)
        try FileManager.default.removeItem(at: next)
        player.next()
        #expect(backend.loads.last?.current == URL(string: "https://stream.invalid/next"))
        let offline = FakeBackend()
        let offlinePlayer = PlayerEngine(backend: offline, localURL: { _ in first }) { _ in nil }
        offlinePlayer.play(tracks)
        #expect(offlinePlayer.isPlaying && offline.loads.last?.current.isFileURL == true)
    }
    @Test func aRemoteOrEmptyLocalCandidateNeverSuppressesTheStream() throws {
        let backend = FakeBackend()
        let player = PlayerEngine(backend: backend, localURL: { _ in URL(string: "https://untrusted.invalid") }) { _ in URL(string: "https://stream.invalid") }
        player.play([Track(id: "a", title: "Song", artistName: "Artist")])
        #expect(backend.loads.last?.current == URL(string: "https://stream.invalid"))
    }
}
