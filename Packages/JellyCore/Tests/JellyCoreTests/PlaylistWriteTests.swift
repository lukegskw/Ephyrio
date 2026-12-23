import Foundation
import Testing
@testable import JellyCore

private let clientInfo = ClientInfo(deviceName: "Test", deviceId: "dev", version: "1")

private func library(_ host: String) -> LibraryClient {
    let session = UserSession(serverURL: URL(string: "https://\(host)")!, serverID: "s", userID: "user-1", userName: "lucas", accessToken: "tok")
    return LibraryClient(session: session, client: clientInfo, urlSession: MockURLProtocol.makeSession())
}

private func params(_ url: URL?) -> [String: String] {
    Dictionary(uniqueKeysWithValues: (URLComponents(url: url!, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
}

@Suite struct PlaylistWriteTests {
    @Test func addingSongsPostsTheirIdsToThePlaylist() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "pl-add.test") { request in recorder.record(request); return (httpResponse(request.url, status: 204), Data()) }
        try await library("pl-add.test").addToPlaylist(playlistID: "pl 1", trackIDs: ["a", "b", ""])

        let request = try #require(recorder.recorded.first)
        #expect(request.method == "POST")
        #expect(request.url?.path == "/Playlists/pl%201/Items" || request.url?.path == "/Playlists/pl 1/Items")
        #expect(params(request.url)["ids"] == "a,b", "empty ids are dropped")
        #expect(params(request.url)["userId"] == "user-1")
    }

    @Test func aLongListIsSentInChunks() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "pl-chunks.test") { request in recorder.record(request); return (httpResponse(request.url, status: 204), Data()) }
        try await library("pl-chunks.test").addToPlaylist(playlistID: "p", trackIDs: (0..<230).map { "t\($0)" })
        let sent = recorder.recorded.map { params($0.url)["ids"]?.split(separator: ",").count ?? 0 }
        #expect(sent == [100, 100, 30])
    }

    @Test func addingNothingAsksNobody() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "pl-none.test") { request in recorder.record(request); return (httpResponse(request.url, status: 204), Data()) }
        try await library("pl-none.test").addToPlaylist(playlistID: "p", trackIDs: [])
        #expect(recorder.recorded.isEmpty)
    }

    @Test func aFailureIsReportedNotSwallowed() async {
        MockURLProtocol.register(host: "pl-fail.test") { request in (httpResponse(request.url, status: 403), Data()) }
        await #expect(throws: LibraryError.httpStatus(403)) { try await library("pl-fail.test").addToPlaylist(playlistID: "p", trackIDs: ["a"]) }
    }

    @Test func creatingAPlaylistSendsNameSongsAndMediaType() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "pl-new.test") { request in
            recorder.record(request)
            return (httpResponse(request.url), Data(#"{"Id":"new-1"}"#.utf8))
        }
        let made = try await library("pl-new.test").createPlaylist(name: "  Road trip ", trackIDs: ["a", "b"])

        #expect(made.id == "new-1" && made.name == "Road trip" && made.trackCount == 2)
        let request = try #require(recorder.recorded.first)
        #expect(request.method == "POST" && request.url?.path == "/Playlists")
        let body = request.body
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["Name"] as? String == "Road trip")
        #expect(json["Ids"] as? [String] == ["a", "b"])
        #expect(json["UserId"] as? String == "user-1")
        #expect(json["MediaType"] as? String == "Audio")
    }

    @Test func aBlankNameOrAnAnswerWithoutAnIdIsRefused() async {
        MockURLProtocol.register(host: "pl-bad.test") { request in (httpResponse(request.url), Data("{}".utf8)) }
        await #expect(throws: LibraryError.invalidResponse) { try await library("pl-bad.test").createPlaylist(name: "   ", trackIDs: []) }
        await #expect(throws: LibraryError.invalidResponse) { try await library("pl-bad.test").createPlaylist(name: "Mix", trackIDs: []) }
    }

    @Test func removingSongsDeletesEntryIdsFromPlaylist() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "pl-remove.test") { request in
            recorder.record(request)
            return (httpResponse(request.url, status: 204), Data())
        }
        try await library("pl-remove.test").removeFromPlaylist(playlistID: "pl 1", entryIDs: ["e1", "", "e2"])

        let request = try #require(recorder.recorded.first)
        #expect(request.method == "DELETE")
        #expect(request.url?.path == "/Playlists/pl%201/Items" || request.url?.path == "/Playlists/pl 1/Items")
        #expect(params(request.url)["entryIds"] == "e1,e2", "empty entry ids are dropped")
    }

    @Test func removingManyEntriesIsChunkedAndEmptySelectionsAskNobody() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "pl-remove-chunks.test") { request in
            recorder.record(request)
            return (httpResponse(request.url, status: 204), Data())
        }
        try await library("pl-remove-chunks.test").removeFromPlaylist(playlistID: "p", entryIDs: (0..<230).map { "e\($0)" })
        let sent = recorder.recorded.map { params($0.url)["entryIds"]?.split(separator: ",").count ?? 0 }
        #expect(sent == [100, 100, 30])

        let emptyRecorder = FullRequestRecorder()
        MockURLProtocol.register(host: "pl-remove-none.test") { request in
            emptyRecorder.record(request)
            return (httpResponse(request.url, status: 204), Data())
        }
        try await library("pl-remove-none.test").removeFromPlaylist(playlistID: "p", entryIDs: ["", ""])
        #expect(emptyRecorder.recorded.isEmpty)

        MockURLProtocol.register(host: "pl-remove-fail.test") { request in (httpResponse(request.url, status: 403), Data()) }
        await #expect(throws: LibraryError.httpStatus(403)) {
            try await library("pl-remove-fail.test").removeFromPlaylist(playlistID: "p", entryIDs: ["e"])
        }
        await #expect(throws: LibraryError.invalidResponse) {
            try await library("pl-remove-fail.test").removeFromPlaylist(playlistID: "", entryIDs: ["e"])
        }
    }

    @Test func movingPlaylistItemPostsMoveEndpoint() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "pl-move.test") { request in
            recorder.record(request)
            return (httpResponse(request.url, status: 204), Data())
        }
        try await library("pl-move.test").movePlaylistItem(playlistID: "pl 1", entryID: "entry/1", toIndex: 2)

        let request = try #require(recorder.recorded.first)
        #expect(request.method == "POST")
        #expect(request.url?.path == "/Playlists/pl%201/Items/entry%2F1/Move/2"
                || request.url?.path == "/Playlists/pl 1/Items/entry/1/Move/2")

        await #expect(throws: LibraryError.invalidResponse) {
            try await library("pl-move.test").movePlaylistItem(playlistID: "", entryID: "e", toIndex: 0)
        }
        await #expect(throws: LibraryError.invalidResponse) {
            try await library("pl-move.test").movePlaylistItem(playlistID: "p", entryID: "", toIndex: 0)
        }
        await #expect(throws: LibraryError.invalidResponse) {
            try await library("pl-move.test").movePlaylistItem(playlistID: "p", entryID: "e", toIndex: -1)
        }
        #expect(recorder.recorded.count == 1, "invalid arguments never reach the server")

        MockURLProtocol.register(host: "pl-move-fail.test") { request in (httpResponse(request.url, status: 500), Data()) }
        await #expect(throws: LibraryError.httpStatus(500)) {
            try await library("pl-move-fail.test").movePlaylistItem(playlistID: "p", entryID: "e", toIndex: 0)
        }
    }

    @Test func renamingPlaylistPostsOnlyName() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "pl-rename.test") { request in
            recorder.record(request)
            return (httpResponse(request.url, status: 204), Data())
        }
        try await library("pl-rename.test").renamePlaylist(playlistID: "pl 1", name: "  Road trip  ")

        let request = try #require(recorder.recorded.first)
        #expect(request.method == "POST")
        #expect(request.url?.path == "/Playlists/pl%201" || request.url?.path == "/Playlists/pl 1")
        let json = try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
        #expect(Set(json.keys) == ["Name"], "only the name is sent so items and permissions stay intact")
        #expect(json["Name"] as? String == "Road trip")

        await #expect(throws: LibraryError.invalidResponse) {
            try await library("pl-rename.test").renamePlaylist(playlistID: "p", name: "   ")
        }
        await #expect(throws: LibraryError.invalidResponse) {
            try await library("pl-rename.test").renamePlaylist(playlistID: "", name: "Name")
        }
        #expect(recorder.recorded.count == 1, "blank names and empty ids never reach the server")

        MockURLProtocol.register(host: "pl-rename-fail.test") { request in (httpResponse(request.url, status: 503), Data()) }
        await #expect(throws: LibraryError.httpStatus(503)) {
            try await library("pl-rename-fail.test").renamePlaylist(playlistID: "p", name: "Name")
        }
    }

    @Test func deletingPlaylistDeletesItem() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "pl-delete.test") { request in
            recorder.record(request)
            return (httpResponse(request.url, status: 204), Data())
        }
        try await library("pl-delete.test").deletePlaylist(playlistID: "pl 1")

        let request = try #require(recorder.recorded.first)
        #expect(request.method == "DELETE")
        #expect(request.url?.path == "/Items/pl%201" || request.url?.path == "/Items/pl 1")

        await #expect(throws: LibraryError.invalidResponse) {
            try await library("pl-delete.test").deletePlaylist(playlistID: "")
        }
        #expect(recorder.recorded.count == 1)

        MockURLProtocol.register(host: "pl-delete-fail.test") { request in (httpResponse(request.url, status: 404), Data()) }
        await #expect(throws: LibraryError.httpStatus(404)) {
            try await library("pl-delete-fail.test").deletePlaylist(playlistID: "p")
        }
    }

    @Test func playlistTracksPreservesPlaylistItemID() async throws {
        let items = #"""
        {"Items":[
          {"Id":"t1","Name":"Song","Type":"Audio","PlaylistItemId":"entry-a"},
          {"Id":"t1","Name":"Song","Type":"Audio","PlaylistItemId":"entry-b"}
        ],"TotalRecordCount":2}
        """#
        MockURLProtocol.register(host: "pl-items.test") { request in
            (httpResponse(request.url), Data(items.utf8))
        }

        let tracks = try await library("pl-items.test").playlistTracks(playlistID: "pl-1")

        #expect(tracks.count == 2, "duplicate songs stay two entries")
        #expect(tracks.map(\.id) == ["t1", "t1"])
        #expect(tracks.map(\.playlistItemID) == ["entry-a", "entry-b"])
    }

    @Test func playlistWritesInvalidateCachedPlaylistData() async throws {
        let page = #"""
        {"Items":[{"Id":"t1","Name":"Song","Type":"Audio","PlaylistItemId":"entry-a"}],"TotalRecordCount":1}
        """#
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "pl-cache.test") { request in
            recorder.record(request)
            if request.httpMethod == "GET" {
                return (httpResponse(request.url), Data(page.utf8))
            }
            return (httpResponse(request.url, status: 204), Data())
        }
        let repository = LibraryRepository(scope: "playlist-writes",
                                           store: Task { try LibraryCacheStore.open(inMemory: true) })
        let cached = library("pl-cache.test").cached(using: repository)

        func cachedGets() -> Int { recorder.recorded.filter { $0.method == "GET" }.count }
        func checkInvalidates(_ name: String, _ operation: () async throws -> Void) async throws {
            _ = try await cached.playlistTracks(playlistID: "pl-1")
            let afterWarm = cachedGets()
            let cachedTracks = try await cached.playlistTracks(playlistID: "pl-1")
            #expect(cachedTracks.map(\.id) == ["t1"], "\(name): warm cache still serves the playlist")
            #expect(cachedGets() == afterWarm, "\(name): a second read before the write must come from cache")
            try await operation()
            _ = try await cached.playlistTracks(playlistID: "pl-1")
            #expect(cachedGets() == afterWarm + 1, "\(name): the write must invalidate cached playlist data")
        }

        try await checkInvalidates("remove") {
            try await cached.removeFromPlaylist(playlistID: "pl-1", entryIDs: ["entry-a"])
        }
        try await checkInvalidates("move") {
            try await cached.movePlaylistItem(playlistID: "pl-1", entryID: "entry-a", toIndex: 0)
        }
        try await checkInvalidates("rename") {
            try await cached.renamePlaylist(playlistID: "pl-1", name: "Renamed")
        }
        try await checkInvalidates("delete") {
            try await cached.deletePlaylist(playlistID: "pl-1")
        }
    }
}

@MainActor @Suite struct FavoriteStoreTests {
    @Test func theLastChangeWinsOverWhatTheScreenWasBuiltWith() {
        let store = FavoriteStore()
        #expect(store.isFavorite("a", fallback: false) == false)
        #expect(store.isFavorite("a", fallback: true) == true, "nothing changed here: trust the item")
        store.record("a", isFavorite: true)
        #expect(store.isFavorite("a", fallback: false) == true)
        store.record("a", isFavorite: false)
        #expect(store.isFavorite("a", fallback: true) == false)
        store.clear()
        #expect(store.isFavorite("a", fallback: true) == true, "signing out forgets every change")
    }
}

@Suite struct TrackNavigationTests {
    @Test func goToAlbumAndArtistCarryTheirOwnPictures() throws {
        let track = Track(id: "t", title: "Song", artistName: "A & B",
                          artists: [EntityRef(id: "ar1", name: "A"), EntityRef(id: "ar2", name: "B")],
                          albumArtistName: "A", album: EntityRef(id: "al1", name: "Album"), image: ImageRef(itemID: "t-own"))
        let album = try #require(track.albumForNavigation)
        #expect(album.id == "al1" && album.title == "Album" && album.artistName == "A")
        #expect(album.image?.itemID == "al1", "the album's cover, not the song's own picture")
        #expect(track.artistsForNavigation.map(\.id) == ["ar1", "ar2"])
        #expect(track.artistsForNavigation.allSatisfy { $0.image?.itemID == $0.id }, "an artist found through a song must still show a picture")
    }

    @Test func aSongWithoutReferencesOffersNothing() {
        let track = Track(id: "t", title: "Song", artistName: "Nobody")
        #expect(track.albumForNavigation == nil)
        #expect(track.artistsForNavigation.isEmpty)
    }
}
