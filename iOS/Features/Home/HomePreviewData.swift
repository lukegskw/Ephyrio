#if DEBUG
import Foundation
import JellyCore

@MainActor
enum HomePreviewData {
    static var snapshot: HomeSnapshot {
        HomeSnapshot(recentlyPlayed: ComponentPreviewData.tracks, recentlyAdded: ComponentPreviewData.albums,
                     favorites: [.album(ComponentPreviewData.albums[0]), .track(ComponentPreviewData.tracks[1]),
                                 .artist(ComponentPreviewData.artists[0])],
                     artists: Array(ComponentPreviewData.artists.prefix(2)),
                     mixes: Array(ComponentPreviewData.artists.dropFirst(2)) + [Artist(id: "okaro", name: "Okaro")], randomAlbums: Array(ComponentPreviewData.albums.reversed()))
    }

    static func model() -> HomeModel {
        let arguments = ProcessInfo.processInfo.arguments
        let empty = arguments.contains("--home-empty")
        let failFirst = arguments.contains("--home-failure")
        let stale = arguments.contains("--home-stale")
        var cached = empty ? HomeSnapshot() : snapshot
        if stale { cached.fetchedAt = .distantPast }
        var attempts = 0
        return HomeModel(store: PreviewHomeStore(snapshot: failFirst ? nil : cached)) {
            attempts += 1
            if stale || (failFirst && attempts == 1) { throw LibraryError.unreachable(.notConnectedToInternet) }
            return HomeLoadResult(snapshot: empty ? HomeSnapshot() : snapshot)
        }
    }
}

private struct PreviewHomeStore: HomeSnapshotStore {
    let snapshot: HomeSnapshot?
    func load() -> HomeSnapshot? { snapshot }
    func save(_ snapshot: HomeSnapshot) {}
    func clear() {}
}
#endif
