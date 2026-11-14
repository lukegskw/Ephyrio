import Foundation
import Testing
@testable import JellyCore

@Suite @MainActor struct PlayerVolumeTests {
    @Test func gainIsClampedAndSentToTheBackendWhileInvalidValuesAreIgnored() {
        let backend = FakeBackend()
        backend.volume = 0.6
        let player = PlayerEngine(backend: backend) { _ in URL(string: "https://audio.invalid/song") }
        #expect(abs(player.volume - 0.6) < 0.001)
        for (input, expected) in [(0.25, 0.25), (-2, 0), (4, 1), (0.4, 0.4), (.nan, 0.4), (.infinity, 0.4)] {
            player.setVolume(input)
            #expect(abs(player.volume - expected) < 0.001)
            #expect(abs(Double(backend.volume) - expected) < 0.001)
        }
    }

    @Test func gainSurvivesQueueReplacementNextAndStop() {
        let backend = FakeBackend()
        let player = PlayerEngine(backend: backend) { _ in URL(string: "https://audio.invalid/song") }
        player.setVolume(0.3)
        let tracks = [Track(id: "a", title: "First", artistName: "Fixture"),
                      Track(id: "b", title: "Second", artistName: "Fixture")]
        player.play(tracks)
        player.next()
        player.stop()
        player.play(tracks)
        #expect(abs(player.volume - 0.3) < 0.001)
        #expect(abs(backend.volume - 0.3) < 0.001)
    }

    @Test func realAVPlayerBackendReceivesTheEnginesGain() {
        let backend = AVQueuePlayerBackend()
        let player = PlayerEngine(backend: backend) { _ in nil }
        player.setVolume(0.15)
        #expect(abs(backend.volume - 0.15) < 0.001)
        player.setVolume(0)
        #expect(backend.volume == 0)
    }
}
