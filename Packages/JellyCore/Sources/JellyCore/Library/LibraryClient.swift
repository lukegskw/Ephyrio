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
    private var repository: LibraryRepository?
    public let musicLibraryID: String?
    public func cached(using repository: LibraryRepository) -> Self { var value = self; value.repository = repository; return value }
    public func withoutCache() -> Self { var value = self; value.repository = nil; return value }

    /// - Parameter onUnauthorized: called when the server rejects the session's token (an expired or revoked sign-in).
    public init(session: UserSession, client: ClientInfo, urlSession: URLSession = .shared,
                onUnauthorized: (@Sendable (UserSession) -> Void)? = nil,
                musicLibraryID: String? = nil) {
        requester = AuthenticatedRequester(session: session, client: client, urlSession: urlSession, onUnauthorized: onUnauthorized)
        self.musicLibraryID = musicLibraryID.flatMap { $0.isEmpty ? nil : $0 }
    }

    private init(requester: AuthenticatedRequester, repository: LibraryRepository?, musicLibraryID: String?) {
        self.requester = requester
        self.repository = repository
        self.musicLibraryID = musicLibraryID
    }

    public func scoped(toLibrary libraryID: String?) -> Self {
        Self(requester: requester, repository: nil, musicLibraryID: libraryID.flatMap { $0.isEmpty ? nil : $0 })
    }

    private func libraryParentQuery() -> [(String, String)] {
        musicLibraryID.flatMap { $0.isEmpty ? nil : [("ParentId", $0)] } ?? []
    }

    public func musicLibraries() async throws -> [MusicLibrary] {
        guard let url = requester.url(path: "/UserViews", query: [("userId", requester.session.userID)]) else {
            throw LibraryError.invalidResponse
        }
        let data = try await requester.send(requester.request(url: url, method: "GET"))
        guard let result = try? JellyfinJSON.decoder().decode(BaseItemDtoQueryResult.self, from: data) else {
            throw LibraryError.invalidResponse
        }
        return (result.items ?? []).compactMap { dto -> MusicLibrary? in
            guard dto.collectionType == .music, let id = dto.id, !id.isEmpty,
                  let name = dto.name, !name.isEmpty else { return nil }
            return MusicLibrary(id: id, name: name)
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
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
        ] + libraryParentQuery()) else { throw LibraryError.invalidResponse }

        let data = try await requester.send(requester.request(url: url, method: "GET"))
        guard let page = try? JellyfinJSON.decoder().decode(BaseItemDtoQueryResult.self, from: data) else {
            throw LibraryError.invalidResponse
        }
        return (page.items ?? []).tracks
    }

    public func tracks(ids: [String]) async throws -> [Track] {
        let requested = ids.filter { !$0.isEmpty }
        guard !requested.isEmpty else { return [] }
        var seen = Set<String>()
        let uniqueIDs = requested.filter { seen.insert($0).inserted }
        var byID: [String: Track] = [:]
        for start in stride(from: 0, to: uniqueIDs.count, by: 100) {
            try Task.checkCancellation()
            let chunk = uniqueIDs[start..<min(start + 100, uniqueIDs.count)]
            let page = try await items([
                ("IncludeItemTypes", "Audio"),
                ("Ids", chunk.joined(separator: ",")),
            ])
            for track in (page.items ?? []).tracks {
                byID[track.id] = track
            }
        }
        return requested.compactMap { byID[$0] }
    }

    /// Actual listened-to tracks, rather than album dates (which need not change when a child song plays).
    /// Over-fetches so keeping only the latest played track per album still fills `limit` shelves.
    public func recentlyPlayed(limit: Int = 12) async throws -> [Track] {
        let target = shelfLimit(limit)
        let fetchLimit = min(max(target * 6, 50), 200)
        let page = try await items([
            ("IncludeItemTypes", "Audio"), ("SortBy", "DatePlayed"), ("SortOrder", "Descending"),
            ("IsPlayed", "true"), ("Limit", String(fetchLimit))
        ] + libraryParentQuery())
        return Self.latestTrackPerAlbum(unique((page.items ?? []).tracks), limit: target)
    }

    static func latestTrackPerAlbum(_ tracks: [Track], limit: Int) -> [Track] {
        var seenAlbums = Set<String>()
        var result: [Track] = []
        for track in tracks {
            if let albumID = track.album?.id, !albumID.isEmpty {
                guard seenAlbums.insert(albumID).inserted else { continue }
            }
            result.append(track)
            if result.count == limit { break }
        }
        return result
    }

    public func recentlyAddedAlbums(limit: Int = 12) async throws -> [Album] {
        let data = try await read(path: "/Items/Latest", query: [
            ("IncludeItemTypes", "MusicAlbum"), ("GroupItems", "false"), ("Limit", String(shelfLimit(limit)))
        ] + libraryParentQuery())
        guard let values = try? JellyfinJSON.decoder().decode([BaseItemDto].self, from: data) else {
            throw LibraryError.invalidResponse
        }
        return unique(values.albums)
    }

    public func favoriteMusic(limit: Int = 16) async throws -> [HomeFavorite] {
        let page = try await items([
            ("IncludeItemTypes", "Audio,MusicAlbum,MusicArtist"), ("IsFavorite", "true"),
            ("SortBy", "SortName"), ("SortOrder", "Ascending"), ("Limit", String(shelfLimit(limit)))
        ] + libraryParentQuery())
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
        ] + libraryParentQuery())
        return unique((page.items ?? []).albums)
    }

    /// Artist weights are summed from a bounded sample of the user's most-played songs. Names without ids cannot
    /// seed InstantMix, so they are omitted. This is a recommendation seed list, not an all-time listening chart.
    public func frequentArtists(limit: Int = 6) async throws -> [Artist] {
        let page = try await items([
            ("IncludeItemTypes", "Audio"), ("IsPlayed", "true"), ("SortBy", "PlayCount"),
            ("SortOrder", "Descending"), ("Limit", "200")
        ] + libraryParentQuery())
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

    /// Artists to start mixes from: random album artists of the library, so they are not the same ones the user plays
    /// most. Each call gives different ones (the server shuffles).
    public func discoverArtists(limit: Int = 30) async throws -> [Artist] {
        let page = try await page(path: "/Artists/AlbumArtists", query: [
            ("SortBy", "Random"), ("Limit", String(shelfLimit(limit))), ("Fields", "ItemCounts")
        ] + libraryParentQuery())
        return unique((page.items ?? []).compactMap(Artist.init))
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
        if let repository { let raw = withoutCache(); return try await repository.value(key: "album.\(albumID)") { try await raw.albumTracks(albumID: albumID) } }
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

    /// Every song credited to the artist, in album/disc/track order, every page.
    public func artistTracks(artistID: String) async throws -> [Track] {
        if let repository { let raw = withoutCache(); return try await repository.value(key: "artistTracks.\(artistID)") { try await raw.artistTracks(artistID: artistID) } }
        guard !artistID.isEmpty else { throw LibraryError.invalidResponse }
        var offset = 0
        var tracks: [Track] = []
        var seen = Set<String>()
        var pages = 0
        while true {
            try Task.checkCancellation()
            let page = try await items([
                ("IncludeItemTypes", "Audio"), ("ArtistIds", artistID),
                ("SortBy", "Album,ParentIndexNumber,IndexNumber,SortName"), ("SortOrder", "Ascending"),
                ("StartIndex", String(offset)), ("Limit", "200")
            ])
            let raw = page.items ?? []
            let added = raw.tracks.filter { seen.insert($0.id).inserted }
            tracks.append(contentsOf: added)
            offset += raw.count
            if raw.isEmpty || (page.totalRecordCount.map { offset >= $0 } ?? (raw.count < 200)) { break }
            // A server ignoring StartIndex must not keep the client fetching the same page for ever.
            guard !added.isEmpty else { throw LibraryError.invalidResponse }
            pages += 1
            guard pages < 200 else { throw LibraryError.invalidResponse }
        }
        return tracks
    }

    // MARK: Browsing the library

    /// One window of a library list, with the total size of the list. `limit` is capped to what a server handles well.
    public func libraryPage(_ content: LibraryContent, startIndex: Int, limit: Int) async throws -> LibraryPage {
        if let repository {
            let raw = withoutCache()
            return try await repository.page(content, start: startIndex, limit: limit) { try await raw.libraryPage(content, startIndex: startIndex, limit: limit) }
        }
        let start = max(startIndex, 0)
        let result = try await browse(content, extra: [
            ("SortBy", content.serverSortBy), ("SortOrder", content.sort.serverSortOrder),
            ("StartIndex", String(start)), ("Limit", String(min(max(limit, 1), 500))),
        ])
        let raw = result.items ?? []
        // Rows that cannot become a model stay as empty slots: dropping them would shift every later position.
        let items: [LibraryEntry?] = raw.map { dto in
            switch content.kind {
            case .albums: Album(dto).map(LibraryEntry.album)
            case .artists: Artist(dto).map(LibraryEntry.artist)
            case .tracks: Track(dto).map(LibraryEntry.track)
            case .playlists: Playlist(dto).map(LibraryEntry.playlist)
            case .genres: Genre(dto).map(LibraryEntry.genre)
            }
        }
        return LibraryPage(items: items, startIndex: start, totalCount: max(result.totalRecordCount ?? (start + raw.count), start + raw.count))
    }

    /// Raw sync pages use the server's last-save filter only on endpoints that support it.
    public func syncPage(kind: LibraryKind, start: Int, limit: Int, since: Date?) async throws -> LibrarySyncPage {
        guard let since, kind == .tracks || kind == .albums else { return try await syncPageRaw(kind: kind, start: start, limit: limit, since: nil) }
        async let metadata = syncPageRaw(kind: kind, start: start, limit: limit, since: since)
        async let user = syncPageRaw(kind: kind, start: start, limit: limit, since: since, userChanges: true)
        let (m, u) = try await (metadata, user)
        var seen = Set<String>()
        let items = (u.items + m.items).filter { seen.insert($0.entry.id).inserted }
        return LibrarySyncPage(items: items, rawCount: max(m.rawCount, u.rawCount), total: max(m.total, u.total))
    }
    private func syncPageRaw(kind: LibraryKind, start: Int, limit: Int, since: Date?, userChanges: Bool = false) async throws -> LibrarySyncPage {
        var query = [("StartIndex", String(start)), ("Limit", String(limit)), ("SortBy", kind == .tracks ? "Name" : "SortName"),
                     ("SortOrder", "Ascending"), ("Fields", "DateCreated,SortName")]
        if let since, kind == .tracks || kind == .albums { query.append((userChanges ? "MinDateLastSavedForUser" : "MinDateLastSaved", since.ISO8601Format())) }
        let result = try await browse(LibraryContent(kind: kind), extra: query)
        let raw = result.items ?? []
        let values = raw.compactMap { dto -> LibrarySyncEntry? in
            let entry: LibraryEntry?
            switch kind {
            case .tracks: entry = Track(dto).map(LibraryEntry.track)
            case .albums: entry = Album(dto).map(LibraryEntry.album)
            case .artists: entry = Artist(dto).map(LibraryEntry.artist)
            case .playlists: entry = Playlist(dto).map(LibraryEntry.playlist)
            case .genres: entry = Genre(dto).map(LibraryEntry.genre)
            }
            return entry.map { LibrarySyncEntry(entry: $0, sortName: kind == .tracks ? $0.name : dto.sortName, created: dto.dateCreated) }
        }
        return LibrarySyncPage(items: values, rawCount: raw.count, total: result.totalRecordCount ?? (start + raw.count + (raw.count >= limit ? 1 : 0)))
    }

    /// Position, in the list ordered by name, of the first row whose name sorts at or after `letter`: the number of
    /// rows that sort before it. "#" is the start of the list and needs no request. Names (and the letters) compare
    /// the way the server sorts them.
    public func libraryOffset(_ content: LibraryContent, before letter: Character) async throws -> Int {
        guard content.supportsLetterIndex else { throw LibraryError.invalidResponse }
        if let repository, let offset = try await repository.offset(content, letter: letter) { return offset }
        if letter == "#" { return 0 }
        // For songs the server's `NameLessThan` does not compare the title (a real Jellyfin 12.4 answered "7751 of 7752
        // songs sort before B"), so the position is found by bisecting the list itself, which is what the user scrolls.
        if content.kind == .tracks { return try await trackOffset(content, before: letter) }
        let result = try await browse(content, extra: [
            ("NameLessThan", String(letter).uppercased()), ("StartIndex", "0"), ("Limit", "1"),
        ])
        guard let total = result.totalRecordCount else { throw LibraryError.invalidResponse }
        return max(total, 0)
    }

    /// Looks for the first position whose title sorts at or after `letter`, in list order (see `libraryOffset`).
    /// Each round asks 8 positions at once and keeps the stretch that holds the answer, so 7 752 songs take about
    /// 3 rounds, and a stretch of up to 100 rows is read in one request. A few rows the server sorts out of place at the
    /// very end of a list can only move the answer for a letter that no song starts with.
    private func trackOffset(_ content: LibraryContent, before letter: Character) async throws -> Int {
        let target = String(letter).uppercased()
        func precedes(_ entry: LibraryEntry??) -> Bool {
            // A row that could not become a song counts as "before": it keeps the search moving.
            guard case .some(.some(.track(let track))) = entry else { return true }
            return Self.titleKey(track.title) < target
        }
        var low = 0
        var high = try await libraryPage(content, startIndex: 0, limit: 1).totalCount
        let probes = 8
        while high - low > 100 {
            try Task.checkCancellation()
            let span = high - low
            let positions = (1...probes).map { low + span * $0 / (probes + 1) }
            let answers: [(Int, Bool)] = try await withThrowingTaskGroup(of: (Int, Bool).self) { group in
                for position in positions {
                    group.addTask { (position, precedes(try await self.libraryPage(content, startIndex: position, limit: 1).items.first)) }
                }
                return try await group.reduce(into: []) { $0.append($1) }.sorted { $0.0 < $1.0 }
            }
            if let firstAfter = answers.firstIndex(where: { !$0.1 }) {
                high = answers[firstAfter].0
                if firstAfter > 0 { low = answers[firstAfter - 1].0 + 1 }
            } else {
                low = answers[answers.count - 1].0 + 1
            }
        }
        guard high > low else { return low }
        let rows = try await libraryPage(content, startIndex: low, limit: high - low).items
        return low + (rows.firstIndex { !precedes($0) } ?? rows.count)
    }

    /// How a title is compared with a letter: no case, no accents, no surrounding spaces.
    static func titleKey(_ title: String) -> String {
        title.trimmingCharacters(in: .whitespaces).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).uppercased()
    }

    // MARK: Search

    /// Songs, albums, artists and playlists matching `term`, a handful of each, asked concurrently. One kind failing
    /// does not hide the others; only when every kind fails does the search fail (with the first error).
    public func search(_ term: String, limit: Int = 8) async throws -> SearchResults {
        if let repository { let raw = withoutCache(); return try await repository.value(key: "search.\(term).\(limit)") { try await raw.search(term, limit: limit) } }
        let term = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return SearchResults() }
        let count = String(min(max(limit, 1), 50))
        let libraryParent = libraryParentQuery()
        @Sendable func ask(_ kind: String, extra: [(String, String)] = []) -> [(String, String)] {
            [("IncludeItemTypes", kind), ("SearchTerm", term), ("Limit", count)] + extra
        }
        async let songs = attempt { try await self.items(ask("Audio", extra: libraryParent)) }
        async let albums = attempt { try await self.items(ask("MusicAlbum", extra: libraryParent)) }
        async let playlists = attempt { try await self.items(ask("Playlist", extra: [("MediaTypes", "Audio")])) }
        async let artists = attempt {
            try await self.page(path: "/Artists/AlbumArtists", query: [("SearchTerm", term), ("Limit", count), ("Fields", "ItemCounts")] + libraryParent)
        }
        let (songResult, albumResult, playlistResult, artistResult) = await (songs, albums, playlists, artists)
        try Task.checkCancellation()
        let failures = [songResult, albumResult, playlistResult, artistResult].compactMap { result -> Error? in
            if case .failure(let error) = result { return error } else { return nil }
        }
        if failures.count == 4, let first = failures.first { throw first }
        func rows(_ result: Result<BaseItemDtoQueryResult, Error>) -> [BaseItemDto] { (try? result.get())?.items ?? [] }
        return SearchResults(
            tracks: unique(rows(songResult).tracks),
            albums: unique(rows(albumResult).albums),
            artists: unique(rows(artistResult).compactMap(Artist.init)),
            playlists: unique(rows(playlistResult).compactMap(Playlist.init)),
            failedKinds: failures.count)
    }

    private func attempt<T: Sendable>(_ body: @Sendable () async throws -> T) async -> Result<T, Error> {
        do { return .success(try await body()) } catch { return .failure(error) }
    }

    /// Every track of a playlist in playlist order, in pages, so playing it never silently drops the later ones.
    public func playlistTracks(playlistID: String) async throws -> [Track] {
        if let repository { let raw = withoutCache(); return try await repository.value(key: "playlist.\(playlistID)") { try await raw.playlistTracks(playlistID: playlistID) } }
        guard !playlistID.isEmpty else { throw LibraryError.invalidResponse }
        var offset = 0
        var tracks: [Track] = []
        var pages = 0
        while true {
            try Task.checkCancellation()
            let page = try await page(path: "/Playlists/\(URLEncoding.component(playlistID))/Items", query: [
                ("StartIndex", String(offset)), ("Limit", "200"),
            ])
            let raw = page.items ?? []
            // A playlist may list the same song twice on purpose, so duplicates are kept.
            tracks.append(contentsOf: raw.tracks)
            offset += raw.count
            if raw.isEmpty || (page.totalRecordCount.map { offset >= $0 } ?? (raw.count < 200)) { break }
            // A server that ignores StartIndex and gives no total would repeat the same page for ever.
            pages += 1
            guard pages < 200 else { throw LibraryError.invalidResponse }
        }
        return tracks
    }

    // MARK: Artist page

    /// The albums an artist is credited on as album artist, newest first, every page.
    public func artistAlbums(artistID: String) async throws -> [Album] {
        guard !artistID.isEmpty else { throw LibraryError.invalidResponse }
        var offset = 0
        var albums: [Album] = []
        var pages = 0
        while true {
            try Task.checkCancellation()
            let page = try await items([
                ("IncludeItemTypes", "MusicAlbum"), ("AlbumArtistIds", artistID),
                ("SortBy", "ProductionYear,SortName"), ("SortOrder", "Descending"),
                ("StartIndex", String(offset)), ("Limit", "200"),
            ])
            let raw = page.items ?? []
            albums.append(contentsOf: raw.albums)
            offset += raw.count
            if raw.isEmpty || (page.totalRecordCount.map { offset >= $0 } ?? (raw.count < 200)) { break }
            pages += 1
            guard pages < 50 else { throw LibraryError.invalidResponse }   // a server ignoring paging must not loop for ever
        }
        return unique(albums)
    }

    /// The artist's songs the user plays most (the user's own play counts, not a world chart).
    public func artistTopTracks(artistID: String, limit: Int = 10) async throws -> [Track] {
        guard !artistID.isEmpty else { throw LibraryError.invalidResponse }
        let page = try await items([
            ("IncludeItemTypes", "Audio"), ("ArtistIds", artistID),
            ("SortBy", "PlayCount,SortName"), ("SortOrder", "Descending"), ("Limit", String(min(max(limit, 1), 50))),
        ])
        return unique((page.items ?? []).tracks)
    }

    /// Both parts of an artist's page at once. One failing leaves the other usable; only both failing throws.
    public func artistContent(artistID: String) async throws -> ArtistContent {
        if let repository { let raw = withoutCache(); return try await repository.value(key: "artist.\(artistID)") { try await raw.artistContent(artistID: artistID) } }
        async let tracks = Result { try await artistTopTracks(artistID: artistID) }
        async let albums = Result { try await artistAlbums(artistID: artistID) }
        let (topTracks, artistAlbums) = await (tracks, albums)
        if case .failure(let error) = topTracks, case .failure = artistAlbums { throw error }
        return ArtistContent(
            topTracks: (try? topTracks.get()) ?? [], albums: (try? artistAlbums.get()) ?? [],
            topTracksFailed: { if case .failure = topTracks { true } else { false } }(),
            albumsFailed: { if case .failure = artistAlbums { true } else { false } }())
    }

    /// The endpoint and filters for a kind of list, shared by pages and letter offsets.
    private func browse(_ content: LibraryContent, extra: [(String, String)]) async throws -> BaseItemDtoQueryResult {
        var query: [(String, String)] = [("EnableTotalRecordCount", "true")]
        let path: String
        switch content.kind {
        case .albums:
            path = "/Items"
            query += [("IncludeItemTypes", "MusicAlbum"), ("Recursive", "true")]
            if let genreID = content.genreID { query.append(("GenreIds", genreID)) }
            query += libraryParentQuery()
        case .tracks:
            path = "/Items"
            query += [("IncludeItemTypes", "Audio"), ("Recursive", "true")]
            query += libraryParentQuery()
        case .playlists:
            path = "/Items"
            query += [("IncludeItemTypes", "Playlist"), ("MediaTypes", "Audio"), ("Recursive", "true")]
        case .artists:
            path = "/Artists/AlbumArtists"
            query.append(("Fields", "ItemCounts"))
            query += libraryParentQuery()
        case .genres:
            path = "/MusicGenres"
            query += libraryParentQuery()
        }
        if content.favoritesOnly { query.append(("IsFavorite", "true")) }
        return try await page(path: path, query: query + extra)
    }

    /// Independent shelves load concurrently. A failed shelf is distinguished from a successfully empty shelf so
    /// the Home model can keep its previous value rather than erase useful cached music.
    public func home() async throws -> HomeLoadResult {
        async let recent = try? recentlyPlayed()
        async let added = try? recentlyAddedAlbums()
        async let favorites = try? favoriteMusic()
        async let mostPlayed = try? frequentArtists()
        async let discovered = try? discoverArtists()
        async let random = try? randomAlbums()
        let values = await (recent, added, favorites, mostPlayed, random)
        let others = await discovered
        try Task.checkCancellation()
        var failures = Set<HomeSection>()
        if values.0 == nil { failures.insert(.recentlyPlayed) }
        if values.1 == nil { failures.insert(.recentlyAdded) }
        if values.2 == nil { failures.insert(.favorites) }
        if values.3 == nil { failures.insert(.artists) }
        if others == nil { failures.insert(.mixes) }
        if values.4 == nil { failures.insert(.randomAlbums) }
        // Mixes start from artists that are not already on the "Your artists" shelf: the two shelves must not repeat.
        let shown = Set((values.3 ?? []).map(\.id))
        let mixes = Array((others ?? []).filter { !shown.contains($0.id) }.prefix(6))
        return HomeLoadResult(snapshot: HomeSnapshot(
            recentlyPlayed: values.0 ?? [], recentlyAdded: values.1 ?? [], favorites: values.2 ?? [],
            artists: values.3 ?? [], mixes: mixes, randomAlbums: values.4 ?? []), failedSections: failures)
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
        guard let url = requester.url(path: path, query: withDefaults(query)) else { throw LibraryError.invalidResponse }
        return try await requester.send(requester.request(url: url, method: "GET"))
    }

    /// Every read is for the signed-in user and wants genres, user data and images. A parameter the caller already
    /// gave is not repeated (a repeated parameter is ambiguous for the server), and `Fields` is merged into one list.
    func withDefaults(_ query: [(String, String)]) -> [(String, String)] {
        var result = query.filter { $0.0 != "Fields" }
        var fields = ["Genres"]
        for value in query where value.0 == "Fields" {
            for field in value.1.split(separator: ",").map(String.init) where !fields.contains(field) { fields.append(field) }
        }
        result.append(("Fields", fields.joined(separator: ",")))
        for (name, value) in [("UserId", requester.session.userID), ("EnableUserData", "true"), ("EnableImages", "true")]
        where !result.contains(where: { $0.0 == name }) {
            result.append((name, value))
        }
        return result
    }

    // MARK: Playlists (write)

    /// Adds songs to the end of a playlist (`POST /Playlists/{id}/Items?ids=...`). Does nothing for no songs.
    public func addToPlaylist(playlistID: String, trackIDs: [String]) async throws {
        let ids = trackIDs.filter { !$0.isEmpty }
        guard !playlistID.isEmpty else { throw LibraryError.invalidResponse }
        guard !ids.isEmpty else { return }
        // The ids go in the query; a long list is sent in chunks so the address stays a sane length.
        for start in stride(from: 0, to: ids.count, by: 100) {
            let chunk = ids[start..<min(start + 100, ids.count)]
            guard let url = requester.url(path: "/Playlists/\(URLEncoding.component(playlistID))/Items",
                                          query: [("ids", chunk.joined(separator: ",")), ("userId", requester.session.userID)])
            else { throw LibraryError.invalidResponse }
            try await requester.send(requester.request(url: url, method: "POST"))
        }
        await repository?.invalidateQueries()
    }

    /// Removes playlist entries (`DELETE /Playlists/{id}/Items?entryIds=...`). Does nothing for no entries.
    public func removeFromPlaylist(playlistID: String, entryIDs: [String]) async throws {
        guard !playlistID.isEmpty else { throw LibraryError.invalidResponse }
        let ids = entryIDs.filter { !$0.isEmpty }
        guard !ids.isEmpty else { return }
        // Entry ids go in the query; long selections are chunked so the address stays a sane length.
        for start in stride(from: 0, to: ids.count, by: 100) {
            let chunk = ids[start..<min(start + 100, ids.count)]
            guard let url = requester.url(path: "/Playlists/\(URLEncoding.component(playlistID))/Items",
                                          query: [("entryIds", chunk.joined(separator: ","))])
            else { throw LibraryError.invalidResponse }
            try await requester.send(requester.request(url: url, method: "DELETE"))
        }
        await repository?.invalidateQueries()
    }

    /// Moves one playlist entry to a zero-based position (`POST /Playlists/{id}/Items/{entryId}/Move/{newIndex}`).
    public func movePlaylistItem(playlistID: String, entryID: String, toIndex newIndex: Int) async throws {
        guard !playlistID.isEmpty, !entryID.isEmpty, newIndex >= 0,
              let url = requester.url(path: "/Playlists/\(URLEncoding.component(playlistID))/Items/\(URLEncoding.component(entryID))/Move/\(newIndex)")
        else { throw LibraryError.invalidResponse }
        try await requester.send(requester.request(url: url, method: "POST"))
        await repository?.invalidateQueries()
    }

    /// Renames a playlist without sending its songs or permissions (`POST /Playlists/{id}`).
    public func renamePlaylist(playlistID: String, name: String) async throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !playlistID.isEmpty, !name.isEmpty,
              let url = requester.url(path: "/Playlists/\(URLEncoding.component(playlistID))")
        else { throw LibraryError.invalidResponse }
        struct Body: Encodable {
            let name: String
            enum CodingKeys: String, CodingKey { case name = "Name" }
        }
        let body = try JSONEncoder().encode(Body(name: name))
        try await requester.send(requester.request(url: url, method: "POST", body: body))
        await repository?.invalidateQueries()
    }

    /// Deletes a playlist item (`DELETE /Items/{id}`). The server keeps the songs in the library.
    public func deletePlaylist(playlistID: String) async throws {
        guard !playlistID.isEmpty else { throw LibraryError.invalidResponse }
        try await deleteItem(id: playlistID)
        await repository?.invalidateQueries()
    }

    /// Creates a music playlist with these songs (`POST /Playlists`) and returns it.
    public func createPlaylist(name: String, trackIDs: [String]) async throws -> Playlist {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let url = requester.url(path: "/Playlists") else { throw LibraryError.invalidResponse }
        struct Body: Encodable {
            let name: String
            let ids: [String]
            let userId: String
            let mediaType = "Audio"
            enum CodingKeys: String, CodingKey { case name = "Name", ids = "Ids", userId = "UserId", mediaType = "MediaType" }
        }
        let body = try JSONEncoder().encode(Body(name: name, ids: trackIDs.filter { !$0.isEmpty }, userId: requester.session.userID))
        let data = try await requester.send(requester.request(url: url, method: "POST", body: body))
        struct Created: Decodable { let id: String; enum CodingKeys: String, CodingKey { case id = "Id" } }
        guard let created = try? JSONDecoder().decode(Created.self, from: data), !created.id.isEmpty else { throw LibraryError.invalidResponse }
        await repository?.invalidateQueries()
        return Playlist(id: created.id, name: name, trackCount: trackIDs.count)
    }

    /// Deletes an item the user owns (used by the opt-in live test to remove the playlist it made).
    public func deleteItem(id: String) async throws {
        guard !id.isEmpty, let url = requester.url(path: "/Items/\(URLEncoding.component(id))") else { throw LibraryError.invalidResponse }
        try await requester.send(requester.request(url: url, method: "DELETE"))
    }

    /// Marks an item as a favorite (`POST /UserFavoriteItems/{id}`) or removes it (`DELETE`).
    public func setFavorite(trackID: String, isFavorite: Bool) async throws {
        guard !trackID.isEmpty,
              let url = requester.url(path: "/UserFavoriteItems/\(URLEncoding.component(trackID))", query: [("userId", requester.session.userID)])
        else { throw LibraryError.invalidResponse }
        struct State: Decodable {
            let isFavorite: Bool
            enum CodingKeys: String, CodingKey { case isFavorite = "IsFavorite" }
        }
        let reply = try await requester.send(requester.request(url: url, method: isFavorite ? "POST" : "DELETE"))
        if !reply.isEmpty {
            guard let state = try? JSONDecoder().decode(State.self, from: reply), state.isFavorite == isFavorite else { throw LibraryError.invalidResponse }
        }
        guard try await favoriteState(itemID: trackID) == isFavorite else { throw LibraryError.invalidResponse }
        await repository?.recordFavorite(id: trackID, wanted: isFavorite)
    }

    /// Account state is read directly, including when the track came from a previously saved queue.
    public func favoriteState(itemID: String) async throws -> Bool {
        guard !itemID.isEmpty, let url = requester.url(path: "/UserItems/\(URLEncoding.component(itemID))/UserData", query: [("userId", requester.session.userID)]) else { throw LibraryError.invalidResponse }
        var request = requester.request(url: url, method: "GET")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        struct State: Decodable {
            let isFavorite: Bool
            enum CodingKeys: String, CodingKey { case isFavorite = "IsFavorite" }
        }
        let data = try await requester.send(request)
        guard let state = try? JSONDecoder().decode(State.self, from: data) else { throw LibraryError.invalidResponse }
        return state.isFavorite
    }

    // MARK: Lyrics

    /// Reads lyrics for a track from Jellyfin (`GET /Audio/{id}/Lyrics`).
    /// Returns `nil` when the server reports HTTP 404 (no lyrics) or an empty lyric payload.
    public func lyrics(trackID: String) async throws -> TrackLyrics? {
        guard !trackID.isEmpty,
              let url = requester.url(path: "/Audio/\(URLEncoding.component(trackID))/Lyrics")
        else { throw LibraryError.invalidResponse }
        do {
            let data = try await requester.send(requester.request(url: url, method: "GET"))
            guard let dto = try? JellyfinJSON.decoder().decode(LyricDto.self, from: data) else {
                throw LibraryError.invalidResponse
            }
            return TrackLyrics(dto)
        } catch LibraryError.httpStatus(404) {
            return nil
        }
    }
}
