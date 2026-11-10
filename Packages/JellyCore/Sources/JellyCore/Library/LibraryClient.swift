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

    /// Actual listened-to tracks, rather than album dates (which need not change when a child song plays).
    public func recentlyPlayed(limit: Int = 12) async throws -> [Track] {
        let page = try await items([
            ("IncludeItemTypes", "Audio"), ("SortBy", "DatePlayed"), ("SortOrder", "Descending"),
            ("IsPlayed", "true"), ("Limit", String(shelfLimit(limit)))
        ])
        return unique((page.items ?? []).tracks)
    }

    public func recentlyAddedAlbums(limit: Int = 12) async throws -> [Album] {
        let data = try await read(path: "/Items/Latest", query: [
            ("IncludeItemTypes", "MusicAlbum"), ("GroupItems", "false"), ("Limit", String(shelfLimit(limit)))
        ])
        guard let values = try? JellyfinJSON.decoder().decode([BaseItemDto].self, from: data) else {
            throw LibraryError.invalidResponse
        }
        return unique(values.albums)
    }

    public func favoriteMusic(limit: Int = 16) async throws -> [HomeFavorite] {
        let page = try await items([
            ("IncludeItemTypes", "Audio,MusicAlbum,MusicArtist"), ("IsFavorite", "true"),
            ("SortBy", "SortName"), ("SortOrder", "Ascending"), ("Limit", String(shelfLimit(limit)))
        ])
        return unique((page.items ?? []).compactMap { item in
            if let track = Track(item) { return HomeFavorite.track(track) }
            if let album = Album(item) { return HomeFavorite.album(album) }
            if let artist = Artist(item) { return HomeFavorite.artist(artist) }
            return nil
        })
    }

    public func randomAlbums(limit: Int = 12) async throws -> [Album] {
        let page = try await items([
            ("IncludeItemTypes", "MusicAlbum"), ("SortBy", "Random"), ("Limit", String(shelfLimit(limit)))
        ])
        return unique((page.items ?? []).albums)
    }

    /// Artist weights are summed from a bounded sample of the user's most-played songs. Names without ids cannot
    /// seed InstantMix, so they are omitted. This is a recommendation seed list, not an all-time listening chart.
    public func frequentArtists(limit: Int = 6) async throws -> [Artist] {
        let page = try await items([
            ("IncludeItemTypes", "Audio"), ("IsPlayed", "true"), ("SortBy", "PlayCount"),
            ("SortOrder", "Descending"), ("Limit", "200")
        ])
        var scores: [String: (name: String, count: Int)] = [:]
        for track in unique((page.items ?? []).tracks) {
            for artist in unique(track.artists) {
                let previous = scores[artist.id]?.count ?? 0
                let (sum, overflow) = previous.addingReportingOverflow(max(track.playCount, 1))
                scores[artist.id] = (artist.name, overflow ? Int.max : sum)
            }
        }
        return scores.sorted { left, right in
            left.value.count == right.value.count ? left.key < right.key : left.value.count > right.value.count
        }.prefix(shelfLimit(limit)).map { id, value in
            Artist(id: id, name: value.name, image: ImageRef(itemID: id))
        }
    }

    public func instantMix(itemID: String, limit: Int = 50) async throws -> [Track] {
        guard !itemID.isEmpty else { throw LibraryError.invalidResponse }
        let page = try await page(path: "/Items/\(URLEncoding.component(itemID))/InstantMix", query: [
            ("Limit", String(min(max(limit, 1), 200)))
        ])
        return unique((page.items ?? []).tracks)
    }

    /// Read every page, in disc/track order, so playing an album never silently drops its later tracks.
    public func albumTracks(albumID: String) async throws -> [Track] {
        guard !albumID.isEmpty else { throw LibraryError.invalidResponse }
        var offset = 0
        var tracks: [Track] = []
        var seen = Set<String>()
        while true {
            try Task.checkCancellation()
            let page = try await items([
                ("ParentId", albumID), ("IncludeItemTypes", "Audio"),
                ("SortBy", "ParentIndexNumber,IndexNumber,SortName"), ("SortOrder", "Ascending"),
                ("StartIndex", String(offset)), ("Limit", "200")
            ])
            let raw = page.items ?? []
            let added = raw.tracks.filter { seen.insert($0.id).inserted }
            tracks.append(contentsOf: added)
            offset += raw.count
            if raw.isEmpty || (page.totalRecordCount.map { offset >= $0 } ?? (raw.count < 200)) { break }
            // A server ignoring StartIndex must not keep the client fetching the same page forever.
            guard !added.isEmpty else { throw LibraryError.invalidResponse }
        }
        return tracks
    }

    /// Independent shelves load concurrently. A failed shelf is distinguished from a successfully empty shelf so
    /// the Home model can keep its previous value rather than erase useful cached music.
    public func home() async throws -> HomeLoadResult {
        async let recent = try? recentlyPlayed()
        async let added = try? recentlyAddedAlbums()
        async let favorites = try? favoriteMusic()
        async let mixes = try? frequentArtists()
        async let random = try? randomAlbums()
        let values = await (recent, added, favorites, mixes, random)
        try Task.checkCancellation()
        var failures = Set<HomeSection>()
        if values.0 == nil { failures.insert(.recentlyPlayed) }
        if values.1 == nil { failures.insert(.recentlyAdded) }
        if values.2 == nil { failures.insert(.favorites) }
        if values.3 == nil { failures.insert(.mixes) }
        if values.4 == nil { failures.insert(.randomAlbums) }
        return HomeLoadResult(snapshot: HomeSnapshot(
            recentlyPlayed: values.0 ?? [], recentlyAdded: values.1 ?? [], favorites: values.2 ?? [],
            mixes: values.3 ?? [], randomAlbums: values.4 ?? []), failedSections: failures)
    }

    private func shelfLimit(_ limit: Int) -> Int { min(max(limit, 1), 50) }

    private func unique<T: Identifiable>(_ values: [T]) -> [T] {
        var seen = Set<T.ID>()
        return values.filter { seen.insert($0.id).inserted }
    }

    private func items(_ query: [(String, String)]) async throws -> BaseItemDtoQueryResult {
        try await page(path: "/Items", query: [("Recursive", "true")] + query)
    }

    private func page(path: String, query: [(String, String)]) async throws -> BaseItemDtoQueryResult {
        let data = try await read(path: path, query: query)
        guard let page = try? JellyfinJSON.decoder().decode(BaseItemDtoQueryResult.self, from: data) else {
            throw LibraryError.invalidResponse
        }
        return page
    }

    private func read(path: String, query: [(String, String)]) async throws -> Data {
        guard let url = requester.url(path: path, query: query + [
            ("UserId", requester.session.userID), ("Fields", "Genres"),
            ("EnableUserData", "true"), ("EnableImages", "true")
        ]) else { throw LibraryError.invalidResponse }
        return try await requester.send(requester.request(url: url, method: "GET"))
    }

    /// Marks an item as a favorite (`POST /UserFavoriteItems/{id}`) or removes it (`DELETE`).
    public func setFavorite(trackID: String, isFavorite: Bool) async throws {
        guard !trackID.isEmpty,
              let url = requester.url(path: "/UserFavoriteItems/\(URLEncoding.component(trackID))", query: [("userId", requester.session.userID)])
        else { throw LibraryError.invalidResponse }
        try await requester.send(requester.request(url: url, method: isFavorite ? "POST" : "DELETE"))
    }
}
