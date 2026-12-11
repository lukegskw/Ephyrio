import Testing
import Foundation
import JellyCore
@testable import Ephyrio

@MainActor @Suite struct MacWorkspaceTests {
    @Test func acceptedMenuFavoritesImmediatelyReconcileTheHomeShelf() async {
        let song = Track(id: "favorite", title: "Favorite", artistName: "Artist", isFavorite: true)
        let home = HomeModel(store: MacTestHomeStore()) { HomeLoadResult(snapshot: HomeSnapshot(favorites: [.track(song)])) }
        await home.refresh()
        let workspace = makeWorkspace(home: home)
        workspace.toggleFavorite(.track(song))
        #expect(await macEventually { home.snapshot?.favorites.isEmpty == true })
        let album = Album(id: "new", title: "New", artistName: "Artist")
        workspace.toggleFavorite(.album(album))
        #expect(await macEventually { home.snapshot?.favorites.first?.id == "album-new" })
        #expect(workspace.favorites.isFavorite("new", fallback: false))
    }
    @Test func browsingDoesNotRememberAnAbandonedSearchButSelectingAResultDoes() {
        let workspace = makeWorkspace()
        workspace.context.search.setQuery("Glass")
        let album = LibraryEntry.album(Album(id: "a", title: "Album", artistName: "Artist"))
        workspace.open(album)
        #expect(workspace.context.search.recents.isEmpty)
        workspace.open(album, rememberSearch: true)
        #expect(workspace.context.search.recents == ["Glass"])
    }

    @Test func collectionNavigationKeepsPlaybackUntilAnExplicitPlay() async {
        var calls = 0
        let workspace = makeWorkspace { _ in calls += 1; return true }
        let album = LibraryEntry.album(Album(id: "a", title: "Album", artistName: "Artist"))
        let playlist = LibraryEntry.playlist(Playlist(id: "p", name: "Playlist"))
        workspace.open(album)
        workspace.open(playlist)
        #expect(workspace.path == [.item(album), .item(playlist)])
        #expect(calls == 0)
        workspace.open(.track(Track(id: "s", title: "Song", artistName: "Artist")))
        #expect(await macEventually { calls == 1 && !workspace.isLoadingPlayback })
    }

    @Test func olderFailureCannotHideANewerLoadingRequestOrShowAnError() async {
        var pending: [CheckedContinuation<Bool, any Error>] = []
        var returned = 0
        let workspace = makeWorkspace { _ in
            defer { returned += 1 }
            return try await withCheckedThrowingContinuation { pending.append($0) }
        }
        workspace.start(.tracks([], startingAt: nil, shuffled: false))
        #expect(await macEventually { pending.count == 1 })
        workspace.start(.tracks([], startingAt: nil, shuffled: true))
        #expect(await macEventually { pending.count == 2 })
        pending[0].resume(throwing: URLError(.notConnectedToInternet))
        #expect(await macEventually { returned == 1 })
        #expect(workspace.isLoadingPlayback && workspace.error == nil)
        pending[1].resume(returning: true)
        #expect(await macEventually { !workspace.isLoadingPlayback })
        #expect(workspace.error == nil)
    }

    @Test func leavingTheWindowSuppressesAnUncooperativeLateFailure() async {
        var pending: CheckedContinuation<Bool, any Error>?
        var returned = false
        let workspace = makeWorkspace { _ in
            defer { returned = true }
            return try await withCheckedThrowingContinuation { pending = $0 }
        }
        workspace.start(.tracks([], startingAt: nil, shuffled: false))
        #expect(await macEventually { pending != nil })
        workspace.cancelPlaybackRequest()
        pending?.resume(throwing: URLError(.notConnectedToInternet))
        #expect(await macEventually { returned })
        #expect(!workspace.isLoadingPlayback && workspace.error == nil)
    }

    @Test func emptyCollectionShowsAnActionableError() async {
        let workspace = makeWorkspace { _ in false }
        workspace.start(.tracks([], startingAt: nil, shuffled: false))
        #expect(await macEventually { !workspace.isLoadingPlayback })
        #expect(workspace.error == "This selection has no playable songs.")
    }

    @Test func lyricsAndQueueInspectorsAreMutuallyExclusive() {
        let workspace = makeWorkspace()
        #expect(!workspace.showsInspector)
        workspace.showsQueue = true
        #expect(workspace.showsQueue && !workspace.showsLyrics && workspace.showsInspector)
        workspace.showsLyrics = true
        #expect(workspace.showsLyrics && !workspace.showsQueue && workspace.showsInspector)
        workspace.showsQueue = true
        #expect(workspace.showsQueue && !workspace.showsLyrics && workspace.showsInspector)
    }

    @Test func seekingToASyncedLyricLineUpdatesPlayerPositionAndIgnoresUnsynced() async {
        let workspace = makeWorkspace()
        workspace.player.play([Track(id: "s", title: "Song", artistName: "Artist", duration: 240)])
        workspace.seekToLyricLine(LyricsLine(id: 0, startTime: nil, text: "Unsynced"))
        await Task.yield()
        #expect(workspace.player.elapsed == 0)

        workspace.seekToLyricLine(LyricsLine(id: 1, startTime: 94.5, text: "Synced line"))
        #expect(await macEventually { abs(workspace.player.elapsed - 94.5) < 0.1 })
    }
}

@MainActor func makeWorkspace(home suppliedHome: HomeModel? = nil, play: @escaping @MainActor (PlaybackRequest) async throws -> Bool = { _ in true }) -> MacWorkspace {
    let player = PlayerEngine(backend: MacTestBackend()) { URL(string: "https://audio.invalid/\($0.id)") }
    let home = suppliedHome ?? HomeModel(store: MacTestHomeStore()) { HomeLoadResult(snapshot: HomeSnapshot()) }
    let library = LibraryModel(loadPage: { _, start, _ in LibraryPage(items: [], startIndex: start, totalCount: 0) }, loadOffset: { _, _ in 0 })
    return MacWorkspace(context: MacLibraryContext(player: player, home: home, library: library,
        search: SearchModel { _ in SearchResults() },
        details: DetailsProvider(albumTracks: { _ in [] }, artistContent: { _ in ArtistContent() }, playlistTracks: { _ in [] }),
        play: play, favorite: { _, _ in true }))
}

@MainActor private final class MacTestBackend: PlaybackBackend {
    var onEvent: (@MainActor (PlaybackEvent) -> Void)?
    var volume: Float = 1
    func load(current: URL, next: URL?, autoplay: Bool) {}
    func setNext(_ url: URL?) {}
    func play() {}
    func pause() {}
    func seek(to seconds: TimeInterval) async {}
    func stop() {}
}
private struct MacTestHomeStore: HomeSnapshotStore {
    func load() -> HomeSnapshot? { nil }
    func save(_ snapshot: HomeSnapshot) {}
    func clear() {}
}
@MainActor func macEventually(_ predicate: @MainActor () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + .seconds(3)
    while !predicate(), ContinuousClock.now < deadline { await Task.yield() }
    return predicate()
}
