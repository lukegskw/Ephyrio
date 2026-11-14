import Testing
import JellyCore
@testable import JellyBeat

@MainActor @Suite struct MacCommandTests {
    @Test func spaceDoesNotStealTextInputOrModifiedKeys() {
        let workspace = makeWorkspace()
        #expect(!workspace.handleSpace(modifiers: []))
        workspace.player.play([Track(id: "a", title: "A", artistName: "Artist")])
        workspace.player.pause()
        workspace.isEditingText = true
        #expect(!workspace.handleSpace(modifiers: []) && !workspace.player.isPlaying)
        workspace.isEditingText = false
        #expect(!workspace.handleSpace(modifiers: .command) && !workspace.player.isPlaying)
        #expect(workspace.handleSpace(modifiers: []) && workspace.player.isPlaying)
        #expect(workspace.handleSpace(modifiers: []) && !workspace.player.isPlaying)
    }

    @Test func menuActionsAndWindowReleaseKeepTheSameEngine() {
        let workspace = makeWorkspace()
        let player = workspace.player
        player.play([Track(id: "a", title: "A", artistName: "Artist"), Track(id: "b", title: "B", artistName: "Artist")])
        let commands = MacCommandState()
        commands.activate(workspace)
        commands.perform(.playPause)
        #expect(!player.isPlaying)
        commands.release(workspace)
        #expect(commands.workspace == nil && commands.player === player)
        commands.perform(.next)
        #expect(player.currentTrack?.id == "b")
        commands.perform(.previous)
        #expect(player.currentTrack?.id == "a")
        commands.perform(.shuffle)
        commands.perform(.repeatMode)
        commands.perform(.quieter)
        #expect(player.isShuffled && player.repeatMode == .all)
        #expect(abs(player.volume - 0.9) < 0.001)
        commands.perform(.louder)
        #expect(player.volume == 1)
    }
    @Test func searchCommandReturnsToTheSearchRootAndRequestsFocusAgain() {
        let workspace = makeWorkspace()
        workspace.path = [.item(.album(Album(id: "a", title: "Album", artistName: "Artist")))]
        workspace.focusSearch()
        let first = workspace.searchFocusRequest
        #expect(workspace.selection == .search && workspace.path.isEmpty)
        workspace.focusSearch()
        #expect(workspace.searchFocusRequest != first)
        let commands = MacCommandState()
        commands.pendingSearch = true
        commands.activate(workspace)
        #expect(!commands.pendingSearch && workspace.selection == .search)
    }
}
