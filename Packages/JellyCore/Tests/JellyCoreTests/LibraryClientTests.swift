import Foundation
import Testing
@testable import JellyCore

private let client = ClientInfo(deviceName: "Test", deviceId: "dev-1", version: "1")

private func session(_ host: String) -> UserSession {
    UserSession(serverURL: URL(string: "https://\(host)/jellyfin")!, serverID: "s", userID: "user-1", userName: "lucas", accessToken: "tok")
}

private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

@Suite struct LibraryClientTests {
    private func library(_ host: String) -> LibraryClient {
        LibraryClient(session: session(host), client: client, urlSession: MockURLProtocol.makeSession())
    }

    @Test func randomTracksAsksForShuffledAudioAsTheSignedInUser() async throws {
        let recorder = FullRequestRecorder()
        let body = try fixture("items-mixed")
        MockURLProtocol.register(host: "lib-ok.test") { request in
            recorder.record(request)
            return (httpResponse(request.url), body)
        }

        let tracks = try await library("lib-ok.test").randomTracks(limit: 5)

        let sent = try #require(recorder.recorded.first)
        #expect(sent.method == "GET" || sent.method == nil)
        #expect(sent.url?.path == "/jellyfin/Items", "keeps the server's sub-path")
        let items = Dictionary(uniqueKeysWithValues: (URLComponents(url: try #require(sent.url), resolvingAgainstBaseURL: false)?.queryItems ?? [])
            .map { ($0.name, $0.value ?? "") })
        #expect(items["IncludeItemTypes"] == "Audio")
        #expect(items["SortBy"] == "Random")
        #expect(items["Recursive"] == "true")
        #expect(items["Limit"] == "5")
        #expect(items["UserId"] == "user-1")
        #expect(sent.headers["Authorization"] == client.authorizationHeader(token: "tok"))
        #expect(tracks.map(\.id) == ["trk-0001", "trk-0005"], "the movie and the nameless items are skipped")
    }

    @Test func aLimitBelowOneIsRaisedToOne() async throws {
        let recorder = FullRequestRecorder()
        let body = try fixture("items-mixed")
        MockURLProtocol.register(host: "lib-limit.test") { request in recorder.record(request); return (httpResponse(request.url), body) }
        _ = try await library("lib-limit.test").randomTracks(limit: 0)
        #expect(recorder.recorded.first?.url?.query?.contains("Limit=1") == true)
    }

    @Test func anEmptyLibraryGivesAnEmptyList() async throws {
        MockURLProtocol.register(host: "lib-empty.test") { request in
            (httpResponse(request.url), Data(#"{"Items":[],"TotalRecordCount":0,"StartIndex":0}"#.utf8))
        }
        #expect(try await library("lib-empty.test").randomTracks().isEmpty)
    }

    @Test func rejectedTokenIsReportedAsUnauthorized() async {
        MockURLProtocol.register(host: "lib-401.test") { request in (httpResponse(request.url, status: 401), Data()) }
        await #expect(throws: LibraryError.unauthorized) { try await library("lib-401.test").randomTracks() }
    }

    @Test func otherStatusesUnreachableAndGarbageAreReported() async {
        MockURLProtocol.register(host: "lib-500.test") { request in (httpResponse(request.url, status: 500), Data()) }
        MockURLProtocol.register(host: "lib-down.test") { _ in throw URLError(.notConnectedToInternet) }
        MockURLProtocol.register(host: "lib-junk.test") { request in (httpResponse(request.url), Data("<html/>".utf8)) }

        await #expect(throws: LibraryError.httpStatus(500)) { try await library("lib-500.test").randomTracks() }
        await #expect(throws: LibraryError.unreachable(.notConnectedToInternet)) { try await library("lib-down.test").randomTracks() }
        await #expect(throws: LibraryError.invalidResponse) { try await library("lib-junk.test").randomTracks() }
    }
}

@Suite struct FavoriteTests {
    @Test func favoriteReadbackMustMatchEvenWhenTheWriteEchoClaimsSuccess() async {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "fav-readback.test") { request in
            recorder.record(request)
            return (httpResponse(request.url), Data((request.httpMethod == "GET" ? #"{"IsFavorite":false}"# : #"{"IsFavorite":true}"#).utf8))
        }
        await #expect(throws: LibraryError.invalidResponse) { try await library("fav-readback.test").setFavorite(trackID: "song", isFavorite: true) }
        #expect(recorder.recorded.map(\.method) == ["POST", "GET"])
    }
    @Test func aSuccessStatusWithoutTheRequestedFavoriteStateMustNotBePublishedAsSuccess() async {
        MockURLProtocol.register(host: "fav-not-saved.test") { request in
            (httpResponse(request.url), Data(#"{"IsFavorite":false}"#.utf8))
        }
        await #expect(throws: LibraryError.invalidResponse) {
            try await library("fav-not-saved.test").setFavorite(trackID: "song", isFavorite: true)
        }
    }
    private func library(_ host: String) -> LibraryClient {
        LibraryClient(session: session(host), client: client, urlSession: MockURLProtocol.makeSession())
    }

    @Test func favoritingPostsAndUnfavoritingDeletes() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "fav-ok.test") { request in
            recorder.record(request)
            let lastWrite = recorder.recorded.last { $0.method != "GET" }
            return (httpResponse(request.url), Data((lastWrite?.method == "POST" ? #"{"IsFavorite":true}"# : #"{"IsFavorite":false}"#).utf8))
        }
        let library = library("fav-ok.test")

        try await library.setFavorite(trackID: "abc", isFavorite: true)
        try await library.setFavorite(trackID: "abc", isFavorite: false)

        let sent = recorder.recorded
        #expect(sent.map(\.method) == ["POST", "GET", "DELETE", "GET"])
        #expect(sent.filter { $0.method != "GET" }.allSatisfy { $0.url?.absoluteString == "https://fav-ok.test/jellyfin/UserFavoriteItems/abc?userId=user-1" })
        #expect(sent.filter { $0.method == "GET" }.allSatisfy { $0.url?.absoluteString == "https://fav-ok.test/jellyfin/UserItems/abc/UserData?userId=user-1" })
        #expect(sent.allSatisfy { $0.headers["Authorization"] == client.authorizationHeader(token: "tok") })
    }

    @Test func aSlashInTheIdCannotChangeThePath() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "fav-slash.test") { request in recorder.record(request); return (httpResponse(request.url), Data(#"{"IsFavorite":true}"#.utf8)) }
        try await library("fav-slash.test").setFavorite(trackID: "a/b", isFavorite: true)
        #expect(recorder.recorded.first?.url?.absoluteString.contains("/UserFavoriteItems/a%2Fb?") == true)
    }

    @Test func failuresAreReportedAndEmptyIdsRejected() async {
        MockURLProtocol.register(host: "fav-401.test") { request in (httpResponse(request.url, status: 401), Data()) }
        MockURLProtocol.register(host: "fav-404.test") { request in (httpResponse(request.url, status: 404), Data()) }
        MockURLProtocol.register(host: "fav-down.test") { _ in throw URLError(.timedOut) }

        await #expect(throws: LibraryError.unauthorized) { try await library("fav-401.test").setFavorite(trackID: "a", isFavorite: true) }
        await #expect(throws: LibraryError.httpStatus(404)) { try await library("fav-404.test").setFavorite(trackID: "a", isFavorite: true) }
        await #expect(throws: LibraryError.unreachable(.timedOut)) { try await library("fav-down.test").setFavorite(trackID: "a", isFavorite: true) }
        await #expect(throws: LibraryError.invalidResponse) { try await library("fav-down.test").setFavorite(trackID: "", isFavorite: true) }
    }
}

@Suite struct ImageURLAndArtworkTests {
    private let image = ImageRef(itemID: "alb-1", tag: "tag-9", blurHash: nil)

    @Test func buildsThePrimaryImageURLWithoutAnyToken() throws {
        let url = try #require(ImageURLBuilder(serverURL: URL(string: "https://music.test/jellyfin/")!).url(for: image, width: 300, quality: 80))
        #expect(url.absoluteString == "https://music.test/jellyfin/Items/alb-1/Images/Primary?fillWidth=300&quality=80&tag=tag-9")
        #expect(!url.absoluteString.lowercased().contains("apikey"))
        #expect(!url.absoluteString.lowercased().contains("api_key"))
    }

    @Test func omitsTheTagWhenThereIsNoneAndClampsTheNumbers() throws {
        let url = try #require(ImageURLBuilder(serverURL: URL(string: "http://nas.local:8096")!)
            .url(for: ImageRef(itemID: "x", tag: nil, blurHash: nil), width: 0, quality: 500))
        #expect(url.absoluteString == "http://nas.local:8096/Items/x/Images/Primary?fillWidth=1&quality=100")
    }

    @Test func anItemIdCannotAddPathSegmentsAndEmptyIdsGiveNoURL() throws {
        let builder = ImageURLBuilder(serverURL: URL(string: "https://music.test")!)
        #expect(try #require(builder.url(for: ImageRef(itemID: "a/b", tag: nil, blurHash: nil))).absoluteString.contains("/Items/a%2Fb/Images"))
        #expect(builder.url(for: ImageRef(itemID: "", tag: nil, blurHash: nil)) == nil)
    }

    private func loader(_ host: String) -> ArtworkLoader {
        ArtworkLoader(session: session(host), client: client, urlSession: MockURLProtocol.makeSession())
    }
    private func imageResponse(_ url: URL?, type: String, status: Int = 200) -> HTTPURLResponse {
        HTTPURLResponse(url: url ?? URL(string: "https://x.test")!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": type])!
    }

    @Test func loadsImageBytesAuthenticatingWithTheHeader() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "art-ok.test") { request in
            recorder.record(request)
            return (imageResponse(request.url, type: "image/jpeg"), Data([1, 2, 3]))
        }
        let data = await loader("art-ok.test").data(for: image, width: 400)
        #expect(data == Data([1, 2, 3]))
        let sent = try #require(recorder.recorded.first)
        #expect(sent.headers["Authorization"] == client.authorizationHeader(token: "tok"))
        #expect(sent.url?.absoluteString == "https://art-ok.test/jellyfin/Items/alb-1/Images/Primary?fillWidth=400&quality=90&tag=tag-9")
    }

    @Test func failuresHtmlAndEmptyBodiesGiveNil() async {
        MockURLProtocol.register(host: "art-404.test") { request in (imageResponse(request.url, type: "image/jpeg", status: 404), Data([1])) }
        MockURLProtocol.register(host: "art-html.test") { request in (imageResponse(request.url, type: "text/html"), Data("<html/>".utf8)) }
        MockURLProtocol.register(host: "art-empty.test") { request in (imageResponse(request.url, type: "image/png"), Data()) }
        MockURLProtocol.register(host: "art-down.test") { _ in throw URLError(.notConnectedToInternet) }

        #expect(await loader("art-404.test").data(for: image) == nil)
        #expect(await loader("art-html.test").data(for: image) == nil)
        #expect(await loader("art-empty.test").data(for: image) == nil)
        #expect(await loader("art-down.test").data(for: image) == nil)
    }
}
