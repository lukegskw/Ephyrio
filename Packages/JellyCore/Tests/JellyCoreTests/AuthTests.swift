import Foundation
import Testing
@testable import JellyCore

/// In-memory stand-in for the Keychain.
final class InMemorySecretStore: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]
    func data(for key: String) throws -> Data? { lock.lock(); defer { lock.unlock() }; return values[key] }
    func set(_ data: Data, for key: String) throws { lock.lock(); defer { lock.unlock() }; values[key] = data }
    func remove(_ key: String) throws { lock.lock(); defer { lock.unlock() }; values[key] = nil }
}

private let authJSON = Data("""
{"User":{"Name":"lucas","ServerId":"srv1","Id":"user-1"},"AccessToken":"token-abc","ServerId":"srv1"}
""".utf8)

private let client = ClientInfo(deviceName: "iPhone17,1", deviceId: "device-1", version: "1.0")

// MARK: - Header and device identity

@Suite struct ClientInfoTests {
    @Test func headerWithoutToken() {
        #expect(client.authorizationHeader() ==
            #"MediaBrowser Client="JellyBeat", Device="iPhone17,1", DeviceId="device-1", Version="1.0""#)
    }

    @Test func headerWithToken() {
        #expect(client.authorizationHeader(token: "t0k") ==
            #"MediaBrowser Client="JellyBeat", Device="iPhone17,1", DeviceId="device-1", Version="1.0", Token="t0k""#)
    }

    @Test func headerStripsQuotesAndControlCharacters() {
        let tricky = ClientInfo(deviceName: "Lu\"cas\n iPhone", deviceId: "d", version: "1")
        #expect(tricky.authorizationHeader().contains(#"Device="Lucas iPhone""#))
    }

    @Test func deviceIdIsStableAndPersisted() throws {
        let store = InMemorySecretStore()
        let first = try DeviceIdentity.deviceId(in: store)
        let second = try DeviceIdentity.deviceId(in: store)
        #expect(first == second)
        #expect(!first.isEmpty)
        #expect(try DeviceIdentity.deviceId(in: InMemorySecretStore()) != first)
    }

    @Test func clientInfoUsesStoredDeviceId() throws {
        let store = InMemorySecretStore()
        let a = try DeviceIdentity.clientInfo(store: store, deviceName: "X", version: "2.0")
        let b = try DeviceIdentity.clientInfo(store: store, deviceName: "X", version: "2.0")
        #expect(a == b)
        #expect(a.version == "2.0")
    }
}

// MARK: - Sign in / out

@MainActor @Suite struct AuthServiceTests {
    private func service(store: SecretStore = InMemorySecretStore()) -> AuthService {
        AuthService(store: store, client: client, urlSession: MockURLProtocol.makeSession())
    }

    @Test func signInSendsCredentialsAndStoresSession() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "login.test") { request in
            recorder.record(request)
            return (httpResponse(request.url), authJSON)
        }
        let store = InMemorySecretStore()
        let auth = service(store: store)

        let session = try await auth.signIn(to: URL(string: "https://login.test")!, username: "lucas", password: "s3cret")

        let sent = try #require(recorder.recorded.first)
        #expect(sent.url?.absoluteString == "https://login.test/Users/AuthenticateByName")
        #expect(sent.method == "POST")
        #expect(sent.headers["Content-Type"] == "application/json")
        #expect(sent.headers["Authorization"] == client.authorizationHeader())
        let body = try #require(try JSONSerialization.jsonObject(with: sent.body) as? [String: String])
        #expect(body == ["Username": "lucas", "Pw": "s3cret"])

        #expect(session.accessToken == "token-abc")
        #expect(session.userID == "user-1")
        #expect(session.userName == "lucas")
        #expect(session.serverID == "srv1")
        #expect(auth.isSignedIn)
        let stored = try #require(try store.data(for: AuthService.sessionKey))
        #expect(!String(decoding: stored, as: UTF8.self).contains("s3cret"), "the password must never be stored")
    }

    @Test func tokenSurvivesRelaunch() async throws {
        MockURLProtocol.register(host: "relaunch.test") { request in (httpResponse(request.url), authJSON) }
        let store = InMemorySecretStore()
        let first = service(store: store)
        let session = try await first.signIn(to: URL(string: "https://relaunch.test")!, username: "lucas", password: "pw")

        let relaunched = service(store: store)

        #expect(relaunched.session == session)
        #expect(relaunched.isSignedIn)
    }

    @Test func signInKeepsSubPath() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "proxy-auth.test") { request in
            recorder.record(request)
            return (httpResponse(request.url), authJSON)
        }
        _ = try await service().signIn(to: URL(string: "https://proxy-auth.test/jellyfin")!, username: "u", password: "p")
        #expect(recorder.recorded.first?.url?.absoluteString == "https://proxy-auth.test/jellyfin/Users/AuthenticateByName")
    }

    @Test func wrongPasswordIsInvalidCredentials() async {
        MockURLProtocol.register(host: "bad.test") { request in (httpResponse(request.url, status: 401), Data()) }
        let store = InMemorySecretStore()
        let auth = service(store: store)

        await #expect(throws: AuthError.invalidCredentials) {
            try await auth.signIn(to: URL(string: "https://bad.test")!, username: "u", password: "wrong")
        }
        #expect(!auth.isSignedIn)
        #expect((try? store.data(for: AuthService.sessionKey)) == nil)
    }

    @Test func otherStatusIsReported() async {
        MockURLProtocol.register(host: "forbidden.test") { request in (httpResponse(request.url, status: 403), Data()) }
        await #expect(throws: AuthError.httpStatus(403)) {
            try await service().signIn(to: URL(string: "https://forbidden.test")!, username: "u", password: "p")
        }
    }

    @Test func unreachableServerIsReported() async {
        MockURLProtocol.register(host: "offline.test") { _ in throw URLError(.notConnectedToInternet) }
        await #expect(throws: AuthError.unreachable(.notConnectedToInternet)) {
            try await service().signIn(to: URL(string: "https://offline.test")!, username: "u", password: "p")
        }
    }

    @Test func unusableAnswerIsInvalidResponse() async {
        MockURLProtocol.register(host: "garbage.test") { request in (httpResponse(request.url), Data("{}".utf8)) }
        await #expect(throws: AuthError.invalidResponse) {
            try await service().signIn(to: URL(string: "https://garbage.test")!, username: "u", password: "p")
        }
    }

    @Test func signOutClearsSessionAndTellsServer() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "bye.test") { request in
            recorder.record(request)
            return request.url?.path.hasSuffix("Logout") == true
                ? (httpResponse(request.url, status: 204), Data())
                : (httpResponse(request.url), authJSON)
        }
        let store = InMemorySecretStore()
        let deviceId = try DeviceIdentity.deviceId(in: store)
        let auth = service(store: store)
        try await auth.signIn(to: URL(string: "https://bye.test")!, username: "u", password: "p")

        await auth.signOut()

        #expect(!auth.isSignedIn)
        #expect(try store.data(for: AuthService.sessionKey) == nil)
        #expect(try DeviceIdentity.deviceId(in: store) == deviceId, "sign-out must not rotate the device id")
        let logout = try #require(recorder.recorded.last)
        #expect(logout.url?.absoluteString == "https://bye.test/Sessions/Logout")
        #expect(logout.method == "POST")
        #expect(logout.headers["Authorization"]?.contains(#"Token="token-abc""#) == true)
    }

    @Test func signOutWorksOffline() async throws {
        MockURLProtocol.register(host: "flaky.test") { request in
            if request.url?.path.hasSuffix("Logout") == true { throw URLError(.notConnectedToInternet) }
            return (httpResponse(request.url), authJSON)
        }
        let store = InMemorySecretStore()
        let auth = service(store: store)
        try await auth.signIn(to: URL(string: "https://flaky.test")!, username: "u", password: "p")

        await auth.signOut()

        #expect(!auth.isSignedIn)
        #expect(try store.data(for: AuthService.sessionKey) == nil)
    }

    @Test func signOutWhenSignedOutDoesNothing() async {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "idle.test") { request in recorder.record(request); return (httpResponse(request.url), Data()) }
        await service().signOut()
        #expect(recorder.recorded.isEmpty)
    }

    @Test func corruptStoredSessionSignsOutAndIsRemoved() throws {
        let store = InMemorySecretStore()
        try store.set(Data("not json".utf8), for: AuthService.sessionKey)

        let auth = service(store: store)

        #expect(!auth.isSignedIn)
        #expect(try store.data(for: AuthService.sessionKey) == nil)
    }
}

// MARK: - Real Keychain

// Unhosted iOS/tvOS test bundles have no keychain entitlement (-34018), so this runs on macOS only.
// The iOS path is covered by the hosted test in `iOSTests/KeychainTests.swift`.
#if os(macOS)
@Suite struct KeychainSecretStoreTests {
    @Test func roundTripOverwriteAndRemove() throws {
        let store = KeychainSecretStore(service: "com.gigliodev.jellybeat.tests.\(UUID().uuidString)")
        defer { try? store.remove("k") }

        #expect(try store.data(for: "k") == nil)
        try store.set(Data("one".utf8), for: "k")
        #expect(try store.data(for: "k") == Data("one".utf8))
        try store.set(Data("two".utf8), for: "k")
        #expect(try store.data(for: "k") == Data("two".utf8))
        try store.remove("k")
        #expect(try store.data(for: "k") == nil)
        try store.remove("k") // removing a missing key is fine
    }
}
#endif
