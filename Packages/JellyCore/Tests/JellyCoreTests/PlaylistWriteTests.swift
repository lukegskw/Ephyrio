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
