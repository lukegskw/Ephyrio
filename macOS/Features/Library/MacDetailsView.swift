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
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                MacDetailHeader(item: item, workspace: workspace, songs: model.value ?? [])
                if let songs = model.value {
                    if songs.isEmpty { Text("No playable songs.").foregroundStyle(.secondary) }
                    MacSongList(songs: songs, workspace: workspace)
                } else if model.phase == .failed {
                    Button("Couldn't load songs. Retry") { Task { await model.reload() } }
                } else { ProgressView("Loading songs…") }
            }.padding(24)
        }.task { await model.loadIfNeeded() }
        .toolbar { Button("Refresh", systemImage: "arrow.clockwise") { Task { await model.reload() } } }
        .onChange(of: workspace.playlistRevision) { _, _ in Task { await model.reload() } }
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
                Button("Start artist mix", systemImage: "shuffle") { workspace.start(.artistMix(artist)) }
                if let content = model.value {
                    if content.topTracksFailed || content.albumsFailed {
                        Button("Some artist content couldn't load. Retry") { Task { await model.reload() } }
                    }
                    Text("Most played").font(.title2.bold())
                    MacSongList(songs: content.topTracks, workspace: workspace)
                    Text("Albums").font(.title2.bold())
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 210), spacing: 20)], spacing: 20) {
                        ForEach(content.albums) { MacEntryCard(item: .album($0), workspace: workspace) }
                    }
                } else if model.phase == .failed {
                    Button("Couldn't load artist. Retry") { Task { await model.reload() } }
                } else { ProgressView("Loading artist…") }
            }.padding(24)
        }.task { await model.loadIfNeeded() }
    }
}

private struct MacDetailHeader: View {
    let item: LibraryEntry
    let workspace: MacWorkspace
    let songs: [Track]
    var body: some View {
        HStack(alignment: .center, spacing: 24) {
            ArtworkView(image: item.image, pixelWidth: 600).frame(width: 190, height: 190)
            VStack(alignment: .leading, spacing: 12) {
                Text(item.title).font(.largeTitle.bold()).textSelection(.enabled)
                Text(item.subtitle).foregroundStyle(Theme.muted)
                Text("\(songs.count) songs · \(macDuration(songs.reduce(0) { $0 + $1.duration }))").font(.caption).foregroundStyle(Theme.muted)
                HStack {
                    Button("Play", systemImage: "play.fill") { workspace.start(.tracks(songs, startingAt: 0, shuffled: false)) }
                        .buttonStyle(.borderedProminent)
                    Button("Shuffle", systemImage: "shuffle") { workspace.start(.tracks(songs, startingAt: nil, shuffled: true)) }
                    Button("Add to Queue", systemImage: "text.badge.plus") { workspace.start(.addToQueue(songs)) }
                    Button("Add to Playlist…", systemImage: "text.badge.plus") { workspace.playlistSelection = .tracks(songs) }
                }.disabled(songs.isEmpty)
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
                             isPlaying: workspace.player.isPlaying)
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
