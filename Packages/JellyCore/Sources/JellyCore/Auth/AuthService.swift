import Foundation
import Observation

/// A signed-in user on one server. The password is never stored: only this token-bearing session.
public struct UserSession: Codable, Sendable, Equatable {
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
}

/// Username/password login against Jellyfin, with the session kept in the secret store (Keychain).
///
/// One instance per process; UI and CarPlay observe `session`. Restores a stored session on init, so the
/// token survives relaunches.
@MainActor @Observable
public final class AuthService {
    static let sessionKey = "session"

    public private(set) var session: UserSession?
    public var isSignedIn: Bool { session != nil }

    @ObservationIgnored private let store: SecretStore
    @ObservationIgnored private let urlSession: URLSession
    @ObservationIgnored private let client: ClientInfo

    public init(store: SecretStore, client: ClientInfo, urlSession: URLSession = .shared) {
        self.store = store
        self.client = client
        self.urlSession = urlSession
        self.session = Self.loadSession(from: store)
    }

    /// A stored session that cannot be decoded is dropped, which signs the user out cleanly.
    private static func loadSession(from store: SecretStore) -> UserSession? {
        guard let data = try? store.data(for: sessionKey) else { return nil }
        if let session = try? JSONDecoder().decode(UserSession.self, from: data) { return session }
        try? store.remove(sessionKey)
        return nil
    }

    // MARK: Sign in

    @discardableResult
    public func signIn(to server: URL, username: String, password: String) async throws -> UserSession {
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
        do {
            try store.set(JSONEncoder().encode(newSession), for: Self.sessionKey)
        } catch {
            throw AuthError.storageFailed
        }
        session = newSession
        return newSession
    }

    // MARK: Sign out

    /// Ends the session locally, and tells the server on a best-effort basis (offline sign-out still works).
    /// The device id is kept: it identifies the install, not the user.
    public func signOut() async {
        guard let current = session else { return }
        session = nil
        try? store.remove(Self.sessionKey)

        var request = URLRequest(url: current.serverURL.appendingPathComponent("Sessions/Logout"))
        request.httpMethod = "POST"
        request.timeoutInterval = 5
        request.setValue(client.authorizationHeader(token: current.accessToken), forHTTPHeaderField: "Authorization")
        _ = try? await send(request)
    }

    // MARK: Networking

    private func send(_ request: URLRequest) async throws -> (Data, Int) {
        do {
            let (data, response) = try await urlSession.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }
            return (data, http.statusCode)
        } catch let error as URLError {
            throw AuthError.unreachable(error.code)
        }
    }

    // MARK: Wire types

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
