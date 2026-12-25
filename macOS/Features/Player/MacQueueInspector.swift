import SwiftUI
import JellyCore

/// Look up each occurrence at action time; duplicates and intervening edits must not change the target.
@MainActor
struct MacQueueEditor {
    static let dragPrefix = "ephyrio-queue:"
    let player: PlayerEngine

    func index(_ id: UUID) -> Int? { player.queueItems.firstIndex { $0.id == id } }
    func jump(_ id: UUID) { if let index = index(id) { player.jump(to: index) } }
    func remove(_ id: UUID) { if let index = index(id) { player.removeFromQueue(at: index) } }
    func move(_ id: UUID, by delta: Int) {
        guard let from = index(id), player.queueItems.indices.contains(from + delta) else { return }
        player.moveInQueue(from: from, to: from + delta)
    }
    /// Drops insert before the target; the trailing target appends. Only current queue IDs are accepted.
    @discardableResult func drop(_ values: [String], before target: UUID?) -> Bool {
        guard values.count == 1, let value = values.first, value.hasPrefix(Self.dragPrefix),
              let id = UUID(uuidString: String(value.dropFirst(Self.dragPrefix.count))),
              let from = index(id), id != target else { return false }
        let destination: Int
        if let target {
            guard let to = index(target) else { return false }
            destination = to > from ? to - 1 : to
        } else { destination = player.queueItems.count - 1 }
        guard from != destination else { return false }
        player.moveInQueue(from: from, to: destination)
        return true
    }
}

struct MacQueueInspector: View {
    let workspace: MacWorkspace
    private var player: PlayerEngine { workspace.player }
    @FocusState private var focused: UUID?
    let close: () -> Void
    private var editor: MacQueueEditor { MacQueueEditor(player: player) }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L10n.text("Queue (\(player.queueItems.count))")).font(.headline).accessibilityIdentifier("mac.queue.title")
                Spacer()
                Button(L10n.text("Close queue"), systemImage: "xmark", action: close).labelStyle(.iconOnly).buttonStyle(.borderless)
            }.padding(16)
            Divider()
            if player.queueItems.isEmpty {
                ContentUnavailableView(L10n.text("The queue is empty."), systemImage: "music.note.list")
                    .dropDestination(for: MacMusicTransfer.self) { values, _ in workspace.dropIntoQueue(values, before: nil) }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(player.queueItems) { entry in
                            row(entry)
                                .draggable(MacMusicTransfer.queue(entry.id))
                                .dropDestination(for: MacMusicTransfer.self) { values, _ in workspace.dropIntoQueue(values, before: entry.id) }
                        }
                        Text(L10n.text("End of queue")).font(.caption).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                            .dropDestination(for: MacMusicTransfer.self) { values, _ in workspace.dropIntoQueue(values, before: nil) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.ink2)
        .accessibilityIdentifier("mac.queue.inspector")
        .onChange(of: focused) { _, id in
            workspace.selectedQueueID = id
            if let entry = player.queueItems.first(where: { $0.id == id }) { workspace.select(.tracks([entry.track]), item: .track(entry.track)) }
        }
        .onDisappear { workspace.selectedQueueID = nil }
        .onKeyPress(keys: [.upArrow, .downArrow], phases: .down) { press in
            guard press.modifiers.isEmpty, let id = focused, let index = editor.index(id) else { return .ignored }
            let next = index + (press.key == .upArrow ? -1 : 1)
            guard player.queueItems.indices.contains(next) else { return .handled }
            focused = player.queueItems[next].id
            return .handled
        }
    }
    private func row(_ entry: QueueItem) -> some View {
        let isCurrent = player.currentIndex.flatMap { player.queueItems.indices.contains($0) ? player.queueItems[$0].id : nil } == entry.id
        return HStack(spacing: 8) {
            Button { editor.jump(entry.id) } label: {
                HStack(spacing: 10) {
                    ArtworkView(image: entry.track.image, pixelWidth: 120).frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.track.title).lineLimit(1)
                        Text(entry.track.artistName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if isCurrent { Image(systemName: "speaker.wave.2.fill").foregroundStyle(Theme.accent) }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(L10n.text("Play \(entry.track.title)"))
            Button(L10n.text("Remove \(entry.track.title)"), systemImage: "xmark") { editor.remove(entry.id) }
                .labelStyle(.iconOnly).buttonStyle(.borderless)
        }
        .padding(12)
        .background(isCurrent ? Theme.accent.opacity(0.1) : .clear)
        .contextMenu {
            Button(L10n.text("Play")) { editor.jump(entry.id) }
            Button(L10n.text("Move Up")) { editor.move(entry.id, by: -1) }.disabled(editor.index(entry.id) == 0)
            Button(L10n.text("Move Down")) { editor.move(entry.id, by: 1) }.disabled(editor.index(entry.id) == player.queueItems.count - 1)
            Divider()
            Button(L10n.text("Remove from Queue"), role: .destructive) { editor.remove(entry.id) }
        }
        .focusable(interactions: .activate).focused($focused, equals: entry.id)
        .onKeyPress(.return, phases: .down) { _ in editor.jump(entry.id); return .handled }
        .onKeyPress(.space, phases: .down) { press in
            guard press.modifiers.isEmpty else { return .ignored }
            workspace.handleSpace(modifiers: press.modifiers); return .handled
        }
        .onKeyPress(.delete, phases: .down) { _ in editor.remove(entry.id); return .handled }
        .accessibilityAction(named: L10n.text("Move Up")) { editor.move(entry.id, by: -1) }
        .accessibilityAction(named: L10n.text("Move Down")) { editor.move(entry.id, by: 1) }
        .accessibilityAction(named: L10n.text("Remove from Queue")) { editor.remove(entry.id) }
        .accessibilityIdentifier("mac.queue.\(entry.id)")
    }
}

struct MacExpandedNowPlaying: View {
    let workspace: MacWorkspace
    let showQueue: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showsLyrics = false
    @State private var showsEqualizer = false
    private var player: PlayerEngine { workspace.player }
    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Text(L10n.text("Now Playing")).font(.title2.bold())
                Spacer()
                MacSleepTimerMenu(sleepTimer: workspace.context.sleepTimer, identifier: "mac.nowPlaying.sleepTimer")
                if let streaming = workspace.context.streaming {
                    Button { showsEqualizer.toggle() } label: {
                        Image(systemName: "slider.vertical.3")
                            .foregroundStyle(streaming.equalizer.isEnabled ? Theme.accent : Theme.text)
                    }
                    .buttonStyle(.borderless)
                    .help(L10n.text("Equalizer"))
                    .accessibilityLabel(L10n.text("Equalizer"))
                    .accessibilityValue(EqualizerCopy.summary(for: streaming.equalizer))
                    .accessibilityIdentifier("mac.nowPlaying.equalizer")
                    .popover(isPresented: $showsEqualizer) { MacEqualizerView(streaming: streaming) }
                }
                Button {
                    showsLyrics.toggle()
                } label: {
                    Image(systemName: showsLyrics ? "quote.bubble.fill" : "quote.bubble")
                        .foregroundStyle(showsLyrics ? Theme.accent : Theme.text)
                }
                .buttonStyle(.borderless)
                .help(L10n.text("Lyrics"))
                .accessibilityLabel(L10n.text("Lyrics"))
                .accessibilityValue(showsLyrics ? L10n.text("Shown") : L10n.text("Hidden"))
                .accessibilityIdentifier("mac.nowPlaying.lyrics")
                Button(L10n.text("Done")) { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 24).padding(.top, 20)
            Spacer(minLength: 0)
            if showsLyrics {
                HStack(alignment: .center, spacing: 32) {
                    artworkColumn
                        .frame(width: 300)
                    MacLyricsView(workspace: workspace, compact: false)
                        .frame(maxWidth: .infinity, maxHeight: 380)
                }
                .padding(.horizontal, 24)
            } else {
                artworkColumn
            }
            Spacer(minLength: 0)
            MacPlayerBar(player: player, showsQueue: Binding(get: { false }, set: { _ in dismiss(); showQueue() }), showsLyrics: $showsLyrics, workspace: workspace, expand: nil)
        }
        .frame(minWidth: 860, idealWidth: 900, minHeight: 650)
        .background(Theme.ink)
        .accessibilityIdentifier("mac.nowPlaying.expanded")
        .modifier(MacPlaylistPresentation(workspace: workspace, fromExpanded: true))
    }

    private var artworkColumn: some View {
        VStack(spacing: 16) {
            ArtworkView(image: player.currentTrack?.image, pixelWidth: 900)
                .frame(width: 300, height: 300)
            VStack(spacing: 8) {
                Text(player.currentTrack?.title ?? L10n.text("Nothing playing")).font(.title.bold()).lineLimit(2).multilineTextAlignment(.center)
                Text(player.currentTrack?.artistName ?? L10n.text("Choose music from your library")).foregroundStyle(Theme.muted).lineLimit(2)
                if let album = player.currentTrack?.album { Text(album.name).font(.callout).foregroundStyle(Theme.muted) }
                if let info = player.streamInfo {
                    StreamQualityBadge(info: info)
                }
                if let track = player.currentTrack {
                    Button(player.currentTrack?.isFavorite == true ? L10n.text("Unfavorite") : L10n.text("Favorite"), systemImage: "heart") {
                        workspace.toggleFavorite(.track(track))
                    }.contextMenu { MacMusicMenu(item: .track(track), workspace: workspace) }
                }
                if player.error != nil { Text(L10n.text("Playback failed. Try another song or check your connection.")).foregroundStyle(.red).font(.callout) }
            }.padding(.horizontal, 12)
        }
    }
}
