import Testing
import JellyCore
import SwiftUI
import AppKit
@testable import JellyBeat

@MainActor @Suite(.serialized) struct MacCommandTests {
    @Test func hostingFocusNegotiationAndWindowReleaseKeepTheExistingPlayerResponsive() async throws {
        let workspace = makeWorkspace()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: MacAppShell(context: workspace.context))
        window.contentView = host
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeKey()
        defer { window.close() }
        #expect(host.window === window)
        _ = host.acceptsFirstResponder // Reproduces the recursive focus negotiation in the previous shell.
        workspace.player.play([Track(id: "a", title: "A", artistName: "Artist")])
        window.close()
        #expect(workspace.player.isPlaying)
        #expect(!MacAppDelegate().applicationShouldTerminateAfterLastWindowClosed(NSApp))
        window.makeKeyAndOrderFront(nil)
        window.makeKey()
        #expect(host.window === window)
        _ = host.acceptsFirstResponder
        workspace.player.togglePlayPause()
        #expect(!workspace.player.isPlaying)
    }

    @Test func windowSpaceEventsToggleOnlyThisPlayerAndLeaveTextEditingAndModifiersAlone() async throws {
        let workspace = makeWorkspace()
        let window = KeyWindowFixture(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let bridge = MacCommandWindowBridge.CommandWindowView(workspace: workspace)
        window.contentView = bridge
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeKey()
        defer { window.close() }
        workspace.player.play([Track(id: "a", title: "A", artistName: "Artist")])
        func space(_ flags: NSEvent.ModifierFlags = [], number: Int? = nil) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: number ?? window.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49))
        }
        #expect(bridge.handleKey(.init(try space())) && !workspace.player.isPlaying)
        #expect(!bridge.handleKey(.init(try space(.command))) && !workspace.player.isPlaying)
        #expect(!bridge.handleKey(.init(try space(number: -1))) && !workspace.player.isPlaying)
        let field = NSTextField(frame: NSRect(x: 10, y: 10, width: 200, height: 30))
        bridge.addSubview(field); window.makeFirstResponder(field)
        #expect(window.firstResponder is NSTextView)
        #expect(!bridge.handleKey(.init(try space())) && !workspace.player.isPlaying)
    }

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

/// The hosted runner cannot activate a key window in this session. Event dispatch is covered by MacShellUITests;
/// this fixture tests window identity, native text editing and modifiers without depending on desktop activation.
@MainActor private final class KeyWindowFixture: NSWindow {
    override var isKeyWindow: Bool { true }
}
