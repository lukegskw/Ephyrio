import SwiftUI
import JellyCore

struct MacDetailsView: View {
    let item: LibraryEntry
    let workspace: MacWorkspace
    var body: some View {
        Group {
            switch item {
            case .genre(let genre):
                MacLibraryView(content: LibraryContent(kind: .albums, genreID: genre.id), title: genre.name, workspace: workspace)
            case .artist(let artist): MacArtistDetails(artist: artist, workspace: workspace)
            default: MacCollectionDetails(item: item, workspace: workspace)
            }
        }.navigationTitle(item.title).background(Theme.ink)
            .onAppear { if let source = item.source { workspace.select(.collection(source), item: item) } }
    }
}

private struct MacCollectionDetails: View {
    let item: LibraryEntry
    let workspace: MacWorkspace
    @State private var model: Loadable<[Track]>
    @State private var playlistSongs: [Track]?
    @State private var isMutatingPlaylist = false
    init(item: LibraryEntry, workspace: MacWorkspace) {
        self.item = item
        self.workspace = workspace
        let details = workspace.context.details
        _model = State(initialValue: Loadable {
            switch item {
            case .album(let album): try await details.albumTracks(album)
            case .playlist(let playlist): try await details.playlistTracks(playlist)
            case .track(let track): [track]
            default: []
            }
        })
    }
    private var displayedSongs: [Track] { playlistSongs ?? model.value ?? [] }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                MacDetailHeader(item: item, workspace: workspace, songs: displayedSongs)
                if let songs = playlistSongs ?? model.value {
                    if songs.isEmpty { Text(L10n.text("No playable songs.")).foregroundStyle(.secondary) }
                    if case .playlist(let playlist) = item {
                        MacPlaylistSongList(songs: songs, playlist: playlist, workspace: workspace,
                                            move: moveSong, remove: removeSong)
                    } else {
                        MacSongList(songs: songs, workspace: workspace)
                    }
                } else if model.phase == .failed {
                    Button(L10n.text("Couldn't load songs. Retry")) { Task { await model.reload() } }
                } else { ProgressView(L10n.text("Loading songs…")) }
            }.padding(24)
        }.task { await model.loadIfNeeded() }
        .toolbar { Button(L10n.text("Refresh"), systemImage: "arrow.clockwise") { Task { await model.reload() } } }
        .onChange(of: workspace.playlistRevision) { _, _ in
            if case .playlist = item { Task { await model.reload() } }
        }
        .onChange(of: model.value) { _, _ in playlistSongs = nil }
    }

    private func moveSong(from: Int, to: Int) {
        guard case .playlist(let playlist) = item, !isMutatingPlaylist else { return }
        let current = displayedSongs
        guard current.indices.contains(from), current.indices.contains(to), from != to,
              let entryID = current[from].playlistItemID else { return }
        let previous = playlistSongs
        var updated = current
        let moved = updated.remove(at: from)
        updated.insert(moved, at: to)
        playlistSongs = updated
        isMutatingPlaylist = true
        Task { @MainActor in
            let success = await workspace.movePlaylistItem(playlist, entryID: entryID, toIndex: to)
            isMutatingPlaylist = false
            if !success { playlistSongs = previous }
        }
    }

    private func removeSong(at index: Int) {
        guard case .playlist(let playlist) = item, !isMutatingPlaylist else { return }
        let current = displayedSongs
        guard current.indices.contains(index), let entryID = current[index].playlistItemID else { return }
        let previous = playlistSongs
        var updated = current
        updated.remove(at: index)
        playlistSongs = updated
        isMutatingPlaylist = true
        Task { @MainActor in
            let success = await workspace.removeFromPlaylist(playlist, entryIDs: [entryID])
            isMutatingPlaylist = false
            if !success { playlistSongs = previous }
        }
    }
}

private struct MacArtistDetails: View {
    let artist: Artist
    let workspace: MacWorkspace
    @State private var model: Loadable<ArtistContent>
    init(artist: Artist, workspace: MacWorkspace) {
        self.artist = artist
        self.workspace = workspace
        let details = workspace.context.details
        _model = State(initialValue: Loadable { try await details.artistContent(artist) })
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                MacDetailHeader(item: .artist(artist), workspace: workspace, songs: model.value?.topTracks ?? [])
                Button(L10n.text("Start artist mix"), systemImage: "shuffle") { workspace.start(.artistMix(artist)) }
                if let content = model.value {
                    if content.topTracksFailed || content.albumsFailed {
                        Button(L10n.text("Some artist content couldn't load. Retry")) { Task { await model.reload() } }
                    }
                    Text(L10n.text("Most played")).font(.title2.bold())
                    MacSongList(songs: content.topTracks, workspace: workspace)
                    Text(L10n.text("Albums")).font(.title2.bold())
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 210), spacing: 20)], spacing: 20) {
                        ForEach(content.albums) { MacEntryCard(item: .album($0), workspace: workspace) }
                    }
                } else if model.phase == .failed {
                    Button(L10n.text("Couldn't load artist. Retry")) { Task { await model.reload() } }
                } else { ProgressView(L10n.text("Loading artist…")) }
            }.padding(24)
        }.task { await model.loadIfNeeded() }
    }
}

private struct MacDetailHeader: View {
    let item: LibraryEntry
    let workspace: MacWorkspace
    let songs: [Track]

    private var downloadState: CollectionDownloadState {
        guard let downloads = workspace.context.downloads else { return .notDownloaded }
        switch item {
        case .artist(let artist):
            return downloads.collectionDownloadState(collectionID: "artist-" + artist.id)
        case .album, .playlist, .track:
            return songs.isEmpty ? .notDownloaded : downloads.collectionDownloadState(for: songs)
        case .genre:
            return .notDownloaded
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 24) {
            ArtworkView(image: item.image, pixelWidth: 600).frame(width: 190, height: 190)
            VStack(alignment: .leading, spacing: 12) {
                Text(item.title).font(.largeTitle.bold()).textSelection(.enabled)
                Text(item.subtitle).foregroundStyle(Theme.muted)
                Text(L10n.text("\(songs.count) songs · \(macDuration(songs.reduce(0) { $0 + $1.duration }))")).font(.caption).foregroundStyle(Theme.muted)
                HStack {
                    HStack {
                        Button(L10n.text("Play"), systemImage: "play.fill") { workspace.start(.tracks(songs, startingAt: 0, shuffled: false)) }
                            .buttonStyle(.borderedProminent)
                        Button(L10n.text("Shuffle"), systemImage: "shuffle") { workspace.start(.tracks(songs, startingAt: nil, shuffled: true)) }
                        Button(L10n.text("Add to Queue"), systemImage: "text.badge.plus") { workspace.start(.addToQueue(songs)) }
                        Button(L10n.text("Add to Playlist…"), systemImage: "text.badge.plus") { workspace.playlistSelection = .tracks(songs) }
                    }.disabled(songs.isEmpty)
                    if let source = item.source, workspace.context.download != nil {
                        switch downloadState {
                        case .downloaded:
                            Button(L10n.text("Downloaded"), systemImage: "checkmark.circle.fill") {}
                                .disabled(true)
                                .accessibilityIdentifier("mac.detail.downloaded")
                        case .downloading(let completed, let total):
                            Button(L10n.text("Downloading (\(completed)/\(total))"), systemImage: "arrow.down.circle") {}
                                .disabled(true)
                                .accessibilityIdentifier("mac.detail.downloading")
                        case .partial, .notDownloaded:
                            Button(L10n.text("Download"), systemImage: "arrow.down.circle") { workspace.downloadSelection(source) }
                                .accessibilityIdentifier("mac.detail.download")
                        }
                    }
                    if case .playlist(let playlist) = item {
                        Menu {
                            Button(L10n.text("Rename…"), systemImage: "pencil") { workspace.beginRenaming(playlist) }
                            Button(L10n.text("Delete Playlist…"), systemImage: "trash", role: .destructive) {
                                workspace.beginDeleting(playlist)
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help(L10n.text("More"))
                        .accessibilityLabel(L10n.text("More"))
                        .accessibilityIdentifier("mac.playlist.menu")
                    }
                }
            }
        }.contextMenu { MacMusicMenu(item: item, workspace: workspace) }
        .dropDestination(for: MacMusicTransfer.self) { values, _ in
            guard case .playlist(let playlist) = item else { return false }
            return workspace.dropIntoPlaylist(values, playlist: playlist)
        }
    }
}

struct MacSongList: View {
    let songs: [Track]
    let workspace: MacWorkspace
    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(songs.indices, id: \.self) { index in
                let track = songs[index]
                Button { workspace.start(.tracks(songs, startingAt: index, shuffled: false)) } label: {
                    TrackRow(track: track, isCurrent: workspace.player.currentTrack?.id == track.id,
                             isPlaying: workspace.player.isPlaying,
                             isDownloaded: workspace.context.downloads?.isTrackDownloaded(track.id) ?? false)
                }
                .buttonStyle(.plain)
                .modifier(MacTrackDragSource(selection: .tracks([track]), workspace: workspace))
                .modifier(MacMusicAccessibility(item: .track(track), selection: .tracks([track]), workspace: workspace, activate: { workspace.start(.tracks(songs, startingAt: index, shuffled: false)) }))
                .contextMenu { MacMusicMenu(item: .track(track), workspace: workspace) }
                Divider()
            }
        }
    }
}

/// A playlist's songs: the standard menu plus reordering and removal, with local optimistic state managed by the parent.
private struct MacPlaylistSongList: View {
    let songs: [Track]
    let playlist: Playlist
    let workspace: MacWorkspace
    let move: (Int, Int) -> Void
    let remove: (Int) -> Void
    @State private var dropTarget: Int?

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(songs.indices, id: \.self) { index in
                let track = songs[index]
                Button { workspace.start(.tracks(songs, startingAt: index, shuffled: false)) } label: {
                    TrackRow(track: track, isCurrent: workspace.player.currentTrack?.id == track.id,
                             isPlaying: workspace.player.isPlaying,
                             isDownloaded: workspace.context.downloads?.isTrackDownloaded(track.id) ?? false)
                }
                .buttonStyle(.plain)
                .modifier(MacMusicAccessibility(item: .track(track), selection: .tracks([track]), workspace: workspace,
                                                activate: { workspace.start(.tracks(songs, startingAt: index, shuffled: false)) },
                                                playlistActions: accessibilityActions(for: index, track: track)))
                .contextMenu {
                    MacMusicMenu(item: .track(track), workspace: workspace)
                    Divider()
                    Button(L10n.text("Move Up")) { move(index, index - 1) }.disabled(index == 0)
                    Button(L10n.text("Move Down")) { move(index, index + 1) }.disabled(index + 1 >= songs.count)
                    if track.playlistItemID != nil {
                        Button(role: .destructive) { remove(index) } label: {
                            Label(L10n.text("Remove from Playlist"), systemImage: "minus.circle")
                        }
                    }
                }
                .draggable(workspace.dragPlaylistEntry(track, playlistID: playlist.id))
                .dropDestination(for: MacMusicTransfer.self) { items, _ in
                    if items.count == 1, case .playlistEntry(let id) = items[0],
                       let entryID = workspace.takePlaylistEntry(id, forPlaylist: playlist.id) {
                        guard let from = songs.firstIndex(where: { $0.playlistItemID == entryID }),
                              from != index else { return false }
                        move(from, index)
                        return true
                    }
                    return workspace.dropIntoPlaylist(items, playlist: playlist)
                } isTargeted: { targeted in
                    if targeted { dropTarget = index }
                    else if dropTarget == index { dropTarget = nil }
                }
                .overlay {
                    if dropTarget == index {
                        RoundedRectangle(cornerRadius: 8).stroke(Theme.accent, lineWidth: 2).allowsHitTesting(false)
                    }
                }
                Divider()
            }
        }
    }

    private func accessibilityActions(for index: Int, track: Track) -> MacPlaylistAccessibilityActions {
        MacPlaylistAccessibilityActions(
            moveUp: index > 0 ? { move(index, index - 1) } : nil,
            moveDown: index + 1 < songs.count ? { move(index, index + 1) } : nil,
            remove: track.playlistItemID != nil ? { remove(index) } : nil)
    }
}
