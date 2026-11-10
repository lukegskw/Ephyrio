import Foundation
import Testing
@testable import JellyCore

private let publicInfoJSON = Data("""
{"LocalAddress":"http://192.168.1.10:8096","ServerName":"Home","Version":"10.10.3",
 "ProductName":"Jellyfin Server","OperatingSystem":"Linux","Id":"abc123","StartupWizardCompleted":true}
""".utf8)

// MARK: - URL normalization

@Suite struct CandidateURLTests {
    @Test(arguments: [
        ("example.com", ["https://example.com", "http://example.com"]),
        ("192.168.1.10:8096", ["https://192.168.1.10:8096", "http://192.168.1.10:8096"]),
        ("localhost:8096", ["https://localhost:8096", "http://localhost:8096"]),
        ("http://example.com/", ["http://example.com"]),
        ("https://example.com", ["https://example.com"]),
        ("  HTTPS://Example.COM:8920/jellyfin//  ", ["https://example.com:8920/jellyfin"]),
        ("example.com/jellyfin/", ["https://example.com/jellyfin", "http://example.com/jellyfin"]),
        ("https://example.com?x=1#frag", ["https://example.com"]),
        ("https://user:pass@example.com", ["https://example.com"]),
    ])
    func normalizes(input: String, expected: [String]) throws {
        #expect(try ServerDiscovery.candidateURLs(for: input).map(\.absoluteString) == expected)
    }

    @Test(arguments: ["", "   ", "http://", "ftp://example.com", "exa mple.com", "://example.com"])
    func rejectsInvalidInput(input: String) {
        #expect(throws: ServerDiscoveryError.invalidURL) {
            try ServerDiscovery.candidateURLs(for: input)
        }
    }
}

// MARK: - Probing

@Suite struct DiscoverTests {
    private func discovery() -> ServerDiscovery {
        ServerDiscovery(session: MockURLProtocol.makeSession(), timeout: 5)
    }

    @Test func returnsServerInfoFromPublicEndpoint() async throws {
        let recorder = RequestRecorder()
        MockURLProtocol.register(host: "ok.test") { request in
            recorder.record(request.url)
            #expect(request.httpMethod == "GET")
            return (httpResponse(request.url), publicInfoJSON)
        }

        let server = try await discovery().discover("https://ok.test")

        #expect(server.url.absoluteString == "https://ok.test")
        #expect(server.info.serverName == "Home")
        #expect(server.info.version == "10.10.3")
        #expect(server.info.id == "abc123")
        #expect(server.info.startupWizardCompleted == true)
        #expect(recorder.recorded.map(\.absoluteString) == ["https://ok.test/System/Info/Public"])
    }

    @Test func keepsSubPathWhenProbing() async throws {
        let recorder = RequestRecorder()
        MockURLProtocol.register(host: "proxy.test") { request in
            recorder.record(request.url)
            return (httpResponse(request.url), publicInfoJSON)
        }

        _ = try await discovery().discover("https://proxy.test/jellyfin/")

        #expect(recorder.recorded.map(\.absoluteString) == ["https://proxy.test/jellyfin/System/Info/Public"])
    }

    @Test func fallsBackToHTTPWhenHTTPSFails() async throws {
        MockURLProtocol.register(host: "lan.test") { request in
            if request.url?.scheme == "https" { throw URLError(.secureConnectionFailed) }
            return (httpResponse(request.url), publicInfoJSON)
        }

        let server = try await discovery().discover("lan.test")

        #expect(server.url.absoluteString == "http://lan.test")
    }

    @Test func prefersHTTPSWhenBothWork() async throws {
        MockURLProtocol.register(host: "both.test") { request in (httpResponse(request.url), publicInfoJSON) }

        let server = try await discovery().discover("both.test")

        #expect(server.url.scheme == "https")
    }

    @Test func reportsNotJellyfinForNonJellyfinAnswer() async {
        MockURLProtocol.register(host: "web.test") { request in
            (httpResponse(request.url), Data("<html>hello</html>".utf8))
        }

        await #expect(throws: ServerDiscoveryError.notJellyfin) {
            try await discovery().discover("https://web.test")
        }
    }

    @Test func reportsHTTPStatus() async {
        MockURLProtocol.register(host: "missing.test") { request in
            (httpResponse(request.url, status: 404), Data())
        }

        await #expect(throws: ServerDiscoveryError.httpStatus(404)) {
            try await discovery().discover("https://missing.test")
        }
    }

    @Test func reportsUnreachable() async {
        MockURLProtocol.register(host: "down.test") { _ in throw URLError(.cannotConnectToHost) }

        await #expect(throws: ServerDiscoveryError.unreachable(.cannotConnectToHost)) {
            try await discovery().discover("https://down.test")
        }
    }

    @Test func answeredErrorBeatsUnreachable() async {
        // https is unreachable, http answers with a non-Jellyfin page: the second error is more useful.
        MockURLProtocol.register(host: "mixed.test") { request in
            if request.url?.scheme == "https" { throw URLError(.cannotConnectToHost) }
            return (httpResponse(request.url), Data("nope".utf8))
        }

        await #expect(throws: ServerDiscoveryError.notJellyfin) {
            try await discovery().discover("mixed.test")
        }
    }

    @Test func invalidInputNeverHitsTheNetwork() async {
        await #expect(throws: ServerDiscoveryError.invalidURL) {
            try await discovery().discover("ftp://example.com")
        }
    }
}
