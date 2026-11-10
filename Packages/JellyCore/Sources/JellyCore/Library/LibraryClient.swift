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
    private let requester: AuthenticatedRequester

    public init(session: UserSession, client: ClientInfo, urlSession: URLSession = .shared) {
        requester = AuthenticatedRequester(session: session, client: client, urlSession: urlSession)
    }

    /// Random tracks from the whole library (`/Items?SortBy=Random`).
    public func randomTracks(limit: Int = 20) async throws -> [Track] {
        guard let url = requester.url(path: "/Items", query: [
            ("IncludeItemTypes", "Audio"),
            ("Recursive", "true"),
            ("SortBy", "Random"),
            ("Limit", String(max(limit, 1))),
            ("Fields", "Genres"),
            ("UserId", requester.session.userID),
        ]) else { throw LibraryError.invalidResponse }

        let data = try await requester.send(requester.request(url: url, method: "GET"))
        guard let page = try? JellyfinJSON.decoder().decode(BaseItemDtoQueryResult.self, from: data) else {
            throw LibraryError.invalidResponse
        }
        return (page.items ?? []).tracks
    }

    /// Marks an item as a favorite (`POST /UserFavoriteItems/{id}`) or removes it (`DELETE`).
    public func setFavorite(trackID: String, isFavorite: Bool) async throws {
        guard !trackID.isEmpty,
              let url = requester.url(path: "/UserFavoriteItems/\(URLEncoding.component(trackID))", query: [("userId", requester.session.userID)])
        else { throw LibraryError.invalidResponse }
        try await requester.send(requester.request(url: url, method: isFavorite ? "POST" : "DELETE"))
    }
}
