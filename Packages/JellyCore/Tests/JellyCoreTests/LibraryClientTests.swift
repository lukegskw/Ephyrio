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
