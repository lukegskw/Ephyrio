import Foundation
import Testing
@testable import JellyCore

private let client = ClientInfo(deviceName: "Apple TV", deviceId: "tv-1", version: "1.0")
private let authJSON = Data("""
{"User":{"Name":"lucas","ServerId":"srv1","Id":"user-1"},"AccessToken":"qc-token","ServerId":"srv1"}
""".utf8)

private func state(authenticated: Bool, secret: String = "secret-xyz", code: String = "123456") -> Data {
    Data("""
    {"Authenticated":\(authenticated),"Secret":"\(secret)","Code":"\(code)","DeviceId":"tv-1","AppName":"Ephyrio"}
    """.utf8)
}

/// Thread-safe counter for scripting "false, false, then true" server behavior.
final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    @discardableResult func next() -> Int { lock.lock(); defer { lock.unlock() }; value += 1; return value }
    var count: Int { lock.lock(); defer { lock.unlock() }; return value }
}

private func ok(_ request: URLRequest, _ data: Data, status: Int = 200) -> (HTTPURLResponse, Data) {
    (httpResponse(request.url, status: status), data)
}

@MainActor @Suite struct QuickConnectTests {
    private func service(store: SecretStore = InMemorySecretStore()) -> AuthService {
        AuthService(store: store, client: client, urlSession: MockURLProtocol.makeSession())
    }
    private func url(_ host: String) -> URL { URL(string: "https://\(host)")! }

    // MARK: Enabled

    @Test(arguments: [("true", 200, true), ("false", 200, false), ("", 404, false)])
    func reportsWhetherServerOffersQuickConnect(body: String, status: Int, expected: Bool) async throws {
        let host = "qc-enabled-\(status)-\(expected).test"
        MockURLProtocol.register(host: host) { request in
            #expect(request.url?.path == "/QuickConnect/Enabled")
            return ok(request, Data(body.utf8), status: status)
        }
        #expect(try await service().isQuickConnectEnabled(on: url(host)) == expected)
    }

    // MARK: Start

    @Test func startReturnsCodeAndIdentifiesTheDevice() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "qc-start.test") { request in
            recorder.record(request)
            return request.url?.path.hasSuffix("Enabled") == true
                ? ok(request, Data("true".utf8))
                : ok(request, state(authenticated: false))
        }

        let challenge = try await service().startQuickConnect(on: url("qc-start.test"))

        #expect(challenge.code == "123456")
        #expect(challenge.serverURL == url("qc-start.test"))
        let initiate = try #require(recorder.recorded.last)
        #expect(initiate.url?.absoluteString == "https://qc-start.test/QuickConnect/Initiate")
        #expect(initiate.method == "POST")
        #expect(initiate.headers["Authorization"] == client.authorizationHeader())
    }

    @Test func startFailsWhenDisabledWithoutCallingInitiate() async {
        let initiateCalls = Counter()
        MockURLProtocol.register(host: "qc-off.test") { request in
            if request.url?.path.hasSuffix("Initiate") == true { initiateCalls.next() }
            return ok(request, Data("false".utf8))
        }
        await #expect(throws: AuthError.quickConnectDisabled) {
            try await service().startQuickConnect(on: url("qc-off.test"))
        }
        #expect(initiateCalls.count == 0)
    }

    @Test func initiateRejectedWith401MeansDisabled() async {
        MockURLProtocol.register(host: "qc-401.test") { request in
            request.url?.path.hasSuffix("Enabled") == true
                ? ok(request, Data("true".utf8))
                : ok(request, Data(), status: 401)
        }
        await #expect(throws: AuthError.quickConnectDisabled) {
            try await service().startQuickConnect(on: url("qc-401.test"))
        }
    }

    @Test func startRejectsAnswerWithoutCode() async {
        MockURLProtocol.register(host: "qc-nocode.test") { request in
            request.url?.path.hasSuffix("Enabled") == true
                ? ok(request, Data("true".utf8))
                : ok(request, Data("{}".utf8))
        }
        await #expect(throws: AuthError.invalidResponse) {
            try await service().startQuickConnect(on: url("qc-nocode.test"))
        }
    }

    // MARK: Complete

    private func challenge(_ host: String) -> QuickConnectChallenge {
        QuickConnectChallenge(serverURL: url(host), code: "123456", secret: "secret-xyz")
    }

    @Test func pollsUntilApprovedThenSignsIn() async throws {
        let polls = Counter()
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "qc-flow.test") { request in
            recorder.record(request)
            switch request.url?.path {
            case "/QuickConnect/Connect": return ok(request, state(authenticated: polls.next() >= 3))
            case "/Users/AuthenticateWithQuickConnect": return ok(request, authJSON)
            default: return ok(request, Data(), status: 500)
            }
        }
        let store = InMemorySecretStore()
        let auth = service(store: store)

        let session = try await auth.completeQuickConnect(challenge("qc-flow.test"), pollInterval: .milliseconds(5))

        #expect(polls.count == 3)
        #expect(session.accessToken == "qc-token")
        #expect(session.userID == "user-1")
        #expect(auth.session == session)
        #expect(try store.data(for: AuthService.sessionKey) != nil)

        let connects = recorder.recorded.filter { $0.url?.path == "/QuickConnect/Connect" }
        #expect(connects.allSatisfy { $0.url?.query == "secret=secret-xyz" })
        let login = try #require(recorder.recorded.last)
        #expect(login.url?.path == "/Users/AuthenticateWithQuickConnect")
        #expect(login.method == "POST")
        #expect(login.headers["Authorization"] == client.authorizationHeader())
        let body = try #require(try JSONSerialization.jsonObject(with: login.body) as? [String: String])
        #expect(body == ["Secret": "secret-xyz"])
    }

    @Test func serverForgettingTheCodeMeansExpired() async {
        MockURLProtocol.register(host: "qc-gone.test") { request in ok(request, Data(), status: 404) }
        let auth = service()
        await #expect(throws: AuthError.quickConnectExpired) {
            try await auth.completeQuickConnect(challenge("qc-gone.test"), pollInterval: .milliseconds(5))
        }
        #expect(!auth.isSignedIn)
    }

    @Test func nobodyApprovingInTimeMeansExpired() async {
        let polls = Counter()
        MockURLProtocol.register(host: "qc-timeout.test") { request in
            polls.next()
            return ok(request, state(authenticated: false))
        }
        let auth = service()
        await #expect(throws: AuthError.quickConnectExpired) {
            try await auth.completeQuickConnect(
                challenge("qc-timeout.test"), pollInterval: .milliseconds(5), timeout: .milliseconds(60))
        }
        #expect(polls.count >= 1, "it polled at least once before giving up")
        #expect(!auth.isSignedIn)
    }

    @Test func cancellingStopsPollingAndChangesNothing() async throws {
        let polls = Counter()
        MockURLProtocol.register(host: "qc-cancel.test") { request in
            polls.next()
            return ok(request, state(authenticated: false))
        }
        let auth = service()
        let task = Task { try await auth.completeQuickConnect(challenge("qc-cancel.test"), pollInterval: .milliseconds(10)) }
        try await Task.sleep(for: .milliseconds(50))
        task.cancel()

        await #expect(throws: CancellationError.self) { try await task.value }
        let seen = polls.count
        try await Task.sleep(for: .milliseconds(60))
        #expect(polls.count == seen, "polling must stop after cancel")
        #expect(!auth.isSignedIn)
    }

    @Test func singleNetworkBlipWhilePollingIsTolerated() async throws {
        let polls = Counter()
        MockURLProtocol.register(host: "qc-blip.test") { request in
            if request.url?.path == "/Users/AuthenticateWithQuickConnect" { return ok(request, authJSON) }
            if polls.next() == 1 { throw URLError(.networkConnectionLost) }
            return ok(request, state(authenticated: true))
        }
        let session = try await service().completeQuickConnect(challenge("qc-blip.test"), pollInterval: .milliseconds(5))
        #expect(session.accessToken == "qc-token")
    }

    @Test func threeConsecutiveFailuresGiveUp() async {
        let polls = Counter()
        MockURLProtocol.register(host: "qc-dead.test") { _ in
            polls.next()
            throw URLError(.cannotConnectToHost)
        }
        await #expect(throws: AuthError.unreachable(.cannotConnectToHost)) {
            try await service().completeQuickConnect(challenge("qc-dead.test"), pollInterval: .milliseconds(5))
        }
        #expect(polls.count == 3)
    }

    @Test func finalLoginRejectedMeansExpired() async {
        MockURLProtocol.register(host: "qc-reject.test") { request in
            request.url?.path == "/Users/AuthenticateWithQuickConnect"
                ? ok(request, Data(), status: 401)
                : ok(request, state(authenticated: true))
        }
        let auth = service()
        await #expect(throws: AuthError.quickConnectExpired) {
            try await auth.completeQuickConnect(challenge("qc-reject.test"), pollInterval: .milliseconds(5))
        }
        #expect(!auth.isSignedIn)
    }

    @Test func approvedSessionSurvivesRelaunchAndSignsOut() async throws {
        MockURLProtocol.register(host: "qc-persist.test") { request in
            switch request.url?.path {
            case "/Users/AuthenticateWithQuickConnect": return ok(request, authJSON)
            case "/Sessions/Logout": return ok(request, Data(), status: 204)
            default: return ok(request, state(authenticated: true))
            }
        }
        let store = InMemorySecretStore()
        let session = try await service(store: store).completeQuickConnect(challenge("qc-persist.test"), pollInterval: .milliseconds(5))

        let relaunched = service(store: store)
        #expect(relaunched.session == session)

        await relaunched.signOut()
        #expect(!relaunched.isSignedIn)
        #expect(!service(store: store).isSignedIn)
    }
}

// MARK: - Live check against a real server (opt-in, run by the owner)

/// Runs only when `EPHYRIO_LIVE_URL` is set, so CI and normal `swift test` skip it. Nothing is committed:
/// the URL comes from your shell. Run with:
/// `EPHYRIO_LIVE_URL=https://your-server swift test --package-path Packages/JellyCore --filter quickConnectAgainstRealServer`
let liveServerAddress = ProcessInfo.processInfo.environment["EPHYRIO_LIVE_URL"]

@MainActor @Suite struct QuickConnectLiveTests {
    @Test(.enabled(if: liveServerAddress != nil, "set EPHYRIO_LIVE_URL to run against a real server"))
    func quickConnectAgainstRealServer() async throws {
        let address = try #require(liveServerAddress)
        let discovered = try await ServerDiscovery().discover(address)
        print("\n[live] Found \(discovered.info.serverName) \(discovered.info.version) at \(discovered.url)")

        let store = InMemorySecretStore()
        let auth = AuthService(
            store: store,
            client: try DeviceIdentity.clientInfo(store: store, deviceName: "Ephyrio live test"))

        let challenge = try await auth.startQuickConnect(on: discovered.url)
        print("\n[live] Quick Connect code: \(challenge.code)")
        print("[live] Approve it now: Jellyfin web or app > your user menu > Quick Connect > enter the code (you have 2 minutes).\n")

        let session = try await auth.completeQuickConnect(challenge, pollInterval: .seconds(2), timeout: .seconds(120))
        print("[live] Signed in as \(session.userName)")
        #expect(auth.isSignedIn)

        await auth.signOut()
        #expect(!auth.isSignedIn)
        print("[live] Signed out; the device session was closed on the server.")
    }
}
