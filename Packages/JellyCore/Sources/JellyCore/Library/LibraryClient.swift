import Foundation
import JellyfinAPI

public enum LibraryError: Error, Equatable, Sendable {
    case unreachable(URLError.Code)
    /// The token was rejected (expired or revoked). Handling it is P4.6's job.
    case unauthorized
    case httpStatus(Int)
    case invalidResponse
}

/// Reads the user's music library. Starts small: more queries (recent, favorites, search, pagination) arrive with the
/// library screens (P3.3 onward) and the cached repository (P6.3).
public struct LibraryClient: Sendable {
    private let session: UserSession
    private let client: ClientInfo
    private let urlSession: URLSession

    public init(session: UserSession, client: ClientInfo, urlSession: URLSession = .shared) {
        self.session = session
        self.client = client
        self.urlSession = urlSession
    }

    /// Random tracks from the whole library (`/Items?SortBy=Random`).
    public func randomTracks(limit: Int = 20) async throws -> [Track] {
        var components = URLComponents(url: session.serverURL.appendingPathComponent("Items"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "IncludeItemTypes", value: "Audio"),
            URLQueryItem(name: "Recursive", value: "true"),
            URLQueryItem(name: "SortBy", value: "Random"),
            URLQueryItem(name: "Limit", value: String(max(limit, 1))),
            URLQueryItem(name: "Fields", value: "Genres"),
            URLQueryItem(name: "UserId", value: session.userID),
        ]
        guard let url = components?.url else { throw LibraryError.invalidResponse }

        let data = try await send(request(url: url, method: "GET"))
        guard let page = try? JellyfinJSON.decoder().decode(BaseItemDtoQueryResult.self, from: data) else {
            throw LibraryError.invalidResponse
        }
        return (page.items ?? []).tracks
    }

    /// Marks an item as a favorite (`POST /UserFavoriteItems/{id}`) or removes it (`DELETE`).
    public func setFavorite(trackID: String, isFavorite: Bool) async throws {
        guard !trackID.isEmpty,
              var components = URLComponents(url: session.serverURL, resolvingAgainstBaseURL: false)
        else { throw LibraryError.invalidResponse }
        var basePath = components.percentEncodedPath
        while basePath.hasSuffix("/") { basePath.removeLast() }
        components.percentEncodedPath = "\(basePath)/UserFavoriteItems/\(URLEncoding.component(trackID))"
        components.percentEncodedQuery = "userId=\(URLEncoding.component(session.userID))"
        guard let url = components.url else { throw LibraryError.invalidResponse }

        _ = try await send(request(url: url, method: isFavorite ? "POST" : "DELETE"))
    }

    // MARK: Plumbing

    private func request(url: URL, method: String) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(client.authorizationHeader(token: session.accessToken), forHTTPHeaderField: "Authorization")
        return request
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError {
            throw LibraryError.unreachable(error.code)
        }

        guard let http = response as? HTTPURLResponse else { throw LibraryError.invalidResponse }
        switch http.statusCode {
        case 200..<300: return data
        case 401: throw LibraryError.unauthorized
        default: throw LibraryError.httpStatus(http.statusCode)
        }
    }
}
