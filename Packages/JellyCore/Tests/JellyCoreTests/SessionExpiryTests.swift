import Foundation
import Network
import Testing
@testable import JellyCore

private let expiryClient = ClientInfo(deviceName: "Test", deviceId: "dev", version: "1")
private let expiryJSON = Data(#"{"User":{"Name":"lucas","ServerId":"srv1","Id":"user-1"},"AccessToken":"token-abc","ServerId":"srv1"}"#.utf8)

private final class RejectionRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var sessions: [UserSession] = []
    func record(_ session: UserSession) { lock.withLock { sessions.append(session) } }
    var recorded: [UserSession] { lock.withLock { sessions } }
}

@Suite struct SessionRejectionTests {
    private func session(_ host: String, token: String = "tok") -> UserSession {
        UserSession(serverURL: URL(string: "https://\(host)")!, serverID: "s", userID: "u", userName: "n", accessToken: token)
    }

    @Test func aRejectedTokenIsReportedOncePerRejectedRequestAndStillThrows() async {
        MockURLProtocol.register(host: "reject.test") { request in (httpResponse(request.url, status: 401), Data()) }
        let recorder = RejectionRecorder()
        let account = session("reject.test", token: "old")
        let client = LibraryClient(session: account, client: expiryClient, urlSession: MockURLProtocol.makeSession(),
                                   onUnauthorized: { recorder.record($0) })
        await #expect(throws: LibraryError.unauthorized) { try await client.recentlyPlayed() }
        #expect(recorder.recorded.map(\.accessToken) == ["old"], "the callback says which session was rejected")
        await #expect(throws: LibraryError.unauthorized) { try await client.recentlyPlayed() }
        #expect(recorder.recorded.count == 2)
    }

    @Test func otherFailuresAreNotAnExpiredSession() async {
        let recorder = RejectionRecorder()
        for (host, status) in [("r403.test", 403), ("r404.test", 404), ("r500.test", 500)] {
            MockURLProtocol.register(host: host) { request in (httpResponse(request.url, status: status), Data()) }
            let client = LibraryClient(session: session(host), client: expiryClient, urlSession: MockURLProtocol.makeSession(),
                                       onUnauthorized: { recorder.record($0) })
            await #expect(throws: LibraryError.httpStatus(status)) { try await client.recentlyPlayed() }
        }
        MockURLProtocol.register(host: "roffline.test") { _ in throw URLError(.notConnectedToInternet) }
        let offline = LibraryClient(session: session("roffline.test"), client: expiryClient, urlSession: MockURLProtocol.makeSession(),
                                    onUnauthorized: { recorder.record($0) })
        await #expect(throws: (any Error).self) { try await offline.recentlyPlayed() }
        #expect(recorder.recorded.isEmpty, "403, 404, 500 and no network never sign the user out")
    }

    @Test func aSuccessfulAnswerAndAClientWithoutACallbackAreFine() async throws {
        MockURLProtocol.register(host: "fine.test") { request in
            (httpResponse(request.url), Data(#"{"Items":[],"TotalRecordCount":0}"#.utf8))
        }
        let recorder = RejectionRecorder()
        let withCallback = LibraryClient(session: session("fine.test"), client: expiryClient, urlSession: MockURLProtocol.makeSession(),
                                         onUnauthorized: { recorder.record($0) })
        _ = try await withCallback.recentlyPlayed()
        #expect(recorder.recorded.isEmpty)
        MockURLProtocol.register(host: "plain401.test") { request in (httpResponse(request.url, status: 401), Data()) }
        let plain = LibraryClient(session: session("plain401.test"), client: expiryClient, urlSession: MockURLProtocol.makeSession())
        await #expect(throws: LibraryError.unauthorized) { try await plain.recentlyPlayed() }
    }

    @Test func playbackReportsAreCheckedToo() async throws {
        MockURLProtocol.register(host: "report401.test") { request in (httpResponse(request.url, status: 401), Data()) }
        let recorder = RejectionRecorder()
        let reports = PlaybackReportClient(session: session("report401.test", token: "old"), client: expiryClient,
                                           urlSession: MockURLProtocol.makeSession(), onUnauthorized: { recorder.record($0) })
        let report = PlaybackReport.progress(PlaybackReportInfo(itemID: "t", playSessionID: "p", positionTicks: 0, isPaused: false,
                                                                playMethod: .directPlay, repeatMode: .off, isShuffled: false))
        await #expect(throws: LibraryError.unauthorized) { try await reports.send(report) }
        #expect(recorder.recorded.map(\.accessToken) == ["old"])
    }
}

@MainActor @Suite struct ExpiredSessionTests {
    private func service(store: SecretStore) -> AuthService {
        AuthService(store: store, client: expiryClient, urlSession: MockURLProtocol.makeSession())
    }

    @Test func expiringEndsTheSessionLocallyRemembersWhyAndAsksNobody() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "expire.test") { request in recorder.record(request); return (httpResponse(request.url), expiryJSON) }
        let store = InMemorySecretStore()
        let auth = service(store: store)
        try await auth.signIn(to: URL(string: "https://expire.test")!, username: "u", password: "p")
        let requestsAfterSignIn = recorder.recorded.count
        #expect(!auth.sessionExpired)

        auth.expireSession()

        #expect(!auth.isSignedIn && auth.sessionExpired)
        #expect(try store.data(for: AuthService.sessionKey) == nil, "a relaunch must not bring the dead token back")
        #expect(service(store: store).session == nil)
        #expect(recorder.recorded.count == requestsAfterSignIn, "no logout request: the token is no good")
    }

    @Test func aManualSignOutIsNotAnExpiryAndSigningInAgainClearsTheReason() async throws {
        MockURLProtocol.register(host: "again.test") { request in
            request.url?.path.hasSuffix("Logout") == true ? (httpResponse(request.url, status: 204), Data()) : (httpResponse(request.url), expiryJSON)
        }
        let auth = service(store: InMemorySecretStore())
        try await auth.signIn(to: URL(string: "https://again.test")!, username: "u", password: "p")
        await auth.signOut()
        #expect(!auth.sessionExpired, "the user chose to sign out")
        try await auth.signIn(to: URL(string: "https://again.test")!, username: "u", password: "p")
        auth.expireSession()
        #expect(auth.sessionExpired)
        try await auth.signIn(to: URL(string: "https://again.test")!, username: "u", password: "p")
        #expect(auth.isSignedIn && !auth.sessionExpired, "a new sign-in clears the message")
    }

    @Test func expiringWhenSignedOutSaysNothing() {
        let auth = service(store: InMemorySecretStore())
        auth.expireSession()
        #expect(!auth.sessionExpired, "nobody was signed in: there is no session to blame")
    }
}

@Suite struct NetworkReachabilityTests {
    @Test func onlyASatisfiedPathCountsAsConnected() {
        #expect(NetworkMonitor.isConnected(.satisfied))
        #expect(!NetworkMonitor.isConnected(.unsatisfied))
        #expect(!NetworkMonitor.isConnected(.requiresConnection))
    }
}
