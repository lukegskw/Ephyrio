import Foundation
import Observation

/// What the "Add to playlist" sheet needs, as closures so the screen and previews do not depend on the network client.
public struct PlaylistEditor: Sendable {
    /// The user's music playlists, by name.
    public let playlists: @Sendable () async throws -> [Playlist]
    public let add: @Sendable (Playlist, [Track]) async throws -> Void
    public let create: @Sendable (String, [Track]) async throws -> Playlist
    public let remove: @Sendable (Playlist, [String]) async throws -> Void
    public let move: @Sendable (Playlist, String, Int) async throws -> Void
    public let rename: @Sendable (Playlist, String) async throws -> Void
    public let delete: @Sendable (Playlist) async throws -> Void

    public init(playlists: @escaping @Sendable () async throws -> [Playlist],
                add: @escaping @Sendable (Playlist, [Track]) async throws -> Void,
                create: @escaping @Sendable (String, [Track]) async throws -> Playlist,
                remove: @escaping @Sendable (Playlist, [String]) async throws -> Void = { _, _ in throw LibraryError.invalidResponse },
                move: @escaping @Sendable (Playlist, String, Int) async throws -> Void = { _, _, _ in throw LibraryError.invalidResponse },
                rename: @escaping @Sendable (Playlist, String) async throws -> Void = { _, _ in throw LibraryError.invalidResponse },
                delete: @escaping @Sendable (Playlist) async throws -> Void = { _ in throw LibraryError.invalidResponse }) {
        self.playlists = playlists
        self.add = add
        self.create = create
        self.remove = remove
        self.move = move
        self.rename = rename
        self.delete = delete
    }

    /// Backed by the server.
    public static func live(_ library: LibraryClient) -> PlaylistEditor {
        PlaylistEditor(
            playlists: {
                try await library.libraryPage(LibraryContent(kind: .playlists), startIndex: 0, limit: 200).items.compactMap { entry in
                    if case .playlist(let playlist)? = entry { playlist } else { nil }
                }
            },
            add: { playlist, tracks in try await library.addToPlaylist(playlistID: playlist.id, trackIDs: tracks.map(\.id)) },
            create: { name, tracks in try await library.createPlaylist(name: name, trackIDs: tracks.map(\.id)) },
            remove: { playlist, entryIDs in try await library.removeFromPlaylist(playlistID: playlist.id, entryIDs: entryIDs) },
            move: { playlist, entryID, index in try await library.movePlaylistItem(playlistID: playlist.id, entryID: entryID, toIndex: index) },
            rename: { playlist, name in try await library.renamePlaylist(playlistID: playlist.id, name: name) },
            delete: { playlist in try await library.deletePlaylist(playlistID: playlist.id) })
    }
}

/// Favorites changed from a menu or from Now Playing, so every menu says "Unfavorite" for what was just favorited even
/// though the lists still hold the older copy of the item. Only what the server accepted is recorded.
@MainActor @Observable
public final class FavoriteStore {
    public private(set) var overrides: [String: Bool] = [:]

    public init() {}

    /// What this item's favorite state is now: the last change made here, else what the screen was built with.
    public func isFavorite(_ id: String, fallback: Bool) -> Bool { overrides[id] ?? fallback }

    public func record(_ id: String, isFavorite: Bool) { overrides[id] = isFavorite }

    /// Sign-out: nothing of this account may carry over to the next.
    public func clear() { overrides = [:] }
}
