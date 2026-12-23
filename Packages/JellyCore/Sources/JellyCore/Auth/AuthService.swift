import Foundation
import Observation

/// A signed-in user on one server. The password is never stored: only this token-bearing session.
public struct UserSession: Codable, Sendable, Equatable, Hashable {
    public let serverURL: URL
    public let serverID: String
    public let userID: String
    public let userName: String
    public let accessToken: String
}

public enum AuthError: Error, Sendable, Equatable {
    case invalidCredentials
    case unreachable(URLError.Code)
    case httpStatus(Int)
    /// The server answered 2xx but not with a usable authentication result.
    case invalidResponse
    /// The Keychain refused to save the session.
    case storageFailed
    /// Quick Connect is turned off on this server (or the server is too old to have it).
    case quickConnectDisabled
    /// The Quick Connect code expired, was rejected, or nobody approved it in time.
    case quickConnectExpired
}

/// A pending Quick Connect login: show `code` to the user, who approves it from an already signed-in
/// Jellyfin client (Settings, Quick Connect). `secret` stays inside the app and must never be shown or logged.
public struct QuickConnectChallenge: Sendable, Equatable {
    public let serverURL: URL
    public let code: String
    let secret: String
}

/// Username/password login against Jellyfin, with the session kept in the secret store (Keychain).
///
/// One instance per process; UI and CarPlay observe `session`. Restores a stored session on init, so the
/// token survives relaunches.
@MainActor @Observable
public final class AuthService {
    static let sessionKey = "session"
    static let sessionsKey = "sessions.v1"
    static let activeKey = "activeSessionKey.v1"

    public private(set) var session: UserSession?
    public private(set) var sessions: [UserSession] = []
    public var isSignedIn: Bool { session != nil }
    /// True after the server rejected the stored token: the user did not sign out, the sign-in simply stopped working. The
    /// sign-in screens (phone and car) say so until the next successful sign-in.
    public private(set) var sessionExpired = false

    @ObservationIgnored private let store: SecretStore
    @ObservationIgnored private let urlSession: URLSession
    @ObservationIgnored private let client: ClientInfo

    public init(store: SecretStore, client: ClientInfo, urlSession: URLSession = .shared) {
        self.store = store
        self.client = client
        self.urlSession = urlSession
        if let data = try? store.data(for: Self.sessionsKey) {
            if let decoded = try? JSONDecoder().decode([UserSession].self, from: data) {
                sessions = decoded
                let active = (try? store.data(for: Self.activeKey)).flatMap(Self.decodeActiveKey)
                session = active.flatMap { key in decoded.first { AccountScope.key($0) == key } } ?? decoded.first
            } else {
                try? store.remove(Self.sessionsKey)
                try? store.remove(Self.activeKey)
                try? store.remove(Self.sessionKey)
            }
        } else if let data = try? store.data(for: Self.sessionKey) {
            if let legacy = try? JSONDecoder().decode(UserSession.self, from: data) {
                sessions = [legacy]
                session = legacy
                try? store.set(JSONEncoder().encode(sessions), for: Self.sessionsKey)
                try? store.set(Data(AccountScope.key(legacy).utf8), for: Self.activeKey)
            } else {
                try? store.remove(Self.sessionKey)
            }
        }
    }

    private static func decodeActiveKey(_ data: Data) -> String? {
        if let decoded = try? JSONDecoder().decode(String.self, from: data), !decoded.isEmpty { return decoded }
        guard let raw = String(data: data, encoding: .utf8), !raw.isEmpty else { return nil }
        return raw
    }

    // MARK: Sign in

    @discardableResult
    public func signIn(to server: URL, username: String, password: String, activate: Bool = true) async throws -> UserSession {
        var request = URLRequest(url: server.appendingPathComponent("Users/AuthenticateByName"))
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(client.authorizationHeader(), forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(Credentials(username: username, password: password))

        let (data, status) = try await send(request)
        switch status {
        case 200..<300: break
        case 401: throw AuthError.invalidCredentials
        default: throw AuthError.httpStatus(status)
        }
        return try completeSignIn(data: data, server: server, activate: activate)
    }

    /// Decodes an `AuthenticationResult`, persists the session and publishes it.
    private func completeSignIn(data: Data, server: URL, activate: Bool) throws -> UserSession {
        guard let result = try? JSONDecoder().decode(AuthenticationResult.self, from: data),
              !result.accessToken.isEmpty, !result.user.id.isEmpty
        else { throw AuthError.invalidResponse }

        let newSession = UserSession(
            serverURL: server,
            serverID: result.serverId ?? "",
            userID: result.user.id,
            userName: result.user.name,
            accessToken: result.accessToken
        )
        var updated = sessions
        let key = AccountScope.key(newSession)
        if let index = updated.firstIndex(where: { AccountScope.key($0) == key }) {
            updated[index] = newSession
        } else {
            updated.append(newSession)
        }
        do {
            try store.set(JSONEncoder().encode(updated), for: Self.sessionsKey)
            if activate {
                try store.set(JSONEncoder().encode(newSession), for: Self.sessionKey)
                try store.set(Data(key.utf8), for: Self.activeKey)
            }
        } catch {
            throw AuthError.storageFailed
        }
        sessions = updated
        if activate {
            session = newSession
            sessionExpired = false
        }
        return newSession
    }

    // MARK: Quick Connect

    /// Whether the server offers Quick Connect. Older servers without the endpoint answer 404: that is "no".
    public func isQuickConnectEnabled(on server: URL) async throws -> Bool {
        var request = URLRequest(url: server.appendingPathComponent("QuickConnect/Enabled"))
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, status) = try await send(request)
        switch status {
        case 200..<300: return (try? JSONDecoder().decode(Bool.self, from: data)) ?? false
        case 404: return false
        default: throw AuthError.httpStatus(status)
        }
    }

    /// Step 1: asks the server for a code to show to the user.
    public func startQuickConnect(on server: URL) async throws -> QuickConnectChallenge {
        guard try await isQuickConnectEnabled(on: server) else { throw AuthError.quickConnectDisabled }

        var request = URLRequest(url: server.appendingPathComponent("QuickConnect/Initiate"))
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(client.authorizationHeader(), forHTTPHeaderField: "Authorization")

        let (data, status) = try await send(request)
        switch status {
        case 200..<300: break
        case 401: throw AuthError.quickConnectDisabled
        default: throw AuthError.httpStatus(status)
        }
        guard let state = try? JSONDecoder().decode(QuickConnectState.self, from: data),
              !state.secret.isEmpty, !state.code.isEmpty
        else { throw AuthError.invalidResponse }
        return QuickConnectChallenge(serverURL: server, code: state.code, secret: state.secret)
    }

    /// Step 2: polls until the user approves the code, then signs in. Cancel the surrounding `Task` to stop
    /// (for example when the user leaves the screen); that throws `CancellationError` and changes nothing.
    ///
    /// - Throws: `quickConnectExpired` on timeout or when the server forgets the code; the underlying error
    ///   after 3 consecutive network failures (a single blip while polling is tolerated).
    @discardableResult
    public func completeQuickConnect(
        _ challenge: QuickConnectChallenge,
        pollInterval: Duration = .seconds(3),
        timeout: Duration = .seconds(300),
        activate: Bool = true
    ) async throws -> UserSession {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        var consecutiveFailures = 0

        while true {
            do {
                if try await isQuickConnectApproved(challenge) { break }
                consecutiveFailures = 0
            } catch let error as AuthError {
                switch error {
                case .quickConnectExpired, .invalidResponse: throw error
                default:
                    consecutiveFailures += 1
                    if consecutiveFailures >= 3 { throw error }
                }
            }
            guard clock.now < deadline else { throw AuthError.quickConnectExpired }
            try await Task.sleep(for: pollInterval)
        }
        return try await authenticate(with: challenge, activate: activate)
    }

    private func isQuickConnectApproved(_ challenge: QuickConnectChallenge) async throws -> Bool {
        var components = URLComponents(
            url: challenge.serverURL.appendingPathComponent("QuickConnect/Connect"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "secret", value: challenge.secret)]
        guard let url = components?.url else { throw AuthError.invalidResponse }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, status) = try await send(request)
        switch status {
        case 200..<300: break
        case 401, 404: throw AuthError.quickConnectExpired
        default: throw AuthError.httpStatus(status)
        }
        guard let progress = try? JSONDecoder().decode(QuickConnectProgress.self, from: data) else {
            throw AuthError.invalidResponse
        }
        return progress.authenticated
    }

    private func authenticate(with challenge: QuickConnectChallenge, activate: Bool) async throws -> UserSession {
        var request = URLRequest(url: challenge.serverURL.appendingPathComponent("Users/AuthenticateWithQuickConnect"))
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(client.authorizationHeader(), forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(["Secret": challenge.secret])

        let (data, status) = try await send(request)
        switch status {
        case 200..<300: break
        case 400, 401, 404: throw AuthError.quickConnectExpired
        default: throw AuthError.httpStatus(status)
        }
        return try completeSignIn(data: data, server: challenge.serverURL, activate: activate)
    }

    // MARK: Sign out

    /// Ends the session locally, and tells the server on a best-effort basis (offline sign-out still works).
    /// The device id is kept: it identifies the install, not the user.
    public func signOut() async {
        guard let current = session else { return }
        sessions.removeAll { AccountScope.key($0) == AccountScope.key(current) }
        session = sessions.first
        persistCurrentSelection()

        var request = URLRequest(url: current.serverURL.appendingPathComponent("Sessions/Logout"))
        request.httpMethod = "POST"
        request.timeoutInterval = 5
        request.setValue(client.authorizationHeader(token: current.accessToken), forHTTPHeaderField: "Authorization")
        _ = try? await send(request)
    }

    public func switchSession(to target: UserSession) {
        guard let matched = sessions.first(where: { AccountScope.key($0) == AccountScope.key(target) }) else { return }
        session = matched
        sessionExpired = false
        try? store.set(JSONEncoder().encode(matched), for: Self.sessionKey)
        try? store.set(Data(AccountScope.key(matched).utf8), for: Self.activeKey)
    }

    public func removeSession(_ target: UserSession) async {
        let key = AccountScope.key(target)
        if let current = session, AccountScope.key(current) == key {
            await signOut()
            return
        }
        guard let matched = sessions.first(where: { AccountScope.key($0) == key }) else { return }
        sessions.removeAll { AccountScope.key($0) == key }
        if let data = try? JSONEncoder().encode(sessions) {
            try? store.set(data, for: Self.sessionsKey)
        }
        var request = URLRequest(url: matched.serverURL.appendingPathComponent("Sessions/Logout"))
        request.httpMethod = "POST"
        request.timeoutInterval = 5
        request.setValue(client.authorizationHeader(token: matched.accessToken), forHTTPHeaderField: "Authorization")
        _ = try? await send(request)
    }

    private func persistCurrentSelection() {
        if let data = try? JSONEncoder().encode(sessions) {
            try? store.set(data, for: Self.sessionsKey)
        }
        if let session {
            try? store.set(JSONEncoder().encode(session), for: Self.sessionKey)
            try? store.set(Data(AccountScope.key(session).utf8), for: Self.activeKey)
        } else {
            try? store.remove(Self.sessionKey)
            try? store.remove(Self.activeKey)
        }
    }

    /// The server rejected the token: end the session locally and remember why. No request is made, the token is no
    /// good. (A manual sign-out is `signOut()`.)
    public func expireSession() {
        guard let current = session else { return }
        sessions.removeAll { AccountScope.key($0) == AccountScope.key(current) }
        if let data = try? JSONEncoder().encode(sessions) {
            try? store.set(data, for: Self.sessionsKey)
        }
        try? store.remove(Self.activeKey)
        try? store.remove(Self.sessionKey)
        sessionExpired = true
        session = nil
    }

    // MARK: Networking

    private func send(_ request: URLRequest) async throws -> (Data, Int) {
        do {
            let (data, response) = try await urlSession.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }
            return (data, http.statusCode)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError {
            throw AuthError.unreachable(error.code)
        }
    }

    // MARK: Wire types

    /// The poll only needs the flag; do not require the other fields to be echoed back.
    private struct QuickConnectProgress: Decodable {
        let authenticated: Bool
        enum CodingKeys: String, CodingKey { case authenticated = "Authenticated" }
    }

    private struct QuickConnectState: Decodable {
        let authenticated: Bool
        let secret: String
        let code: String
        enum CodingKeys: String, CodingKey { case authenticated = "Authenticated", secret = "Secret", code = "Code" }
    }

    private struct Credentials: Encodable {
        let username: String
        let password: String
        enum CodingKeys: String, CodingKey { case username = "Username", password = "Pw" }
    }

    private struct AuthenticationResult: Decodable {
        struct User: Decodable {
            let id: String
            let name: String
            enum CodingKeys: String, CodingKey { case id = "Id", name = "Name" }
        }
        let user: User
        let accessToken: String
        let serverId: String?
        enum CodingKeys: String, CodingKey { case user = "User", accessToken = "AccessToken", serverId = "ServerId" }
    }
}
