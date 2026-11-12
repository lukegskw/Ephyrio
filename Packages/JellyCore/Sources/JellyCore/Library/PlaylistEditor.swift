import Foundation
import Observation

/// What the "Add to playlist" sheet needs, as closures so the screen and previews do not depend on the network client.
public struct PlaylistEditor: Sendable {
    /// The user's music playlists, by name.
    public let playlists: @Sendable () async throws -> [Playlist]
    public let add: @Sendable (Playlist, [Track]) async throws -> Void
    public let create: @Sendable (String, [Track]) async throws -> Playlist

    public init(playlists: @escaping @Sendable () async throws -> [Playlist],
                add: @escaping @Sendable (Playlist, [Track]) async throws -> Void,
                create: @escaping @Sendable (String, [Track]) async throws -> Playlist) {
        self.playlists = playlists
        self.add = add
        self.create = create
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
            create: { name, tracks in try await library.createPlaylist(name: name, trackIDs: tracks.map(\.id)) })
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
