import SwiftUI
import JellyCore

struct PlaylistDetailView: View {
    let playlist: Playlist
    let details: DetailsProvider
    let player: PlayerEngine
    let editor: PlaylistEditor
    let request: (PlaybackRequest) -> Void
    let onPlaylistChanged: () -> Void
    let onPlaylistDeleted: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.itemActions) private var actions
    @Environment(\.downloadManager) private var downloads
    @State private var tracks: Loadable<[Track]>
    @State private var name: String
    @State private var localTracks: [Track]?
    @State private var isEditing = false
    @State private var isMutating = false
    @State private var isRenaming = false
    @State private var renameText = ""
    @State private var confirmsDelete = false
    @State private var toast: String?

    init(playlist: Playlist, details: DetailsProvider, player: PlayerEngine, editor: PlaylistEditor,
         request: @escaping (PlaybackRequest) -> Void,
         onPlaylistChanged: @escaping () -> Void = {},
         onPlaylistDeleted: @escaping () -> Void = {}) {
        self.playlist = playlist
        self.details = details
        self.player = player
        self.editor = editor
        self.request = request
        self.onPlaylistChanged = onPlaylistChanged
        self.onPlaylistDeleted = onPlaylistDeleted
        _tracks = State(initialValue: Loadable { try await details.playlistTracks(playlist) })
        _name = State(initialValue: playlist.name)
    }

    private var list: [Track] { localTracks ?? tracks.value ?? [] }
    private var canEdit: Bool { !list.isEmpty && list.allSatisfy { $0.playlistItemID != nil } }

    var body: some View {
        Group {
            if isEditing {
                VStack(spacing: 0) {
                    header
                    editingList
                }
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        header
                        content
                    }
                }
            }
        }
        .background(Theme.ink)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .task { await tracks.loadIfNeeded() }
        .refreshable {
            await tracks.reload()
            if tracks.phase == .loaded { localTracks = nil }
        }
        .alert(L10n.text("Rename playlist"), isPresented: $isRenaming) {
            TextField(L10n.text("Playlist name"), text: $renameText)
            Button(L10n.text("Save")) { rename() }
            Button(L10n.text("Cancel"), role: .cancel) {}
        }
        .confirmationDialog(L10n.text("Delete playlist?"), isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button(L10n.text("Delete playlist"), role: .destructive) { deletePlaylist() }
            Button(L10n.text("Cancel"), role: .cancel) {}
        } message: {
            Text(L10n.text("This removes the playlist from Jellyfin. The songs stay in your library."))
        }
        .accessibilityIdentifier("detail.playlist")
        .actionToast($toast)
    }

    private var header: some View {
        DetailHeader(image: playlist.image, placeholderSymbol: "music.note.list", title: name, details: detailsLine) {
            EmptyView()
        } actions: {
            DetailActionBar(isEnabled: !list.isEmpty, onDownload: downloadAction,
                            downloadState: downloads?.collectionDownloadState(for: list) ?? .notDownloaded,
                            perform: perform)
        }
    }

    private var downloadAction: (() -> Void)? {
        guard actions.download != nil else { return nil }
        return { actions.download?(.playlist(playlist)) }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if isEditing {
                Button(L10n.text("Done")) { isEditing = false }
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("playlist.editDone")
            } else {
                Menu {
                    Button { isEditing = true } label: {
                        Label(L10n.text("Edit songs"), systemImage: "arrow.up.arrow.down")
                    }
                    .disabled(!canEdit)
                    Button { renameText = name; isRenaming = true } label: {
                        Label(L10n.text("Rename playlist"), systemImage: "pencil")
                    }
                    .disabled(isMutating)
                    Button(role: .destructive) { confirmsDelete = true } label: {
                        Label(L10n.text("Delete playlist"), systemImage: "trash")
                    }
                    .disabled(isMutating)
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundStyle(Theme.text)
                }
                .accessibilityLabel(L10n.text("More"))
                .accessibilityIdentifier("playlist.more")
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch tracks.phase {
        case .idle, .loading: DetailStatus(kind: .loading)
        case .failed: DetailStatus(kind: .failed { Task { await tracks.reload() } })
        case .loaded where list.isEmpty:
            DetailStatus(kind: .empty(title: L10n.text("Empty playlist"), symbol: "music.note.list",
                                      text: L10n.text("Add songs to this playlist from any song or album menu.")))
        case .loaded:
            DetailTrackRows(tracks: list, showsArtwork: true, player: player, removeFromPlaylist: { track in
                removeTrack(track)
            }) { index in
                request(.tracks(list, startingAt: index, shuffled: false))
            }
        }
    }

    private struct EditRow: Identifiable {
        let id: String
        let track: Track
    }

    private var editRows: [EditRow] {
        list.enumerated().map { index, track in
            EditRow(id: track.playlistItemID ?? "\(index)-\(track.id)", track: track)
        }
    }

    private var editingList: some View {
        List {
            ForEach(editRows) { row in
                TrackRow(track: row.track, isCurrent: player.currentTrack?.id == row.track.id,
                         isPlaying: player.isPlaying, showsArtwork: true)
                    .listRowBackground(Theme.ink)
                    .listRowSeparatorTint(Theme.line)
                    .accessibilityIdentifier("playlist.edit.row.\(row.id)")
            }
            .onMove { offsets, destination in moveRows(from: offsets, to: destination) }
            .onDelete { offsets in removeRows(at: offsets) }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.editMode, .constant(.active))
        .accessibilityIdentifier("playlist.editList")
    }

    private var detailsLine: String {
        let count = localTracks?.count ?? tracks.value?.count ?? playlist.trackCount
        let seconds = (localTracks ?? tracks.value)?.reduce(0) { $0 + $1.duration } ?? playlist.duration
        return [count.map(songsCount), seconds.map(detailDuration)].compactMap { $0 }.joined(separator: " · ")
    }

    private func perform(_ action: DetailAction) {
        switch action {
        case .play: request(.tracks(list, startingAt: 0, shuffled: false))
        case .secondary: request(.tracks(list, startingAt: nil, shuffled: true))
        case .playNext: request(.playNext(list)); toast = L10n.text("Playing next")
        case .addToQueue: request(.addToQueue(list)); toast = L10n.text("Added to queue")
        }
    }

    private func rename() {
        let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != name, !isMutating else { return }
        isMutating = true
        Task { @MainActor in
            defer { isMutating = false }
            do {
                try await editor.rename(playlist, trimmed)
                name = trimmed
                onPlaylistChanged()
                toast = L10n.text("Playlist renamed")
            } catch {
                toast = L10n.text("Couldn't rename this playlist. Check your connection and try again.")
            }
        }
    }

    private func deletePlaylist() {
        guard !isMutating else { return }
        isMutating = true
        Task { @MainActor in
            do {
                try await editor.delete(playlist)
                isMutating = false
                onPlaylistDeleted()
                dismiss()
            } catch {
                isMutating = false
                toast = L10n.text("Couldn't delete this playlist. Check your connection and try again.")
            }
        }
    }

    private func moveRows(from offsets: IndexSet, to destination: Int) {
        guard !isMutating, let from = offsets.first else { return }
        let current = list
        let to = destination > from ? destination - 1 : destination
        guard to != from, current.indices.contains(from), to >= 0, to < current.count,
              let entryID = current[from].playlistItemID else { return }
        let previous = localTracks
        var updated = current
        let moved = updated.remove(at: from)
        updated.insert(moved, at: to)
        localTracks = updated
        isMutating = true
        Task { @MainActor in
            defer { isMutating = false }
            do {
                try await editor.move(playlist, entryID, to)
                onPlaylistChanged()
            } catch {
                localTracks = previous
                toast = L10n.text("Couldn't reorder this playlist. Check your connection and try again.")
            }
        }
    }

    private func removeTrack(_ track: Track) {
        guard let entryID = track.playlistItemID,
              let index = list.firstIndex(where: { $0.playlistItemID == entryID }) else { return }
        removeRows(at: IndexSet(integer: index))
    }

    private func removeRows(at offsets: IndexSet) {
        guard !isMutating else { return }
        let current = list
        let valid = offsets.filter { current.indices.contains($0) }.sorted()
        let entryIDs = valid.compactMap { current[$0].playlistItemID }
        guard !entryIDs.isEmpty else { return }
        let previous = localTracks
        let removed = Set(valid)
        let remaining = current.enumerated().filter { !removed.contains($0.offset) }.map(\.element)
        localTracks = remaining
        if remaining.isEmpty { isEditing = false }
        isMutating = true
        Task { @MainActor in
            defer { isMutating = false }
            do {
                try await editor.remove(playlist, entryIDs)
                onPlaylistChanged()
            } catch {
                localTracks = previous
                toast = L10n.text("Couldn't remove these songs. Check the playlist before trying again.")
            }
        }
    }
}
