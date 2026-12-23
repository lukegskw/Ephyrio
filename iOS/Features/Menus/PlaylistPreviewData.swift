#if DEBUG
import Foundation
import JellyCore

/// An in-memory set of playlists for previews and UI tests: adding songs raises the count the picker shows and
/// editing keeps the preview's own ordering and names.
enum PlaylistPreviewData {
    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var playlists = [Playlist(id: "pl-nova", name: "Nova Favorites", trackCount: 12),
                                 Playlist(id: "pl-night", name: "Late Night Drive", trackCount: 20)]
        private var orders: [String: [String]] = [:]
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
        func rename(_ playlist: Playlist, to name: String) {
            lock.withLock {
                guard let index = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
                let old = playlists[index]
                playlists[index] = Playlist(id: old.id, name: name, trackCount: old.trackCount,
                                            duration: old.duration, isFavorite: old.isFavorite, image: old.image)
            }
        }
        func remove(_ playlist: Playlist, entryIDs: [String]) {
            lock.withLock {
                let dropped = Set(entryIDs)
                if let order = orders[playlist.id] {
                    let remaining = order.filter { !dropped.contains($0) }
                    orders[playlist.id] = remaining
                    if let index = playlists.firstIndex(where: { $0.id == playlist.id }) {
                        let old = playlists[index]
                        playlists[index] = Playlist(id: old.id, name: old.name, trackCount: remaining.count,
                                                    duration: old.duration, isFavorite: old.isFavorite, image: old.image)
                    }
                }
            }
        }
        func move(_ playlist: Playlist, entryID: String, toIndex newIndex: Int) {
            lock.withLock {
                guard var order = orders[playlist.id], let from = order.firstIndex(of: entryID),
                      newIndex >= 0, newIndex < order.count, from != newIndex else { return }
                let moved = order.remove(at: from)
                order.insert(moved, at: newIndex)
                orders[playlist.id] = order
            }
        }
        func delete(_ playlist: Playlist) {
            lock.withLock {
                playlists.removeAll { $0.id == playlist.id }
                orders[playlist.id] = nil
            }
        }
    }

    static func editor() -> PlaylistEditor {
        let box = Box()
        return PlaylistEditor(
            playlists: { box.all() },
            add: { playlist, tracks in box.grow(playlist, by: tracks.count) },
            create: { name, tracks in box.make(name, count: tracks.count) },
            remove: { playlist, entryIDs in box.remove(playlist, entryIDs: entryIDs) },
            move: { playlist, entryID, index in box.move(playlist, entryID: entryID, toIndex: index) },
            rename: { playlist, name in box.rename(playlist, to: name) },
            delete: { playlist in box.delete(playlist) })
    }
}
#endif
