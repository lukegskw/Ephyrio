import Foundation
import Testing
@testable import JellyCore

private let publicInfo = Data("""
{"ServerName":"Home","Version":"10.10.3","Id":"srv1","ProductName":"Jellyfin Server"}
""".utf8)
private let authJSON = Data("""
{"User":{"Name":"lucas","Id":"user-1"},"AccessToken":"tok","ServerId":"srv1"}
""".utf8)
private func qcState(_ authenticated: Bool) -> Data {
    Data("""
    {"Authenticated":\(authenticated),"Secret":"s3","Code":"424242"}
    """.utf8)
}

/// Scripted fake Jellyfin server, keyed by host. `quickConnectEnabled` and `approveAfterPolls` shape its behavior.
private func registerServer(
    host: String,
    quickConnectEnabled: Bool = true,
    approveAfterPolls: Int = 1,
    loginStatus: Int = 200
) {
    let polls = Counter()
    MockURLProtocol.register(host: host) { request in
        switch request.url?.path {
        case "/System/Info/Public": return (httpResponse(request.url), publicInfo)
        case "/QuickConnect/Enabled": return (httpResponse(request.url), Data("\(quickConnectEnabled)".utf8))
        case "/QuickConnect/Initiate": return (httpResponse(request.url), qcState(false))
        case "/QuickConnect/Connect": return (httpResponse(request.url), qcState(polls.next() >= approveAfterPolls))
        case "/Users/AuthenticateWithQuickConnect": return (httpResponse(request.url), authJSON)
        case "/Users/AuthenticateByName":
            return (httpResponse(request.url, status: loginStatus), loginStatus == 200 ? authJSON : Data())
        case "/Sessions/Logout": return (httpResponse(request.url, status: 204), Data())
        default: return (httpResponse(request.url, status: 404), Data())
        }
    }
}

final class InMemoryServerAddressStore: ServerAddressStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?
    init(_ value: String? = nil) { self.value = value }
    func lastServerAddress() -> String? { lock.lock(); defer { lock.unlock() }; return value }
    func saveLastServerAddress(_ address: String) { lock.lock(); defer { lock.unlock() }; value = address }
}

@MainActor @Suite struct OnboardingModelTests {
    private func makeModel() -> (OnboardingModel, AuthService) {
        let session = MockURLProtocol.makeSession()
        let auth = AuthService(
            store: InMemorySecretStore(),
            client: ClientInfo(deviceName: "Test", deviceId: "d", version: "1"),
            urlSession: session)
        let model = OnboardingModel(
            auth: auth,
            addressStore: InMemoryServerAddressStore(),
            discovery: ServerDiscovery(session: session, timeout: 5),
            quickConnectPollInterval: .milliseconds(5))
        return (model, auth)
    }

    /// Spins until `condition` holds (the Quick Connect task runs in the background).
    private func wait(for condition: @MainActor () -> Bool) async throws {
        for _ in 0..<400 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
    }

    // MARK: Server step

    @Test func connectFindsTheServerAndChecksQuickConnect() async {
        registerServer(host: "ob-ok.test")
        let (model, _) = makeModel()
        model.serverAddress = "  https://ob-ok.test  "

        await model.connect()

        #expect(model.server?.info.serverName == "Home")
        #expect(model.server?.url.absoluteString == "https://ob-ok.test")
        #expect(model.quickConnectAvailable)
        #expect(model.error == nil)
        #expect(!model.isBusy)
    }

    @Test func connectReportsWhenQuickConnectIsOff() async {
        registerServer(host: "ob-noqc.test", quickConnectEnabled: false)
        let (model, _) = makeModel()
        model.serverAddress = "https://ob-noqc.test"
        await model.connect()
        #expect(model.server != nil)
        #expect(!model.quickConnectAvailable)
    }

    @Test(arguments: ["", "   ", "ftp://x.test"])
    func connectRejectsBadAddresses(address: String) async {
        let (model, _) = makeModel()
        model.serverAddress = address
        await model.connect()
        #expect(model.error == .invalidAddress)
        #expect(model.server == nil)
    }

    @Test func connectReportsUnreachableAndNonJellyfinServers() async {
        MockURLProtocol.register(host: "ob-down.test") { _ in throw URLError(.cannotConnectToHost) }
        MockURLProtocol.register(host: "ob-web.test") { request in (httpResponse(request.url), Data("<html/>".utf8)) }
        let (model, _) = makeModel()

        model.serverAddress = "https://ob-down.test"
        await model.connect()
        #expect(model.error == .serverUnreachable)

        model.serverAddress = "https://ob-web.test"
        await model.connect()
        #expect(model.error == .notJellyfin)
        #expect(model.server == nil)
    }

    @Test func plainHTTPServersWork() async {
        registerServer(host: "ob-http.test")
        let (model, _) = makeModel()
        model.serverAddress = "http://ob-http.test:8096"
        await model.connect()
        #expect(model.server?.url.scheme == "http")
    }

    // MARK: Password

    @Test func passwordLoginSignsInAndClearsThePassword() async {
        registerServer(host: "ob-pw.test")
        let (model, auth) = makeModel()
        model.serverAddress = "https://ob-pw.test"
        await model.connect()
        model.username = " lucas "
        model.password = "secret"

        await model.signInWithPassword()

        #expect(auth.isSignedIn)
        #expect(auth.session?.userName == "lucas")
        #expect(model.password.isEmpty)
        #expect(model.error == nil)
    }

    @Test func wrongPasswordKeepsTheServerAndShowsAnError() async {
        registerServer(host: "ob-bad.test", loginStatus: 401)
        let (model, auth) = makeModel()
        model.serverAddress = "https://ob-bad.test"
        await model.connect()
        model.username = "lucas"
        model.password = "nope"

        await model.signInWithPassword()

        #expect(!auth.isSignedIn)
        #expect(model.error == .wrongCredentials)
        #expect(model.server != nil, "stay on the login step so the user can retry")
    }

    @Test func emptyPasswordIsAllowedButEmptyUsernameIsNot() async {
        registerServer(host: "ob-empty.test")
        let (model, auth) = makeModel()
        model.serverAddress = "https://ob-empty.test"
        await model.connect()

        model.username = "  "
        await model.signInWithPassword()
        #expect(model.error == .missingUsername)
        #expect(!auth.isSignedIn)

        model.username = "lucas"
        model.password = ""
        await model.signInWithPassword()
        #expect(auth.isSignedIn)
    }

    // MARK: Quick Connect

    @Test func quickConnectShowsTheCodeThenSignsIn() async throws {
        registerServer(host: "ob-qc.test", approveAfterPolls: 4)
        let (model, auth) = makeModel()
        model.serverAddress = "https://ob-qc.test"
        await model.connect()

        model.startQuickConnect()
        #expect(model.quickConnect == .starting)
        try await wait { model.quickConnect == .waiting(code: "424242") || auth.isSignedIn }
        #expect(model.quickConnect == .waiting(code: "424242") || auth.isSignedIn)

        try await wait { auth.isSignedIn }
        #expect(auth.isSignedIn)
        try await wait { model.quickConnect == .idle }
        #expect(model.quickConnect == .idle)
        #expect(model.error == nil)
    }

    @Test func cancellingQuickConnectStopsWithoutSigningIn() async throws {
        registerServer(host: "ob-qc-cancel.test", approveAfterPolls: 100_000)
        let (model, auth) = makeModel()
        model.serverAddress = "https://ob-qc-cancel.test"
        await model.connect()
        model.startQuickConnect()
        try await wait { model.quickConnect == .waiting(code: "424242") }

        model.cancelQuickConnect()
        try await Task.sleep(for: .milliseconds(50))

        #expect(model.quickConnect == .idle)
        #expect(!auth.isSignedIn)
        #expect(model.error == nil, "cancelling is not an error")
    }

    @Test func quickConnectFailureShowsAnErrorAndAllowsRetry() async throws {
        MockURLProtocol.register(host: "ob-qc-fail.test") { request in
            switch request.url?.path {
            case "/System/Info/Public": return (httpResponse(request.url), publicInfo)
            case "/QuickConnect/Enabled": return (httpResponse(request.url), Data("true".utf8))
            case "/QuickConnect/Initiate": return (httpResponse(request.url), qcState(false))
            default: return (httpResponse(request.url, status: 404), Data())   // code forgotten by the server
            }
        }
        let (model, auth) = makeModel()
        model.serverAddress = "https://ob-qc-fail.test"
        await model.connect()

        model.startQuickConnect()
        try await wait { model.error != nil }

        #expect(model.error == .quickConnectExpired)
        #expect(model.quickConnect == .idle)
        #expect(!auth.isSignedIn)

        model.startQuickConnect()
        #expect(model.error == nil, "retrying clears the previous error")
        model.cancelQuickConnect()
    }

    // MARK: Change server

    @Test func changeServerGoesBackToTheServerStep() async throws {
        registerServer(host: "ob-change.test", approveAfterPolls: 100_000)
        let (model, _) = makeModel()
        model.serverAddress = "https://ob-change.test"
        await model.connect()
        model.password = "typed"
        model.startQuickConnect()
        try await wait { model.quickConnect == .waiting(code: "424242") }

        model.changeServer()

        #expect(model.server == nil)
        #expect(!model.quickConnectAvailable)
        #expect(model.quickConnect == .idle)
        #expect(model.password.isEmpty)
        #expect(model.error == nil)
    }

    // MARK: Remembering the server

    private func makeModel(store: ServerAddressStore) -> OnboardingModel {
        let session = MockURLProtocol.makeSession()
        let auth = AuthService(
            store: InMemorySecretStore(),
            client: ClientInfo(deviceName: "Test", deviceId: "d", version: "1"),
            urlSession: session)
        return OnboardingModel(auth: auth, addressStore: store,
                               discovery: ServerDiscovery(session: session, timeout: 5),
                               quickConnectPollInterval: .milliseconds(5))
    }

    @Test func theAddressFieldStartsWithTheLastServerThatWorked() {
        #expect(makeModel(store: InMemoryServerAddressStore("http://last.test:8096")).serverAddress == "http://last.test:8096")
        #expect(makeModel(store: InMemoryServerAddressStore()).serverAddress.isEmpty)
    }

    @Test func aServerThatAnswersIsRememberedInItsNormalizedForm() async {
        registerServer(host: "ob-remember.test")
        let store = InMemoryServerAddressStore()
        let model = makeModel(store: store)
        model.serverAddress = "  HTTPS://OB-Remember.test/  "

        await model.connect()

        #expect(store.lastServerAddress() == "https://ob-remember.test")
        #expect(makeModel(store: store).serverAddress == "https://ob-remember.test", "the next launch is prefilled")
    }

    @Test func aFailedConnectionDoesNotOverwriteTheRememberedServer() async {
        MockURLProtocol.register(host: "ob-gone.test") { _ in throw URLError(.cannotConnectToHost) }
        let store = InMemoryServerAddressStore("https://good.test")
        let model = makeModel(store: store)
        model.serverAddress = "https://ob-gone.test"

        await model.connect()

        #expect(model.error == .serverUnreachable)
        #expect(store.lastServerAddress() == "https://good.test")
    }

    @Test func signingOutKeepsTheRememberedServer() async {
        registerServer(host: "ob-keep.test")
        let store = InMemoryServerAddressStore()
        let model = makeModel(store: store)
        model.serverAddress = "https://ob-keep.test"
        await model.connect()
        model.username = "lucas"
        await model.signInWithPassword()
        model.changeServer()

        #expect(store.lastServerAddress() == "https://ob-keep.test")
        #expect(model.serverAddress == "https://ob-keep.test", "the field keeps what was typed so a typo is easy to fix")
    }

    @Test func userDefaultsStoreRoundTripsAndIgnoresEmptyValues() throws {
        let name = "jellybeat.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = UserDefaultsServerAddressStore(defaults: defaults)

        #expect(store.lastServerAddress() == nil)
        store.saveLastServerAddress("http://nas.local:8096")
        #expect(store.lastServerAddress() == "http://nas.local:8096")
        store.saveLastServerAddress("")
        #expect(store.lastServerAddress() == nil)
    }

    // MARK: Error messages

    @Test func everyErrorHasAReadableMessage() {
        let all: [OnboardingError] = [.invalidAddress, .serverUnreachable, .notJellyfin, .serverError(500), .missingUsername,
                                      .wrongCredentials, .quickConnectDisabled, .quickConnectExpired, .unexpectedResponse,
                                      .storageFailed, .unknown]
        for error in all { #expect(!error.message.isEmpty) }
        #expect(OnboardingError.serverError(503).message.contains("503"))
    }
}
