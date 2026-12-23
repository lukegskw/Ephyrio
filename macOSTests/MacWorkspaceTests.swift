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

private actor MacPlaylistWriteRecorder {
    var lastRemove: (playlist: String, entries: [String])?
    var lastMove: (playlist: String, entry: String, index: Int)?
    var lastRename: (playlist: String, name: String)?
    var lastDelete: String?
    var calls = 0
    var failure: Error?
    func setFailure(_ error: Error?) { failure = error }
    func remove(_ playlist: Playlist, _ entryIDs: [String]) throws {
        if let failure { throw failure }
        calls += 1; lastRemove = (playlist.id, entryIDs)
    }
    func move(_ playlist: Playlist, _ entryID: String, _ index: Int) throws {
        if let failure { throw failure }
        calls += 1; lastMove = (playlist.id, entryID, index)
    }
    func rename(_ playlist: Playlist, _ name: String) throws {
        if let failure { throw failure }
        calls += 1; lastRename = (playlist.id, name)
    }
    func delete(_ playlist: Playlist) throws {
        if let failure { throw failure }
        calls += 1; lastDelete = playlist.id
    }
}

@MainActor @Suite struct MacPlaylistEditingTests {
    private func workspace(_ recorder: MacPlaylistWriteRecorder) -> MacWorkspace {
        var context = makeWorkspace().context
        context.playlists = PlaylistEditor(
            playlists: { [] }, add: { _, _ in },
            create: { name, tracks in Playlist(id: "new", name: name, trackCount: tracks.count) },
            remove: { playlist, entryIDs in try await recorder.remove(playlist, entryIDs) },
            move: { playlist, entryID, index in try await recorder.move(playlist, entryID, index) },
            rename: { playlist, name in try await recorder.rename(playlist, name) },
            delete: { playlist in try await recorder.delete(playlist) })
        return MacWorkspace(context: context)
    }

    @Test func renamePlaylistUpdatesOpenPathAndReportsFailure() async {
        let recorder = MacPlaylistWriteRecorder()
        let subject = workspace(recorder)
        let playlist = Playlist(id: "p", name: "Old")
        subject.path = [.item(.playlist(playlist))]
        subject.selectedItem = .playlist(playlist)
        let oldPlaylists = subject.context.library.list(for: LibraryContent(kind: .playlists))

        #expect(await subject.renamePlaylist(playlist, name: "  New name  "))
        #expect(await recorder.lastRename?.playlist == "p")
        #expect(await recorder.lastRename?.name == "New name")
        #expect(subject.path == [.item(.playlist(Playlist(id: "p", name: "New name")))])
        #expect(subject.selectedItem == .playlist(Playlist(id: "p", name: "New name")))
        #expect(subject.notice == "Playlist renamed")
        #expect(subject.playlistRevision == 1)
        #expect(subject.context.library.list(for: LibraryContent(kind: .playlists)) !== oldPlaylists)

        await recorder.setFailure(LibraryError.httpStatus(500))
        #expect(await subject.renamePlaylist(playlist, name: "Another") == false)
        #expect(subject.path == [.item(.playlist(Playlist(id: "p", name: "New name")))], "failed rename leaves the path untouched")
        #expect(subject.error == "Couldn't rename this playlist. Check your connection and try again.")
        #expect(subject.playlistRevision == 1)
        #expect(await recorder.calls == 1)
        #expect(await subject.renamePlaylist(playlist, name: "   ") == false)
    }

    @Test func deletePlaylistPopsTheOpenPlaylistAndReportsFailure() async {
        let recorder = MacPlaylistWriteRecorder()
        let subject = workspace(recorder)
        let playlist = Playlist(id: "p", name: "Road trip")
        let other = Playlist(id: "q", name: "Other")
        let album = Album(id: "a", title: "Album", artistName: "Artist")
        subject.path = [.item(.playlist(other)), .item(.playlist(playlist)), .item(.album(album))]
        subject.selectedItem = .playlist(playlist)
        let oldPlaylists = subject.context.library.list(for: LibraryContent(kind: .playlists))

        #expect(await subject.deletePlaylist(playlist))
        #expect(await recorder.lastDelete == "p")
        #expect(subject.path == [.item(.playlist(other)), .item(.album(album))])
        #expect(subject.selectedItem == nil)
        #expect(subject.notice == "Deleted Road trip")
        #expect(subject.playlistRevision == 1)
        #expect(subject.context.library.list(for: LibraryContent(kind: .playlists)) !== oldPlaylists)

        await recorder.setFailure(LibraryError.httpStatus(500))
        #expect(await subject.deletePlaylist(other) == false)
        #expect(subject.path == [.item(.playlist(other)), .item(.album(album))], "failed delete leaves the path untouched")
        #expect(subject.error == "Couldn't delete this playlist. Check your connection and try again.")
        #expect(subject.playlistRevision == 1)
    }

    @Test func removeAndMovePlaylistEntriesReportSuccessAndFailure() async {
        let recorder = MacPlaylistWriteRecorder()
        let subject = workspace(recorder)
        let playlist = Playlist(id: "p", name: "Road trip")

        #expect(await subject.removeFromPlaylist(playlist, entryIDs: ["e1", "e2"]))
        #expect(await recorder.lastRemove?.playlist == "p")
        #expect(await recorder.lastRemove?.entries == ["e1", "e2"])
        #expect(subject.notice == "Removed 2 songs from Road trip")
        #expect(subject.playlistRevision == 1)

        #expect(await subject.movePlaylistItem(playlist, entryID: "e1", toIndex: 3))
        #expect(await recorder.lastMove?.playlist == "p")
        #expect(await recorder.lastMove?.entry == "e1")
        #expect(await recorder.lastMove?.index == 3)
        #expect(subject.notice == "Playlist order updated")
        #expect(subject.playlistRevision == 2)

        await recorder.setFailure(LibraryError.httpStatus(500))
        #expect(await subject.removeFromPlaylist(playlist, entryIDs: ["e1"]) == false)
        #expect(subject.error == "Couldn't remove these songs. Check the playlist before trying again.")
        #expect(subject.playlistRevision == 2)
        #expect(await subject.movePlaylistItem(playlist, entryID: "e1", toIndex: 0) == false)
        #expect(subject.error == "Couldn't reorder this playlist. Check your connection and try again.")
        #expect(subject.playlistRevision == 2)
        #expect(await subject.removeFromPlaylist(playlist, entryIDs: []) == false)
        #expect(await subject.movePlaylistItem(playlist, entryID: "", toIndex: 0) == false)
    }
}

@MainActor @Suite struct MacDownloadSelectionTests {
    private let track = Track(id: "song", title: "Song", artistName: "Artist")
    private let album = Album(id: "album", title: "Album", artistName: "Artist")
    private let playlist = Playlist(id: "playlist", name: "Playlist")
    private let artist = Artist(id: "artist", name: "Artist")

    @Test func downloadSelectionForwardsEveryCollectionSourceAndShowsNotice() async {
        let recorder = MacDownloadRecorder()
        var context = makeWorkspace().context
        context.download = { try recorder.record($0) }
        let workspace = MacWorkspace(context: context)

        workspace.downloadSelection(.tracks([track]))
        workspace.downloadSelection(.album(album))
        workspace.downloadSelection(.playlist(playlist))
        workspace.downloadSelection(.artist(artist))

        #expect(await macEventually { recorder.labels.count == 4 && workspace.notice == "Added to downloads" })
        #expect(Set(recorder.labels) == ["tracks:song", "album:album", "playlist:playlist", "artist:artist"])
        #expect(workspace.error == nil)
    }

    @Test func downloadSelectionFailureShowsAnActionableError() async {
        let recorder = MacDownloadRecorder()
        recorder.failure = LibraryError.httpStatus(500)
        var context = makeWorkspace().context
        context.download = { try recorder.record($0) }
        let workspace = MacWorkspace(context: context)

        workspace.downloadSelection(.album(album))

        #expect(await macEventually { workspace.error == "Couldn't download this selection. Try again when connected." })
        #expect(workspace.notice == nil)
    }

    @Test func staleSessionIgnoresDownloadSelectionAndLateCompletion() async {
        let gate = MacDownloadGate()
        var current = true
        var context = makeWorkspace().context
        context.isCurrent = { current }
        context.download = { _ in await gate.wait() }
        let workspace = MacWorkspace(context: context)

        workspace.downloadSelection(.tracks([track]))
        #expect(await macEventually { gate.waiting })
        current = false
        gate.finish()
        #expect(await macEventually { workspace.edits.isEmpty })
        #expect(workspace.notice == nil && workspace.error == nil)

        // A stale context does not even start a new download.
        let recorder = MacDownloadRecorder()
        var staleContext = makeWorkspace().context
        staleContext.isCurrent = { false }
        staleContext.download = { try recorder.record($0) }
        let stale = MacWorkspace(context: staleContext)
        stale.downloadSelection(.artist(artist))
        await Task.yield()
        #expect(recorder.labels.isEmpty && stale.notice == nil && stale.error == nil)
    }
}

@MainActor private final class MacDownloadRecorder {
    var labels: [String] = []
    var failure: Error?

    func record(_ source: EnqueueSource) throws {
        if let failure { throw failure }
        switch source {
        case .tracks(let tracks): labels.append("tracks:" + tracks.map(\.id).joined(separator: ","))
        case .album(let album): labels.append("album:" + album.id)
        case .playlist(let playlist): labels.append("playlist:" + playlist.id)
        case .artist(let artist): labels.append("artist:" + artist.id)
        }
    }
}

@MainActor private final class MacDownloadGate {
    private var continuation: CheckedContinuation<Void, Never>?
    var waiting: Bool { continuation != nil }
    func wait() async { await withCheckedContinuation { continuation = $0 } }
    func finish() { continuation?.resume(); continuation = nil }
}

@MainActor func makeWorkspace(home suppliedHome: HomeModel? = nil, play: @escaping @MainActor (PlaybackRequest) async throws -> Bool = { _ in true }) -> MacWorkspace {
    let player = PlayerEngine(backend: MacTestBackend()) { URL(string: "https://audio.invalid/\($0.id)") }
    let home = suppliedHome ?? HomeModel(store: MacTestHomeStore()) { HomeLoadResult(snapshot: HomeSnapshot()) }
    let library = LibraryModel(loadPage: { _, start, _ in LibraryPage(items: [], startIndex: start, totalCount: 0) }, loadOffset: { _, _ in 0 })
    return MacWorkspace(context: MacLibraryContext(player: player, sleepTimer: SleepTimer(engine: player), home: home, library: library,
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
