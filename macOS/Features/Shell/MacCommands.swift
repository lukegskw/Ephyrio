import SwiftUI
import AppKit
import JellyCore

enum MacPlaybackAction: CaseIterable {
    case playPause, previous, next, shuffle, repeatMode, quieter, louder

    @MainActor func perform(on player: PlayerEngine) {
        switch self {
        case .playPause: player.togglePlayPause()
        case .previous: player.previous()
        case .next: player.next()
        case .shuffle: player.setShuffle(!player.isShuffled)
        case .repeatMode: player.setRepeat(player.repeatMode.cycled)
        case .quieter: player.setVolume(player.volume - 0.1)
        case .louder: player.setVolume(player.volume + 0.1)
        }
    }
}

/// Keep a reference to the existing engine when the last window closes, never create a menu-only engine.
@MainActor @Observable
final class MacCommandState {
    static let shared = MacCommandState()
    private(set) var player: PlayerEngine?
    var pendingSearch = false
    @ObservationIgnored private(set) weak var workspace: MacWorkspace?

    func activate(_ workspace: MacWorkspace) {
        self.workspace = workspace
        player = workspace.player
        if pendingSearch { pendingSearch = false; workspace.focusSearch() }
    }
    func release(_ workspace: MacWorkspace) {
        if self.workspace === workspace { self.workspace = nil }
    }
    func perform(_ action: MacPlaybackAction) { if let player { action.perform(on: player) } }
}

private struct MacWorkspaceFocusKey: FocusedValueKey { typealias Value = MacWorkspace }
extension FocusedValues {
    var macWorkspace: MacWorkspace? {
        get { self[MacWorkspaceFocusKey.self] }
        set { self[MacWorkspaceFocusKey.self] = newValue }
    }
}

struct MacMusicCommands: Commands {
    @FocusedValue(\.macWorkspace) private var focusedWorkspace
    @Environment(\.openWindow) private var openWindow
    private let state = MacCommandState.shared
    private var workspace: MacWorkspace? { focusedWorkspace ?? state.workspace }
    private var player: PlayerEngine? { workspace?.player ?? state.player }

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Button("Search", systemImage: "magnifyingglass") {
                if let workspace { workspace.bringWindowToFront(); workspace.focusSearch() }
                else { state.pendingSearch = true; openWindow(id: "main") }
            }.keyboardShortcut("f", modifiers: .command)
            Button(workspace?.showsQueue == true ? "Hide Queue" : "Show Queue", systemImage: "list.bullet") {
                workspace?.showsQueue.toggle(); workspace?.bringWindowToFront()
            }.keyboardShortcut("q", modifiers: [.command, .option]).disabled(workspace == nil)
            Button("Now Playing", systemImage: "play.square") {
                workspace?.showsExpanded = true; workspace?.bringWindowToFront()
            }.keyboardShortcut("p", modifiers: [.command, .option]).disabled(workspace == nil)
        }
        CommandMenu("Music") {
            if let workspace, let item = workspace.selectedItem {
                MacMusicMenu(item: item, workspace: workspace, selection: workspace.selectedMusic)
            } else { Text("Select music to see actions") }
        }
        CommandMenu("Queue") {
            Button("Move Selected Up") {
                if let workspace, let id = workspace.selectedQueueID { MacQueueEditor(player: workspace.player).move(id, by: -1) }
            }.keyboardShortcut(.upArrow, modifiers: [.command, .option]).disabled(workspace?.selectedQueueID == nil || workspace?.isEditingText == true)
            Button("Move Selected Down") {
                if let workspace, let id = workspace.selectedQueueID { MacQueueEditor(player: workspace.player).move(id, by: 1) }
            }.keyboardShortcut(.downArrow, modifiers: [.command, .option]).disabled(workspace?.selectedQueueID == nil || workspace?.isEditingText == true)
            Button("Remove Selected from Queue") {
                if let workspace, let id = workspace.selectedQueueID { MacQueueEditor(player: workspace.player).remove(id) }
            }.disabled(workspace?.selectedQueueID == nil || workspace?.isEditingText == true)
        }
        CommandMenu("Playback") {
            Button(player?.isPlaying == true ? "Pause" : "Play", systemImage: player?.isPlaying == true ? "pause.fill" : "play.fill") {
                perform(.playPause)
            }.disabled(player?.currentTrack == nil).help("Space")
            Button("Previous", systemImage: "backward.end.fill") { perform(.previous) }
                .keyboardShortcut(.leftArrow, modifiers: .command)
                .disabled(player?.currentTrack == nil || workspace?.isEditingText == true)
            Button("Next", systemImage: "forward.end.fill") { perform(.next) }
                .keyboardShortcut(.rightArrow, modifiers: .command)
                .disabled(player?.queueState.indexAfterCurrent(automatic: false) == nil || workspace?.isEditingText == true)
            Divider()
            Button(player?.isShuffled == true ? "Turn Shuffle Off" : "Turn Shuffle On", systemImage: "shuffle") { perform(.shuffle) }
                .disabled(player?.currentTrack == nil)
            Button("Repeat: \(player?.repeatMode.rawValue.capitalized ?? "Off")", systemImage: "repeat") { perform(.repeatMode) }
                .disabled(player?.currentTrack == nil)
            Divider()
            Button("Volume Up", systemImage: "speaker.plus") { perform(.louder) }.disabled(player == nil)
            Button("Volume Down", systemImage: "speaker.minus") { perform(.quieter) }.disabled(player == nil)
        }
    }
    private func perform(_ action: MacPlaybackAction) {
        if let player { action.perform(on: player) }
    }
}

/// The window reference is weak; a menu can bring its own library window forward without retaining closed windows.
struct MacCommandWindowBridge: NSViewRepresentable {
    let workspace: MacWorkspace
    func makeNSView(context: Context) -> CommandWindowView { CommandWindowView(workspace: workspace) }
    func updateNSView(_ view: CommandWindowView, context: Context) { view.workspace = workspace }

    final class CommandWindowView: NSView {
        weak var workspace: MacWorkspace?
        struct Key: Sendable {
            let windowNumber: Int
            let code: UInt16
            let modifiers: UInt
            init(_ event: NSEvent) {
                windowNumber = event.windowNumber; code = event.keyCode; modifiers = event.modifierFlags.rawValue
            }
        }
        private struct MonitorToken: @unchecked Sendable { let value: Any }
        private var monitor: MonitorToken?
        init(workspace: MacWorkspace) { self.workspace = workspace; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }
        deinit {
            if let monitor { Task { @MainActor in NSEvent.removeMonitor(monitor.value) } }
        }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor.value); self.monitor = nil }
            guard let window else { return }
            workspace?.bringWindowToFront = { [weak window] in window?.makeKeyAndOrderFront(nil) }
            if let token = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { @Sendable [weak self] event in
                let key = Key(event)
                let handled = MainActor.assumeIsolated { self?.handleKey(key) ?? false }
                return handled ? nil : event
            }) { monitor = MonitorToken(value: token) }
        }
        /// A window-scoped event avoids making the entire split view a focus target, which recurses in SwiftUI.
        func handleKey(_ key: Key) -> Bool {
            guard let window, key.windowNumber == window.windowNumber, window.isKeyWindow, key.code == 49,
                  NSEvent.ModifierFlags(rawValue: key.modifiers).intersection([.command, .control, .option, .shift]).isEmpty,
                  !(window.firstResponder is NSTextView), !(window.firstResponder is NSTextField),
                  workspace?.handleSpace(modifiers: []) == true else { return false }
            return true
        }
    }
}
