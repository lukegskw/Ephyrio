import Testing
import Foundation
import JellyCore
@testable import JellyBeat

@MainActor @Suite struct MacQueueEditorTests {
    private func fixture() -> (PlayerEngine, MacQueueEditor) {
        let player = makeWorkspace().player
        let duplicate = Track(id: "same", title: "Repeated song", artistName: "Artist")
        player.play([duplicate, Track(id: "other", title: "Other", artistName: "Artist"), duplicate])
        return (player, MacQueueEditor(player: player))
    }
    @Test func dragTargetsAnOccurrenceAndPreservesThePlayingOne() {
        let (player, editor) = fixture()
        let ids = player.queueItems.map(\.id)
        let session = player.playSessionID
        #expect(editor.drop([MacQueueEditor.dragPrefix + ids[2].uuidString], before: ids[0]))
        #expect(player.queueItems.map(\.id) == [ids[2], ids[0], ids[1]])
        #expect(player.currentIndex == 1 && player.playSessionID == session)
        #expect(editor.drop([MacQueueEditor.dragPrefix + ids[2].uuidString], before: nil))
        #expect(player.queueItems.map(\.id) == [ids[0], ids[1], ids[2]])
    }
    @Test func staleRemovalAndKeyboardMovesResolveIDsAfterOtherEdits() {
        let (player, editor) = fixture()
        let ids = player.queueItems.map(\.id)
        editor.remove(ids[1])
        editor.move(ids[2], by: -1)
        #expect(player.queueItems.map(\.id) == [ids[2], ids[0]])
        editor.jump(ids[2])
        #expect(player.currentIndex == 0 && player.currentTrack?.id == "same")
        editor.remove(ids[0])
        editor.remove(ids[0])
        #expect(player.queueItems.map(\.id) == [ids[2]])
    }
    @Test func invalidForeignAndNoOpDropsDoNotEditTheQueue() {
        let (player, editor) = fixture()
        let ids = player.queueItems.map(\.id)
        #expect(!editor.drop(["external text"], before: nil))
        #expect(!editor.drop([MacQueueEditor.dragPrefix + UUID().uuidString], before: ids[0]))
        #expect(!editor.drop([MacQueueEditor.dragPrefix + ids[0].uuidString], before: UUID()))
        #expect(!editor.drop([MacQueueEditor.dragPrefix + ids[0].uuidString], before: ids[0]))
        #expect(!editor.drop(ids.map { MacQueueEditor.dragPrefix + $0.uuidString }, before: nil))
        #expect(player.queueItems.map(\.id) == ids)
    }
}
