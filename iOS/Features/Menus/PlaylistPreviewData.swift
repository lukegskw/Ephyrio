#if DEBUG
import Foundation
import JellyCore

/// An in-memory set of playlists for previews and UI tests: adding songs raises the count the picker shows.
enum PlaylistPreviewData {
    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var playlists = [Playlist(id: "pl-nova", name: "Nova Favorites", trackCount: 12),
                                 Playlist(id: "pl-night", name: "Late Night Drive", trackCount: 20)]
        func all() -> [Playlist] { lock.withLock { playlists } }
        func grow(_ playlist: Playlist, by count: Int) {
            lock.withLock {
                if let index = playlists.firstIndex(where: { $0.id == playlist.id }) {
                    playlists[index] = Playlist(id: playlist.id, name: playlist.name, trackCount: (playlists[index].trackCount ?? 0) + count)
                }
            }
        }
        func make(_ name: String, count: Int) -> Playlist {
            lock.withLock {
                let made = Playlist(id: "pl-new-\(playlists.count)", name: name, trackCount: count)
                playlists.append(made)
                return made
            }
        }
    }

    static func editor() -> PlaylistEditor {
        let box = Box()
        return PlaylistEditor(
            playlists: { box.all() },
            add: { playlist, tracks in box.grow(playlist, by: tracks.count) },
            create: { name, tracks in box.make(name, count: tracks.count) })
    }
}
#endif
