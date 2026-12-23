import SwiftUI
import JellyCore

/// Where "Go to album" and "Go to artist" lead.
enum Destination {
    case album(Album)
    case artist(Artist)
}

/// What "Add to playlist" will add.
enum PlaylistSource: Identifiable {
    case tracks([Track])
    case album(Album)

    var id: String {
        switch self {
        case .tracks(let tracks): "tracks-" + tracks.map(\.id).joined(separator: ",")
        case .album(let album): "album-" + album.id
        }
    }
}

/// The actions every long-press menu offers. The shell fills it in once; screens only ask. Missing in a preview, where
/// the buttons simply do nothing.
struct ItemActions {
    var download: (@MainActor (EnqueueSource) -> Void)?
    var playNext: @MainActor (EnqueueSource) -> Void = { _ in }
    var addToQueue: @MainActor (EnqueueSource) -> Void = { _ in }
    var open: @MainActor (Destination) -> Void = { _ in }
    var addToPlaylist: @MainActor (PlaylistSource) -> Void = { _ in }
    var setFavorite: @MainActor (_ id: String, _ wanted: Bool) -> Void = { _, _ in }
}

extension EnvironmentValues {
    @Entry var itemActions = ItemActions()
    @Entry var favoriteStore: FavoriteStore?
    @Entry var downloadManager: DownloadManager?
}

// MARK: Menu contents

/// The items of a song's menu. Used for the long press on a row and for the "..." menu of Now Playing.
struct TrackMenuItems: View {
    let track: Track
    @Environment(\.itemActions) private var actions
    @Environment(\.favoriteStore) private var favorites

    var body: some View {
        Button { actions.playNext(.tracks([track])) } label: { Label(L10n.text("Play next"), systemImage: "text.line.first.and.arrowtriangle.forward") }
        Button { actions.addToQueue(.tracks([track])) } label: { Label(L10n.text("Add to queue"), systemImage: "text.line.last.and.arrowtriangle.forward") }
        if let album = track.albumForNavigation {
            Button { actions.open(.album(album)) } label: { Label(L10n.text("Go to album"), systemImage: "square.stack") }
        }
        let artists = track.artistsForNavigation
        switch artists.count {
        case 0: EmptyView()
        case 1:
            Button { actions.open(.artist(artists[0])) } label: { Label(L10n.text("Go to artist"), systemImage: "music.mic") }
        default:
            Menu {
                ForEach(artists) { artist in Button(artist.name) { actions.open(.artist(artist)) } }
            } label: { Label(L10n.text("Go to artist"), systemImage: "music.mic") }
        }
        Button { actions.addToPlaylist(.tracks([track])) } label: { Label(L10n.text("Add to playlist…"), systemImage: "text.badge.plus") }
        FavoriteItem(id: track.id, isFavorite: track.isFavorite)
        DownloadItem(source: .tracks([track]))
    }
}

struct AlbumMenuItems: View {
    let album: Album
    @Environment(\.itemActions) private var actions

    var body: some View {
        Button { actions.playNext(.album(album)) } label: { Label(L10n.text("Play next"), systemImage: "text.line.first.and.arrowtriangle.forward") }
        Button { actions.addToQueue(.album(album)) } label: { Label(L10n.text("Add to queue"), systemImage: "text.line.last.and.arrowtriangle.forward") }
        if let artist = album.artists.first {
            Button { actions.open(.artist(Artist(id: artist.id, name: artist.name, image: ImageRef(itemID: artist.id)))) } label: {
                Label(L10n.text("Go to artist"), systemImage: "music.mic")
            }
        }
        Button { actions.addToPlaylist(.album(album)) } label: { Label(L10n.text("Add to playlist…"), systemImage: "text.badge.plus") }
        FavoriteItem(id: album.id, isFavorite: album.isFavorite)
        DownloadItem(source: .album(album))
    }
}

struct ArtistMenuItems: View {
    let artist: Artist
    @Environment(\.itemActions) private var actions

    var body: some View {
        Button { actions.playNext(.artist(artist)) } label: { Label(L10n.text("Play next"), systemImage: "text.line.first.and.arrowtriangle.forward") }
        Button { actions.addToQueue(.artist(artist)) } label: { Label(L10n.text("Add to queue"), systemImage: "text.line.last.and.arrowtriangle.forward") }
        FavoriteItem(id: artist.id, isFavorite: artist.isFavorite)
        DownloadItem(source: .artist(artist))
    }
}

struct PlaylistMenuItems: View {
    let playlist: Playlist
    @Environment(\.itemActions) private var actions

    var body: some View {
        Button { actions.playNext(.playlist(playlist)) } label: { Label(L10n.text("Play next"), systemImage: "text.line.first.and.arrowtriangle.forward") }
        Button { actions.addToQueue(.playlist(playlist)) } label: { Label(L10n.text("Add to queue"), systemImage: "text.line.last.and.arrowtriangle.forward") }
        DownloadItem(source: .playlist(playlist))
    }
}

/// "Favorite" or "Unfavorite", following the last change made in the app.
private struct FavoriteItem: View {
    let id: String
    let isFavorite: Bool
    @Environment(\.itemActions) private var actions
    @Environment(\.favoriteStore) private var favorites

    var body: some View {
        let now = favorites?.isFavorite(id, fallback: isFavorite) ?? isFavorite
        Button { actions.setFavorite(id, !now) } label: {
            Label(now ? L10n.text("Unfavorite") : L10n.text("Favorite"), systemImage: now ? "heart.slash" : "heart")
        }
    }
}

/// Download actions use the same account and collection loader as the shell.
private struct DownloadItem: View {
    let source: EnqueueSource
    @Environment(\.itemActions) private var actions
    @Environment(\.downloadManager) private var downloads

    private var state: CollectionDownloadState {
        guard let downloads else { return .notDownloaded }
        switch source {
        case .tracks(let tracks): return downloads.collectionDownloadState(for: tracks)
        case .album(let album): return downloads.collectionDownloadState(collectionID: "album-" + album.id)
        case .playlist(let playlist): return downloads.collectionDownloadState(collectionID: "playlist-" + playlist.id)
        case .artist(let artist): return downloads.collectionDownloadState(collectionID: "artist-" + artist.id)
        }
    }

    var body: some View {
        switch state {
        case .downloaded:
            Button {} label: { Label(L10n.text("Downloaded"), systemImage: "checkmark.circle.fill") }.disabled(true)
        case .downloading(let completed, let total):
            Button {} label: { Label(L10n.text("Downloading (\(completed)/\(total))"), systemImage: "arrow.down.circle") }.disabled(true)
        case .partial, .notDownloaded:
            Button { actions.download?(source) } label: { Label(L10n.text("Download"), systemImage: "arrow.down.circle") }
                .disabled(actions.download == nil)
        }
    }
}

extension View {
    func trackMenu(_ track: Track) -> some View { contextMenu { TrackMenuItems(track: track) } }
    func albumMenu(_ album: Album) -> some View { contextMenu { AlbumMenuItems(album: album) } }
    func artistMenu(_ artist: Artist) -> some View { contextMenu { ArtistMenuItems(artist: artist) } }
    func playlistMenu(_ playlist: Playlist) -> some View { contextMenu { PlaylistMenuItems(playlist: playlist) } }
}
