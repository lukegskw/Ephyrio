import Foundation
import AppKit
import SwiftUI
import Testing
import JellyCore
@testable import Ephyrio

@MainActor @Suite struct MacPolishTests {
    private let song = Track(id: "duplicate", title: "Private library title", artistName: "Artist")
    private func fixture(scope: String = "account-a", current: @escaping @MainActor () -> Bool = { true },
                         store: MacMusicTransferStore = MacMusicTransferStore()) -> MacWorkspace {
        var context = makeWorkspace().context
        context.accountScope = scope; context.isCurrent = current; context.transferStore = store
        return MacWorkspace(context: context)
    }

    @Test func transferHandlesAreOpaqueSingleUseAndAccountScoped() async throws {
        let store = MacMusicTransferStore()
        let value = store.register(.tracks([song]), scope: "account-a", isCurrent: { true })
        let bytes = try JSONEncoder().encode(value)
        let loaded: Data = try await withCheckedThrowingContinuation { continuation in
            value.provider().loadDataRepresentation(forTypeIdentifier: "com.gigliodev.ephyrio.music-selection") { @Sendable data, error in
                if let data { continuation.resume(returning: data) }
                else { continuation.resume(throwing: error ?? MacTransferError.invalid) }
            }
        }
        #expect(loaded == bytes)
        #expect(!String(decoding: bytes, as: UTF8.self).contains(song.title))
        guard case .tracks(let token) = value else { Issue.record("track handle"); return }
        #expect(throws: MacTransferError.self) { try store.take(token, scope: "account-b") }
        let selection = try store.take(token, scope: "account-a")
        let details = makeWorkspace().context.details
        #expect(try await selection.resolve(using: details) == [song])
        #expect(throws: MacTransferError.self) { try store.take(token, scope: "account-a") }
    }
    @Test func playlistEntryTransferIsOpaqueAndWorksForBothReorderAndQueueDrop() async throws {
        let entryTrack = Track(id: "t1", title: "Private Song", artistName: "Artist", playlistItemID: "secret-entry-42")
        let workspace = fixture()
        let transfer = workspace.dragPlaylistEntry(entryTrack, playlistID: "pl-1")
        let encoded = String(decoding: try JSONEncoder().encode(transfer), as: UTF8.self)
        #expect(!encoded.contains("secret-entry-42") && !encoded.contains("pl-1") && !encoded.contains("Private Song"))
        guard case .playlistEntry(let id) = transfer else { Issue.record("playlistEntry handle"); return }
        #expect(workspace.takePlaylistEntry(id, forPlaylist: "pl-other") == nil, "wrong playlist must not reorder")

        let reorder = workspace.dragPlaylistEntry(entryTrack, playlistID: "pl-1")
        guard case .playlistEntry(let reorderID) = reorder else { Issue.record("playlistEntry handle"); return }
        #expect(workspace.takePlaylistEntry(reorderID, forPlaylist: "pl-1") == "secret-entry-42")

        let queueDrop = workspace.dragPlaylistEntry(entryTrack, playlistID: "pl-1")
        #expect(workspace.dropIntoQueue([queueDrop], before: nil))
        #expect(await macEventually { workspace.player.queue.map(\.id) == ["t1"] })
    }
    @Test func expiredAndSignedOutDragSourcesCannotBeUsed() {
        var date = Date(timeIntervalSince1970: 0)
        var current = true
        let store = MacMusicTransferStore(now: { date })
        guard case .tracks(let expired) = store.register(.tracks([song]), scope: "a", isCurrent: { current }) else { return }
        date = date.addingTimeInterval(301)
        #expect(throws: MacTransferError.self) { try store.take(expired, scope: "a") }
        guard case .tracks(let stale) = store.register(.tracks([song]), scope: "a", isCurrent: { current }) else { return }
        current = false
        #expect(throws: MacTransferError.self) { try store.take(stale, scope: "a") }
    }
    @Test func insertingRepeatedSongsBeforeATargetPreservesTheCurrentOccurrence() async {
        let workspace = fixture()
        workspace.player.play([Track(id: "a", title: "A", artistName: "Artist"), Track(id: "b", title: "B", artistName: "Artist")])
        let ids = workspace.player.queueItems.map(\.id)
        let session = workspace.player.playSessionID
        let value = workspace.context.transferStore.register(.tracks([song, song]), scope: "account-a", isCurrent: { true })
        #expect(workspace.dropIntoQueue([value], before: ids[1]))
        #expect(await macEventually { workspace.player.queueItems.count == 4 })
        #expect(workspace.player.queue.map(\.id) == ["a", "duplicate", "duplicate", "b"])
        #expect(workspace.player.queueItems[0].id == ids[0] && workspace.player.queueItems[3].id == ids[1])
        #expect(workspace.player.playSessionID == session && workspace.player.currentIndex == 0)
    }
    @Test func foreignDropsDoNotEditTheQueue() async {
        let store = MacMusicTransferStore()
        let value = store.register(.tracks([song]), scope: "account-a", isCurrent: { true })
        let workspace = fixture(scope: "account-b", store: store)
        #expect(workspace.dropIntoQueue([value], before: nil))
        #expect(await macEventually { workspace.error != nil })
        #expect(workspace.player.queue.isEmpty)
    }
    @Test func playlistAdditionPreservesDuplicatesAndDoesNotReplacePlayback() async {
        let recorder = MacPlaylistRecorder()
        var context = fixture().context
        context.playlists = PlaylistEditor(playlists: { [] }, add: { p, tracks in await recorder.add(p.id, tracks) },
                                          create: { name, tracks in Playlist(id: "new", name: name, trackCount: tracks.count) },
                                          remove: { _, _ in }, move: { _, _, _ in }, rename: { _, _ in }, delete: { _ in })
        let workspace = MacWorkspace(context: context)
        let oldPlaylists = context.library.list(for: LibraryContent(kind: .playlists))
        let oldSongs = context.library.list(for: LibraryContent(kind: .tracks))
        workspace.player.play([song])
        let queue = workspace.player.queueItems
        let playlist = Playlist(id: "p", name: "Playlist")
        #expect(await workspace.addToPlaylist(.tracks([song, song]), playlist: playlist))
        #expect(await recorder.ids == ["duplicate", "duplicate"])
        #expect(await recorder.playlist == "p")
        #expect(workspace.player.queueItems == queue && workspace.playlistRevision == 1)
        #expect(context.library.list(for: LibraryContent(kind: .playlists)) !== oldPlaylists)
        #expect(context.library.list(for: LibraryContent(kind: .tracks)) === oldSongs)
    }
    @Test func logoutDuringSelectionLoadingPreventsPlaylistWrites() async {
        let gate = MacSongGate()
        let recorder = MacPlaylistRecorder()
        var current = true
        var context = fixture(current: { current }).context
        context.details = DetailsProvider(albumTracks: { _ in await gate.load() }, artistContent: { _ in ArtistContent() }, playlistTracks: { _ in [] })
        context.playlists = PlaylistEditor(playlists: { [] }, add: { p, tracks in await recorder.add(p.id, tracks) },
                                          create: { name, _ in Playlist(id: "new", name: name) },
                                          remove: { _, _ in }, move: { _, _, _ in }, rename: { _, _ in }, delete: { _ in })
        let workspace = MacWorkspace(context: context)
        let task = Task { await workspace.addToPlaylist(.collection(.album(Album(id: "a", title: "Album", artistName: "Artist"))), playlist: Playlist(id: "p", name: "Playlist")) }
        let deadline = ContinuousClock.now + .seconds(3)
        while !(await gate.waiting), ContinuousClock.now < deadline { await Task.yield() }
        #expect(await gate.waiting)
        current = false
        await gate.finish([song])
        #expect(await task.value == false)
        #expect(await recorder.ids.isEmpty)
        #expect(workspace.notice == nil && workspace.error == nil)
    }
    @Test func windowRestorationIsAccountScopedAndPreservesBrowsingWithoutStartingAudio() throws {
        let workspace = fixture()
        workspace.selection = .artists
        workspace.path = [.item(.artist(Artist(id: "artist", name: "Artist"))), .item(.album(Album(id: "album", title: "Album", artistName: "Artist")))]
        workspace.showsQueue = true
        workspace.sorts[.tracks] = LibrarySort(field: .duration, descending: true)
        let encoded = MacWindowState(workspace: workspace, showsSidebar: false).encoded()
        #expect(MacWindowState.decode(encoded, account: "account-b") == nil)
        #expect(MacWindowState.decode("corrupt", account: "account-a") == nil)
        let state = try #require(MacWindowState.decode(encoded, account: "account-a"))
        let restored = fixture()
        state.restore(to: restored)
        #expect(restored.selection == .artists && restored.path == workspace.path)
        #expect(restored.showsQueue && !state.showsSidebar && restored.sorts == workspace.sorts)
        #expect(restored.player.currentTrack == nil && !restored.player.isPlaying)
    }

    @Test func libraryCountToolbarItemIsSeparateFromRefresh() throws {
        let workspace = fixture()
        let rootView = NavigationSplitView {
            Text("Sidebar")
        } detail: {
            NavigationStack {
                MacLibraryView(content: LibraryContent(kind: .tracks), title: "Tracks", workspace: workspace)
            }
        }.ephyrioTheme()
        let host = NSHostingController(rootView: rootView)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 680),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = host
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }

        var items: [NSToolbarItem] = []
        for _ in 0..<20 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            items = window.toolbar?.items ?? []
            if items.contains(where: { $0.itemIdentifier == .space }) { break }
        }
        // Sort menu, count item, fixed spacer, and refresh button must not be merged into one asymmetric item.
        let systemPrefixes = ["NSToolbar", "com.apple.SwiftUI"]
        let customAndSpaces = items.filter { item in
            item.itemIdentifier == .space || !systemPrefixes.contains(where: { item.itemIdentifier.rawValue.hasPrefix($0) })
        }
        #expect(customAndSpaces.count == 4, "Expected Sort, Count, Spacer, Refresh; got \(items.map(\.itemIdentifier.rawValue))")
        if customAndSpaces.count == 4 {
            #expect(customAndSpaces[2].itemIdentifier == .space)
            #expect(customAndSpaces[1] !== customAndSpaces[3])
        }
    }
}

private actor MacPlaylistRecorder {
    var ids: [String] = []
    var playlist = ""
    func add(_ playlist: String, _ tracks: [Track]) { self.playlist = playlist; ids += tracks.map(\.id) }
}
private actor MacSongGate {
    private var continuation: CheckedContinuation<[Track], Never>?
    var waiting: Bool { continuation != nil }
    func load() async -> [Track] { await withCheckedContinuation { continuation = $0 } }
    func finish(_ tracks: [Track]) { continuation?.resume(returning: tracks); continuation = nil }
}
