import Foundation
import Testing
@testable import JellyCore

private let homeClient = ClientInfo(deviceName: "Fixture", deviceId: "home-device", version: "1")

private func fixture(_ name: String) throws -> Data {
    try Data(contentsOf: #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")))
}

private func library(_ host: String) -> LibraryClient {
    LibraryClient(session: UserSession(serverURL: URL(string: "https://\(host)/jellyfin")!, serverID: "s",
                                      userID: "listener", userName: "Fixture", accessToken: "fixture-token"),
                  client: homeClient, urlSession: MockURLProtocol.makeSession())
}

private func query(_ request: FullRequestRecorder.Entry) -> [String: String] {
    Dictionary(uniqueKeysWithValues: (URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? [])
        .map { ($0.name, $0.value ?? "") })
}

@Suite struct HomeLibraryTests {
    @Test func recentSongsRequestListeningHistoryAndSkipDuplicatesAndOtherTypes() async throws {
        let recorder = FullRequestRecorder()
        let data = try fixture("home-items")
        MockURLProtocol.register(host: "home-recent.test") { request in recorder.record(request); return (httpResponse(request.url), data) }
        let tracks = try await library("home-recent.test").recentlyPlayed(limit: 8)
        #expect(tracks.map(\.id) == ["low", "glass-song", "field", "no-artist-id"])
        let sent = try #require(recorder.recorded.first)
        let q = query(sent)
        #expect(sent.url?.path == "/jellyfin/Items")
        #expect(sent.headers["Authorization"] == homeClient.authorizationHeader(token: "fixture-token"))
        #expect(q["UserId"] == "listener" && q["IncludeItemTypes"] == "Audio")
        #expect(q["SortBy"] == "DatePlayed" && q["SortOrder"] == "Descending" && q["IsPlayed"] == "true")
        #expect(q["Recursive"] == "true" && q["EnableUserData"] == "true" && q["EnableImages"] == "true")
        #expect(q["Limit"] == "50")
    }

    @Test func recentSongsKeepOnlyTheLatestPlayedTrackPerAlbum() async throws {
        let items: [[String: Any]] = [
            ["Id": "a3", "Name": "Track 3", "Type": "Audio", "AlbumId": "album-a", "Album": "Album A"],
            ["Id": "a2", "Name": "Track 2", "Type": "Audio", "AlbumId": "album-a", "Album": "Album A"],
            ["Id": "b2", "Name": "B Track 2", "Type": "Audio", "AlbumId": "album-b", "Album": "Album B"],
            ["Id": "single-1", "Name": "Single 1", "Type": "Audio"],
            ["Id": "a1", "Name": "Track 1", "Type": "Audio", "AlbumId": "album-a", "Album": "Album A"],
            ["Id": "b1", "Name": "B Track 1", "Type": "Audio", "AlbumId": "album-b", "Album": "Album B"],
            ["Id": "c1", "Name": "C Track 1", "Type": "Audio", "AlbumId": "album-c", "Album": "Album C"]
        ]
        let data = try JSONSerialization.data(withJSONObject: ["Items": items, "TotalRecordCount": items.count])
        MockURLProtocol.register(host: "home-recent-albums.test") { request in (httpResponse(request.url), data) }
        let tracks = try await library("home-recent-albums.test").recentlyPlayed(limit: 4)
        #expect(tracks.map(\.id) == ["a3", "b2", "single-1", "c1"])
    }

    @Test func latestAlbumsUseTheArrayEndpointWithoutAnUnplayedFilter() async throws {
        let recorder = FullRequestRecorder()
        let data = try fixture("home-latest")
        MockURLProtocol.register(host: "home-latest.test") { request in recorder.record(request); return (httpResponse(request.url), data) }
        let albums = try await library("home-latest.test").recentlyAddedAlbums(limit: 999)
        #expect(albums.map(\.id) == ["glass", "ember"])
        let sent = try #require(recorder.recorded.first)
        let q = query(sent)
        #expect(sent.url?.path == "/jellyfin/Items/Latest")
        #expect(q["IncludeItemTypes"] == "MusicAlbum" && q["GroupItems"] == "false" && q["Limit"] == "50")
        #expect(q["IsPlayed"] == nil, "already listened-to new albums still belong in recently added")
    }

    @Test func favoritesIncludeSongsAlbumsAndArtistsWhileRandomOnlyReturnsAlbums() async throws {
        let recorder = FullRequestRecorder()
        let data = try fixture("home-items")
        MockURLProtocol.register(host: "home-favorites.test") { request in recorder.record(request); return (httpResponse(request.url), data) }
        let client = library("home-favorites.test")
        let favorites = try await client.favoriteMusic(limit: 0)
        #expect(favorites.map(\.id) == ["track-low", "track-glass-song", "track-field", "track-no-artist-id", "album-glass", "artist-nova"])
        let albums = try await client.randomAlbums()
        #expect(albums.map(\.id) == ["glass"])
        let q = query(try #require(recorder.recorded.first))
        #expect(q["IncludeItemTypes"] == "Audio,MusicAlbum,MusicArtist" && q["IsFavorite"] == "true" && q["Limit"] == "1")
        let random = query(try #require(recorder.recorded.last))
        #expect(random["IncludeItemTypes"] == "MusicAlbum" && random["SortBy"] == "Random")
    }

    @Test func artistSeedsSumPlayCountsAndIgnoreDuplicateSongsAndNamesWithoutIds() async throws {
        let recorder = FullRequestRecorder()
        let data = try fixture("home-items")
        MockURLProtocol.register(host: "home-artists.test") { request in recorder.record(request); return (httpResponse(request.url), data) }
        let artists = try await library("home-artists.test").frequentArtists(limit: 2)
        #expect(artists.map(\.id) == ["nova", "mira"], "13 plays beats 10; the collaborator has 5, not 1005")
        #expect(artists.first?.image?.itemID == "nova")
        let q = query(try #require(recorder.recorded.first))
        #expect(q["SortBy"] == "PlayCount" && q["SortOrder"] == "Descending" && q["IsPlayed"] == "true")
        #expect(q["Limit"] == "200")
    }

    @Test func instantMixIsScopedToTheUserAndEscapesIds() async throws {
        let recorder = FullRequestRecorder()
        let data = try fixture("home-items")
        MockURLProtocol.register(host: "home-mix.test") { request in recorder.record(request); return (httpResponse(request.url), data) }
        let tracks = try await library("home-mix.test").instantMix(itemID: "artist/a+b", limit: 500)
        #expect(tracks.first?.id == "low")
        let sent = try #require(recorder.recorded.first)
        #expect(sent.url?.absoluteString.contains("/Items/artist%2Fa%2Bb/InstantMix?") == true)
        #expect(query(sent)["UserId"] == "listener" && query(sent)["Limit"] == "200")
        await #expect(throws: LibraryError.invalidResponse) { try await library("home-mix.test").instantMix(itemID: "") }
    }

    @Test func albumPlaybackReadsEveryPageAndKeepsServerDiscAndTrackOrder() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "home-album.test") { request in
            recorder.record(request)
            let q = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let offset = q.first { $0.name == "StartIndex" }?.value
            let items = offset == "0"
                ? #"[{"Id":"disc1","Name":"First disc","Type":"Audio"},{"Id":"other","Name":"Ignore","Type":"Movie"}]"#
                : #"[{"Id":"disc2","Name":"Second disc","Type":"Audio"}]"#
            return (httpResponse(request.url), Data("{\"Items\":\(items),\"TotalRecordCount\":3}".utf8))
        }
        let tracks = try await library("home-album.test").albumTracks(albumID: "album+a/b")
        #expect(tracks.map(\.id) == ["disc1", "disc2"])
        #expect(recorder.recorded.map { query($0)["StartIndex"] } == ["0", "2"])
        let q = query(try #require(recorder.recorded.first))
        #expect(q["ParentId"] == "album+a/b" && q["SortBy"] == "ParentIndexNumber,IndexNumber,SortName")
        #expect(q["SortOrder"] == "Ascending" && q["IncludeItemTypes"] == "Audio")
    }

    @Test func anAlbumEndpointThatIgnoresOffsetsCannotLoopForever() async {
        MockURLProtocol.register(host: "home-loop.test") { request in
            (httpResponse(request.url), Data(#"{"Items":[{"Id":"same","Name":"Same","Type":"Audio"}],"TotalRecordCount":100}"#.utf8))
        }
        await #expect(throws: LibraryError.invalidResponse) { try await library("home-loop.test").albumTracks(albumID: "album") }
        await #expect(throws: LibraryError.invalidResponse) { try await library("home-loop.test").albumTracks(albumID: "") }
    }

    @Test func homeDistinguishesFailedShelvesFromSuccessfulEmptyShelves() async throws {
        let items = try fixture("home-items")
        MockURLProtocol.register(host: "home-partial.test") { request in
            if request.url?.path.hasSuffix("/Latest") == true { return (httpResponse(request.url, status: 500), Data()) }
            let q = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if q.contains(where: { $0.name == "IsFavorite" }) {
                return (httpResponse(request.url), Data(#"{"Items":[],"TotalRecordCount":0}"#.utf8))
            }
            return (httpResponse(request.url), items)
        }
        let result = try await library("home-partial.test").home()
        #expect(result.failedSections == [.recentlyAdded])
        #expect(result.snapshot.favorites.isEmpty)
        #expect(!result.snapshot.recentlyPlayed.isEmpty && !result.snapshot.randomAlbums.isEmpty && !result.snapshot.artists.isEmpty)
    }

    @Test func theMixShelfNeverRepeatsTheArtistsShelf() async throws {
        let items = try fixture("home-items")
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "home-mixes.test") { request in
            recorder.record(request)
            if request.url?.path.hasSuffix("/Artists/AlbumArtists") == true {
                // The server's random pick includes two of the most played artists and two others.
                let json = #"{"Items":[{"Id":"nova","Name":"Nova","Type":"MusicArtist"},{"Id":"okaro","Name":"Okaro","Type":"MusicArtist"},{"Id":"mira","Name":"Mira","Type":"MusicArtist"},{"Id":"zed","Name":"Zed","Type":"MusicArtist"}],"TotalRecordCount":4}"#
                return (httpResponse(request.url), Data(json.utf8))
            }
            return (httpResponse(request.url), items)
        }
        let snapshot = try await library("home-mixes.test").home().snapshot

        #expect(snapshot.artists.map(\.id).contains("nova") && snapshot.artists.map(\.id).contains("mira"), "the most played artists")
        #expect(snapshot.mixes.map(\.id) == ["okaro", "zed"], "mixes start from other artists")
        #expect(Set(snapshot.artists.map(\.id)).isDisjoint(with: snapshot.mixes.map(\.id)), "the two shelves must not repeat")
        let random = recorder.recorded.map { query($0) }.first { $0["SortBy"] == "Random" && $0["IncludeItemTypes"] == nil }
        #expect(random != nil, "the mix artists are a random pick of the library's album artists")
    }

    @Test func aFailingRandomPickOnlyEmptiesTheMixShelf() async throws {
        let items = try fixture("home-items")
        MockURLProtocol.register(host: "home-mixfail.test") { request in
            if request.url?.path.hasSuffix("/Latest") == true { return (httpResponse(request.url), Data("[]".utf8)) }
            if request.url?.path.hasSuffix("/Artists/AlbumArtists") == true { return (httpResponse(request.url, status: 500), Data()) }
            return (httpResponse(request.url), items)
        }
        let result = try await library("home-mixfail.test").home()
        #expect(result.failedSections == [.mixes])
        #expect(result.snapshot.mixes.isEmpty && !result.snapshot.artists.isEmpty)
    }

    @Test func badResponsesAndRejectedTokensAreStillErrorsForIndividualQueries() async {
        MockURLProtocol.register(host: "home-bad.test") { request in (httpResponse(request.url), Data("{}".utf8)) }
        MockURLProtocol.register(host: "home-unauthorized.test") { request in (httpResponse(request.url, status: 401), Data()) }
        await #expect(throws: LibraryError.invalidResponse) { try await library("home-bad.test").recentlyAddedAlbums() }
        await #expect(throws: LibraryError.unauthorized) { try await library("home-unauthorized.test").favoriteMusic() }
        await #expect(throws: LibraryError.unauthorized) { try await library("home-unauthorized.test").instantMix(itemID: "artist") }
    }

    @Test @MainActor func aCancelledHomeRequestMustNotBecomeAnEmptyOrFailedFeed() async {
        MockURLProtocol.register(host: "home-cancel.test") { request in
            (httpResponse(request.url), Data(#"{"Items":[]}"#.utf8))
        }
        let request = Task { try await library("home-cancel.test").home() }
        request.cancel()
        await #expect(throws: CancellationError.self) { try await request.value }
    }
}
