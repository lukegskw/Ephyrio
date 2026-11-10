import Foundation
import JellyfinAPI
import Testing
@testable import JellyCore

/// Diagnostic (opt-in, like the other live tests): asks the server for the first bytes of one track using each way
/// of presenting the access token, and prints the HTTP status of each. Tokens are never printed.
@MainActor @Suite struct StreamAuthDiagnosticTests {
    @Test(.enabled(if: liveServerAddress != nil, "set JELLYBEAT_LIVE_URL to run against a real server"),
          .timeLimit(.minutes(5)))
    func streamAuthMethods() async throws {
        let address = try #require(liveServerAddress)
        let discovered = try await ServerDiscovery().discover(address)
        print("\n[diag] Server: \(discovered.info.serverName) \(discovered.info.version)")

        let store = InMemorySecretStore()
        let client = try DeviceIdentity.clientInfo(store: store, deviceName: "JellyBeat diagnostic")
        let auth = AuthService(store: store, client: client)
        let challenge = try await auth.startQuickConnect(on: discovered.url)
        print("[diag] Quick Connect code: \(challenge.code)  (approve it in Jellyfin; 2 minutes)\n")
        let session = try await auth.completeQuickConnect(challenge, pollInterval: .seconds(2), timeout: .seconds(120))
        defer { Task { await auth.signOut() } }

        // One real track id.
        var items = try #require(URLComponents(url: session.serverURL.appendingPathComponent("Items"), resolvingAgainstBaseURL: false))
        items.queryItems = [
            URLQueryItem(name: "IncludeItemTypes", value: "Audio"), URLQueryItem(name: "Recursive", value: "true"),
            URLQueryItem(name: "Limit", value: "1"), URLQueryItem(name: "UserId", value: session.userID),
        ]
        var itemsRequest = URLRequest(url: try #require(items.url))
        itemsRequest.setValue(client.authorizationHeader(token: session.accessToken), forHTTPHeaderField: "Authorization")
        let (itemsData, itemsResponse) = try await URLSession.shared.data(for: itemsRequest)
        print("[diag] GET /Items with Authorization header -> \((itemsResponse as? HTTPURLResponse)?.statusCode ?? -1)")
        let trackID = try #require(try jellyfinDecoder().decode(BaseItemDtoQueryResult.self, from: itemsData).items?.first?.id)

        let builder = StreamURLBuilder(session: session, deviceID: client.deviceId)
        let withQueryKey = try #require(builder.url(forTrack: trackID))

        func without(_ names: Set<String>, from url: URL) -> URL {
            var c = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            c.queryItems = c.queryItems?.filter { !names.contains($0.name) }
            return c.url!
        }
        func adding(_ name: String, _ value: String, to url: URL) -> URL {
            var c = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            c.queryItems = (c.queryItems ?? []) + [URLQueryItem(name: name, value: value)]
            return c.url!
        }
        let bare = without(["api_key"], from: withQueryKey)
        let token = session.accessToken

        struct Attempt { let label: String; let url: URL; let headers: [String: String] }
        let attempts = [
            Attempt(label: "1. api_key in the query (what the app does today)", url: withQueryKey, headers: [:]),
            Attempt(label: "2. ApiKey in the query", url: adding("ApiKey", token, to: bare), headers: [:]),
            Attempt(label: "3. Authorization header (MediaBrowser ... Token)", url: bare,
                    headers: ["Authorization": client.authorizationHeader(token: token)]),
            Attempt(label: "4. X-Emby-Token header", url: bare, headers: ["X-Emby-Token": token]),
            Attempt(label: "5. X-MediaBrowser-Token header", url: bare, headers: ["X-MediaBrowser-Token": token]),
            Attempt(label: "6. no token at all (expected 401)", url: bare, headers: [:]),
            Attempt(label: "7. static stream /Audio/{id}/stream?static=true&api_key",
                    url: URL(string: "\(session.serverURL.absoluteString)/Audio/\(trackID)/stream?static=true&api_key=\(token)")!, headers: [:]),
        ]
        for attempt in attempts {
            var request = URLRequest(url: attempt.url)
            request.setValue("bytes=0-1", forHTTPHeaderField: "Range")
            for (name, value) in attempt.headers { request.setValue(value, forHTTPHeaderField: name) }
            do {
                let (body, response) = try await URLSession.shared.data(for: request)
                let http = response as? HTTPURLResponse
                let type = http?.value(forHTTPHeaderField: "Content-Type") ?? "-"
                let note = (http?.statusCode ?? 0) >= 400 ? " body: \(String(decoding: body.prefix(120), as: UTF8.self))" : ""
                print("[diag] \(attempt.label) -> \(http?.statusCode ?? -1) \(type)\(note)")
            } catch {
                print("[diag] \(attempt.label) -> error \(error)")
            }
        }
        print("[diag] done; signing out.")
    }
}
