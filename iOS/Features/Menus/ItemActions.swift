import SwiftUI
import JellyCore

/// What a menu can queue: songs it already has, or a collection the shell loads first.
enum EnqueueSource {
    case tracks([Track])
    case album(Album)
    case playlist(Playlist)
    /// The artist's most played songs.
    case artist(Artist)
}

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
    var playNext: @MainActor (EnqueueSource) -> Void = { _ in }
    var addToQueue: @MainActor (EnqueueSource) -> Void = { _ in }
    var open: @MainActor (Destination) -> Void = { _ in }
    var addToPlaylist: @MainActor (PlaylistSource) -> Void = { _ in }
    var setFavorite: @MainActor (_ id: String, _ wanted: Bool) -> Void = { _, _ in }
}

extension EnvironmentValues {
    @Entry var itemActions = ItemActions()
    @Entry var favoriteStore: FavoriteStore?
}

// MARK: Menu contents

/// The items of a song's menu. Used for the long press on a row and for the "..." menu of Now Playing.
struct TrackMenuItems: View {
    let track: Track
    @Environment(\.itemActions) private var actions
    @Environment(\.favoriteStore) private var favorites

    var body: some View {
        Button { actions.playNext(.tracks([track])) } label: { Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") }
        Button { actions.addToQueue(.tracks([track])) } label: { Label("Add to queue", systemImage: "text.line.last.and.arrowtriangle.forward") }
        if let album = track.album {
            Button {
                actions.open(.album(Album(id: album.id, title: album.name, artistName: track.albumArtistName ?? track.artistName, image: track.image)))
            } label: { Label("Go to album", systemImage: "square.stack") }
        }
        switch track.artists.count {
        case 0: EmptyView()
        case 1:
            Button { actions.open(.artist(Artist(id: track.artists[0].id, name: track.artists[0].name))) } label: {
                Label("Go to artist", systemImage: "music.mic")
            }
        default:
            Menu {
                ForEach(track.artists) { artist in
                    Button(artist.name) { actions.open(.artist(Artist(id: artist.id, name: artist.name))) }
                }
            } label: { Label("Go to artist", systemImage: "music.mic") }
        }
        Button { actions.addToPlaylist(.tracks([track])) } label: { Label("Add to playlist…", systemImage: "text.badge.plus") }
        FavoriteItem(id: track.id, isFavorite: track.isFavorite)
        DownloadItem()
    }
}

struct AlbumMenuItems: View {
    let album: Album
    @Environment(\.itemActions) private var actions

    var body: some View {
        Button { actions.playNext(.album(album)) } label: { Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") }
        Button { actions.addToQueue(.album(album)) } label: { Label("Add to queue", systemImage: "text.line.last.and.arrowtriangle.forward") }
        if let artist = album.artists.first {
            Button { actions.open(.artist(Artist(id: artist.id, name: artist.name))) } label: { Label("Go to artist", systemImage: "music.mic") }
        }
        Button { actions.addToPlaylist(.album(album)) } label: { Label("Add to playlist…", systemImage: "text.badge.plus") }
        FavoriteItem(id: album.id, isFavorite: album.isFavorite)
        DownloadItem()
    }
}

struct ArtistMenuItems: View {
    let artist: Artist
    @Environment(\.itemActions) private var actions

    var body: some View {
        Button { actions.playNext(.artist(artist)) } label: { Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") }
        Button { actions.addToQueue(.artist(artist)) } label: { Label("Add to queue", systemImage: "text.line.last.and.arrowtriangle.forward") }
        FavoriteItem(id: artist.id, isFavorite: artist.isFavorite)
    }
}

struct PlaylistMenuItems: View {
    let playlist: Playlist
    @Environment(\.itemActions) private var actions

    var body: some View {
        Button { actions.playNext(.playlist(playlist)) } label: { Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") }
        Button { actions.addToQueue(.playlist(playlist)) } label: { Label("Add to queue", systemImage: "text.line.last.and.arrowtriangle.forward") }
        DownloadItem()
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
            Label(now ? "Unfavorite" : "Favorite", systemImage: now ? "heart.slash" : "heart")
        }
    }
}

/// Offline listening arrives with the downloads phase; the item is here so the menu is complete and never moves.
private struct DownloadItem: View {
    var body: some View {
        Button {} label: { Label("Download", systemImage: "arrow.down.circle") }
            .disabled(true)
    }
}

extension View {
    func trackMenu(_ track: Track) -> some View { contextMenu { TrackMenuItems(track: track) } }
    func albumMenu(_ album: Album) -> some View { contextMenu { AlbumMenuItems(album: album) } }
    func artistMenu(_ artist: Artist) -> some View { contextMenu { ArtistMenuItems(artist: artist) } }
    func playlistMenu(_ playlist: Playlist) -> some View { contextMenu { PlaylistMenuItems(playlist: playlist) } }
}
