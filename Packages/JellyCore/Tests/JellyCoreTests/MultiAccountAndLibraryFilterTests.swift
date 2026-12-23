import Foundation
import Testing
@testable import JellyCore

private let testClient = ClientInfo(deviceName: "Test", deviceId: "dev-1", version: "1")

@MainActor
private func authService(store: SecretStore = InMemorySecretStore()) -> AuthService {
    AuthService(store: store, client: testClient, urlSession: MockURLProtocol.makeSession())
}

private func authPayload(userID: String, name: String, serverID: String, token: String) -> Data {
    Data(#"{"User":{"Name":"\#(name)","ServerId":"\#(serverID)","Id":"\#(userID)"},"AccessToken":"\#(token)","ServerId":"\#(serverID)"}"#.utf8)
}

private func registerLogin(host: String, userID: String, name: String, serverID: String, token: String,
                           recorder: FullRequestRecorder? = nil) {
    MockURLProtocol.register(host: host) { request in
        recorder?.record(request)
        if request.url?.path.hasSuffix("/Sessions/Logout") == true {
            return (httpResponse(request.url, status: 204), Data())
        }
        return (httpResponse(request.url), authPayload(userID: userID, name: name, serverID: serverID, token: token))
    }
}

private func librarySession(_ host: String) -> UserSession {
    UserSession(serverURL: URL(string: "https://\(host)/jellyfin")!, serverID: "s", userID: "user-1", userName: "lucas", accessToken: "tok")
}

private func queryItems(_ url: URL?) -> [String: String] {
    guard let url, let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return [:] }
    return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
}

private final class AddAccountAddressStore: ServerAddressStore, @unchecked Sendable {
    private var address: String?
    func lastServerAddress() -> String? { address }
    func saveLastServerAddress(_ address: String) { self.address = address }
}

@MainActor @Suite struct MultiAccountAuthTests {
    @Test func signsInTwoAccountsSwitchesAndFallsBackOnSignOut() async throws {
        let recorder = FullRequestRecorder()
        registerLogin(host: "multi-a.test", userID: "user-a", name: "alice", serverID: "srv-a", token: "tok-a", recorder: recorder)
        registerLogin(host: "multi-b.test", userID: "user-b", name: "bob", serverID: "srv-b", token: "tok-b", recorder: recorder)
        let store = InMemorySecretStore()
        let auth = authService(store: store)

        let a = try await auth.signIn(to: URL(string: "https://multi-a.test")!, username: "alice", password: "pw")
        let b = try await auth.signIn(to: URL(string: "https://multi-b.test")!, username: "bob", password: "pw")

        #expect(auth.sessions == [a, b])
        #expect(auth.session == b)

        auth.switchSession(to: a)
        #expect(auth.session == a)
        #expect(!auth.sessionExpired)

        let relaunched = authService(store: store)
        #expect(relaunched.sessions == [a, b])
        #expect(relaunched.session == a)

        await relaunched.signOut()
        #expect(relaunched.sessions == [b])
        #expect(relaunched.session == b)
        let logout = try #require(recorder.recorded.last { $0.url?.path.hasSuffix("/Sessions/Logout") == true })
        #expect(logout.url?.absoluteString == "https://multi-a.test/Sessions/Logout")
        #expect(logout.headers["Authorization"]?.contains(#"Token="tok-a""#) == true)

        let nextLaunch = authService(store: store)
        #expect(nextLaunch.sessions == [b])
        #expect(nextLaunch.session == b)

        await nextLaunch.signOut()
        #expect(nextLaunch.sessions.isEmpty)
        #expect(nextLaunch.session == nil)
        #expect(try store.data(for: AuthService.sessionKey) == nil)
        #expect(authService(store: store).session == nil)
    }

    @Test func duplicateLoginUpdatesTokenWithoutDuplicating() async throws {
        let counter = Counter()
        MockURLProtocol.register(host: "upsert.test") { request in
            if request.url?.path.hasSuffix("/Sessions/Logout") == true {
                return (httpResponse(request.url, status: 204), Data())
            }
            let token = "tok-\(counter.next())"
            return (httpResponse(request.url), authPayload(userID: "u1", name: "alice", serverID: "srv", token: token))
        }
        let store = InMemorySecretStore()
        let auth = authService(store: store)

        let first = try await auth.signIn(to: URL(string: "https://upsert.test")!, username: "alice", password: "pw")
        let second = try await auth.signIn(to: URL(string: "https://upsert.test")!, username: "alice", password: "pw")

        #expect(first.accessToken == "tok-1")
        #expect(second.accessToken == "tok-2")
        #expect(auth.sessions == [second])
        #expect(auth.session == second)
        let relaunched = authService(store: store)
        #expect(relaunched.sessions == [second])
        #expect(relaunched.session == second)
    }

    @Test func removingInactiveAccountKeepsActiveSession() async throws {
        let recorderB = FullRequestRecorder()
        registerLogin(host: "remove-a.test", userID: "user-a", name: "alice", serverID: "srv-a", token: "tok-a")
        registerLogin(host: "remove-b.test", userID: "user-b", name: "bob", serverID: "srv-b", token: "tok-b", recorder: recorderB)
        let store = InMemorySecretStore()
        let auth = authService(store: store)
        let a = try await auth.signIn(to: URL(string: "https://remove-a.test")!, username: "alice", password: "pw")
        let b = try await auth.signIn(to: URL(string: "https://remove-b.test")!, username: "bob", password: "pw")
        auth.switchSession(to: a)

        await auth.removeSession(b)

        #expect(auth.session == a)
        #expect(auth.sessions == [a])
        let logout = try #require(recorderB.recorded.first { $0.url?.path.hasSuffix("/Sessions/Logout") == true })
        #expect(logout.headers["Authorization"]?.contains(#"Token="tok-b""#) == true)
        let relaunched = authService(store: store)
        #expect(relaunched.session == a)
        #expect(relaunched.sessions == [a])
    }

    @Test func expiringClearsActiveSessionAndSessions() async throws {
        registerLogin(host: "expire-a.test", userID: "user-a", name: "alice", serverID: "srv-a", token: "tok-a")
        registerLogin(host: "expire-b.test", userID: "user-b", name: "bob", serverID: "srv-b", token: "tok-b")
        let store = InMemorySecretStore()
        let auth = authService(store: store)
        let a = try await auth.signIn(to: URL(string: "https://expire-a.test")!, username: "alice", password: "pw")
        _ = try await auth.signIn(to: URL(string: "https://expire-b.test")!, username: "bob", password: "pw")

        auth.expireSession()

        #expect(auth.session == nil)
        #expect(auth.sessionExpired)
        #expect(auth.sessions == [a])
        #expect(try store.data(for: AuthService.sessionKey) == nil)
        #expect(try store.data(for: AuthService.activeKey) == nil)
    }

    @Test func legacySessionKeyMigratesIntoAccounts() throws {
        let store = InMemorySecretStore()
        let legacy = UserSession(serverURL: URL(string: "https://legacy.test")!, serverID: "srv", userID: "u", userName: "alice", accessToken: "tok")
        try store.set(JSONEncoder().encode(legacy), for: AuthService.sessionKey)

        let auth = authService(store: store)

        #expect(auth.session == legacy)
        #expect(auth.sessions == [legacy])
    }

    @Test func onboardingCanAddAnAccountWithoutActivatingIt() async throws {
        let publicInfo = Data(#"{"ServerName":"Home","Version":"10.10.3","Id":"srv-add","ProductName":"Jellyfin Server"}"#.utf8)
        MockURLProtocol.register(host: "add-account.test") { request in
            switch request.url?.path {
            case "/System/Info/Public":
                return (httpResponse(request.url), publicInfo)
            case "/QuickConnect/Enabled":
                return (httpResponse(request.url), Data("false".utf8))
            case "/System/Info":
                return (httpResponse(request.url), Data(#"{"ServerName":"Home","Version":"10.10.3","Id":"srv-add","ProductName":"Jellyfin Server"}"#.utf8))
            case "/Users/AuthenticateByName":
                return (httpResponse(request.url), authPayload(userID: "user-add", name: "second", serverID: "srv-add", token: "tok-add"))
            default:
                return (httpResponse(request.url, status: 404), Data())
            }
        }
        registerLogin(host: "existing-account.test", userID: "user-main", name: "main", serverID: "srv-main", token: "tok-main")
        let store = InMemorySecretStore()
        let auth = authService(store: store)
        let existing = try await auth.signIn(to: URL(string: "https://existing-account.test")!, username: "main", password: "pw")
        var authenticated: UserSession?
        let model = OnboardingModel(auth: auth, addressStore: AddAccountAddressStore(),
                                    discovery: ServerDiscovery(session: MockURLProtocol.makeSession(), timeout: 5),
                                    activateOnSignIn: false,
                                    onAuthenticated: { authenticated = $0 })

        model.serverAddress = "https://add-account.test"
        await model.connect()
        model.username = "second"
        model.password = "pw"
        await model.signInWithPassword()

        #expect(model.error == nil)
        #expect(auth.session == existing)
        #expect(auth.sessions.count == 2)
        #expect(authenticated?.userID == "user-add")
        #expect(authenticated?.accessToken == "tok-add")
    }
}

@MainActor @Suite struct MusicLibraryFilterModelTests {
    @Test func selectionPersistsPerScopeAndNotifies() {
        let suite = "music-filter-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = MusicLibraryFilterModel(scope: "account-a", store: UserDefaultsMusicLibraryFilterStore(defaults: defaults))
        var changes: [String?] = []
        first.onSelectionChanged = { changes.append($0) }

        #expect(first.selectedLibraryID == nil)
        first.select("lib-1")
        first.select("lib-1")
        #expect(first.selectedLibraryID == "lib-1")
        #expect(changes == ["lib-1"])

        let persisted = MusicLibraryFilterModel(scope: "account-a", store: UserDefaultsMusicLibraryFilterStore(defaults: defaults))
        #expect(persisted.selectedLibraryID == "lib-1")
        let otherAccount = MusicLibraryFilterModel(scope: "account-b", store: UserDefaultsMusicLibraryFilterStore(defaults: defaults))
        #expect(otherAccount.selectedLibraryID == nil)

        first.select("")
        #expect(first.selectedLibraryID == nil)
        #expect(changes == ["lib-1", nil])
        let cleared = MusicLibraryFilterModel(scope: "account-a", store: UserDefaultsMusicLibraryFilterStore(defaults: defaults))
        #expect(cleared.selectedLibraryID == nil)
    }

    @Test func loadingResetsDeletedSelectionAndReportsChange() async {
        let store = InMemoryMusicLibraryFilterStore()
        let model = MusicLibraryFilterModel(scope: "account", store: store)
        model.select("gone")
        var changes: [String?] = []
        model.onSelectionChanged = { changes.append($0) }
        let libraries = [MusicLibrary(id: "a", name: "Alpha")]

        await model.load { libraries }

        #expect(model.libraries == libraries)
        #expect(model.selectedLibraryID == nil)
        #expect(store.selectedLibraryID(forScope: "account") == nil)
        #expect(changes == [nil])
        #expect(!model.isLoading)

        model.select("a")
        await model.load { libraries }
        #expect(model.selectedLibraryID == "a")
        #expect(changes == [nil, "a"])
    }

    @Test func emptyLibraryListKeepsSelection() async {
        let store = InMemoryMusicLibraryFilterStore()
        let model = MusicLibraryFilterModel(scope: "account", store: store)
        model.select("lib-1")

        await model.load { [] }

        #expect(model.libraries.isEmpty)
        #expect(model.selectedLibraryID == "lib-1")
    }
}

@Suite struct MusicLibraryClientTests {
    @Test func musicLibrariesRequestsUserViewsAndKeepsSortedMusicLibraries() async throws {
        let recorder = FullRequestRecorder()
        let body = Data(#"{"Items":[{"Id":"lib-movies","Name":"Movies","CollectionType":"movies"},{"Id":"lib-zeta","Name":"Zeta Music","CollectionType":"music"},{"Id":"lib-books","Name":"Books","CollectionType":"books"},{"Id":"lib-alpha","Name":"Alpha Music","CollectionType":"music"},{"Id":"lib-tv","Name":"Shows","CollectionType":"tvshows"},{"Id":"lib-empty","Name":"","CollectionType":"music"},{"Id":"","Name":"No id","CollectionType":"music"}],"TotalRecordCount":7}"#.utf8)
        MockURLProtocol.register(host: "views.test") { request in
            recorder.record(request)
            return (httpResponse(request.url), body)
        }
        let client = LibraryClient(session: librarySession("views.test"), client: testClient, urlSession: MockURLProtocol.makeSession())

        let libraries = try await client.musicLibraries()

        #expect(libraries.map(\.id) == ["lib-alpha", "lib-zeta"])
        #expect(libraries.map(\.name) == ["Alpha Music", "Zeta Music"])
        let request = try #require(recorder.recorded.first)
        #expect(request.url?.path == "/jellyfin/UserViews")
        #expect(queryItems(request.url)["userId"] == "user-1")
        #expect(request.headers["Authorization"] == testClient.authorizationHeader(token: "tok"))
    }

    @Test func scopedClientSendsParentIDForMusicQueriesButNeverPlaylists() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "parent.test") { request in
            recorder.record(request)
            if request.url?.path.hasSuffix("/Items/Latest") == true {
                return (httpResponse(request.url), Data("[]".utf8))
            }
            return (httpResponse(request.url), Data(#"{"Items":[],"TotalRecordCount":0}"#.utf8))
        }
        let client = LibraryClient(session: librarySession("parent.test"), client: testClient, urlSession: MockURLProtocol.makeSession())
        let scoped = client.scoped(toLibrary: "lib-1")

        #expect(scoped.musicLibraryID == "lib-1")
        #expect(client.musicLibraryID == nil)
        #expect(client.scoped(toLibrary: "").musicLibraryID == nil)

        _ = try await scoped.libraryPage(LibraryContent(kind: .albums), startIndex: 0, limit: 10)
        _ = try await scoped.libraryPage(LibraryContent(kind: .tracks), startIndex: 0, limit: 10)
        _ = try await scoped.libraryPage(LibraryContent(kind: .artists), startIndex: 0, limit: 10)
        _ = try await scoped.libraryPage(LibraryContent(kind: .genres), startIndex: 0, limit: 10)
        _ = try await scoped.libraryPage(LibraryContent(kind: .playlists), startIndex: 0, limit: 10)
        _ = try await scoped.randomTracks(limit: 5)
        _ = try await scoped.recentlyPlayed(limit: 5)
        _ = try await scoped.recentlyAddedAlbums(limit: 5)
        _ = try await scoped.favoriteMusic(limit: 5)
        _ = try await scoped.randomAlbums(limit: 5)
        _ = try await scoped.frequentArtists(limit: 5)
        _ = try await scoped.discoverArtists(limit: 5)
        _ = try await scoped.search("nova", limit: 5)

        let recorded = recorder.recorded
        #expect(recorded.count == 16)
        let playlistRequests = recorded.filter { queryItems($0.url)["IncludeItemTypes"] == "Playlist" }
        #expect(playlistRequests.count == 2)
        #expect(playlistRequests.allSatisfy { queryItems($0.url)["ParentId"] == nil })
        let musicRequests = recorded.filter { queryItems($0.url)["IncludeItemTypes"] != "Playlist" }
        #expect(musicRequests.count == 14)
        #expect(musicRequests.allSatisfy { queryItems($0.url)["ParentId"] == "lib-1" })
        let searchRequests = recorded.filter { queryItems($0.url)["SearchTerm"] == "nova" }
        #expect(searchRequests.count == 4)
        #expect(searchRequests.filter { queryItems($0.url)["IncludeItemTypes"] != "Playlist" }.allSatisfy { queryItems($0.url)["ParentId"] == "lib-1" })
        #expect(searchRequests.filter { queryItems($0.url)["IncludeItemTypes"] == "Playlist" }.allSatisfy { queryItems($0.url)["ParentId"] == nil })
    }

    @Test func unscopedClientDoesNotSendParentID() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "unscoped.test") { request in
            recorder.record(request)
            return (httpResponse(request.url), Data(#"{"Items":[],"TotalRecordCount":0}"#.utf8))
        }
        let client = LibraryClient(session: librarySession("unscoped.test"), client: testClient, urlSession: MockURLProtocol.makeSession())
        _ = try await client.libraryPage(LibraryContent(kind: .albums), startIndex: 0, limit: 10)
        _ = try await client.libraryPage(LibraryContent(kind: .playlists), startIndex: 0, limit: 10)
        #expect(recorder.recorded.count == 2)
        #expect(recorder.recorded.allSatisfy { queryItems($0.url)["ParentId"] == nil })
    }
}
