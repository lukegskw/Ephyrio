import Foundation

/// The lists of the car's Library and Playlists tabs. A car list has few rows and no scrolling index, so every list is cut into pages.
public enum CarPlayList: Hashable, Sendable {
    case artists
    case albums
    case playlists
    /// One playlist: play it, shuffle it, or play from a song, preserving repeats and server order.
    case playlist(Playlist)
    /// One artist: play their most played songs, start a mix, or open one of their albums.
    case artist(Artist)
    /// One album: play it, shuffle it, or play from one of its songs.
    case album(Album)

    public var title: String {
        switch self {
        case .artists: "Artists"
        case .albums: "Albums"
        case .playlists: "Playlists"
        case .playlist(let playlist): playlist.name
        case .artist(let artist): artist.name
        case .album(let album): album.title
        }
    }
}

public enum CarPlayRowAction: Sendable {
    /// Push the list.
    case open(CarPlayList)
    /// Start playing (replaces the queue).
    case play(PlaybackRequest)
}

/// One row of a car list, without any CarPlay type.
public struct CarPlayRow: Sendable {
    public let title: String
    public let subtitle: String?
    public let image: ImageRef?
    /// An SF Symbol for rows that have no cover (Play, Shuffle, Mix).
    public let symbol: String?
    public let action: CarPlayRowAction

    public init(title: String, subtitle: String? = nil, image: ImageRef? = nil, symbol: String? = nil, action: CarPlayRowAction) {
        self.title = title
        self.subtitle = subtitle
        self.image = image
        self.symbol = symbol
        self.action = action
    }
}

/// One page of a list. The screen adds "Previous page" and "Next page" rows itself when `hasPrevious`/`hasNext`.
public struct CarPlayListPage: Sendable {
    public let rows: [CarPlayRow]
    /// Zero-based, already limited to the pages that exist.
    public let page: Int
    public let pageCount: Int

    public init(rows: [CarPlayRow], page: Int, pageCount: Int) {
        self.rows = rows
        self.page = page
        self.pageCount = pageCount
    }

    public var hasPrevious: Bool { page > 0 }
    public var hasNext: Bool { page + 1 < pageCount }
}

/// How a list is cut into pages. The platform gives the most rows a list may hold (`CPListTemplate.maximumItemCount`, it
/// depends on the car); when the whole list does not fit, two of those rows are kept for "Previous page" and "Next page".
public enum CarPlayPaging {
    /// How many rows of the list go on a page, given the total and the limit of the display.
    public static func rowsPerPage(total: Int, maximumItems: Int) -> Int {
        let limit = max(1, maximumItems)
        return total <= limit ? limit : max(1, limit - 2)
    }

    public static func pageCount(total: Int, maximumItems: Int) -> Int {
        let perPage = rowsPerPage(total: total, maximumItems: maximumItems)
        return max(1, (max(total, 0) + perPage - 1) / perPage)
    }

    /// The page to show: out-of-range requests fall on the nearest page that exists.
    public static func clamp(_ page: Int, total: Int, maximumItems: Int) -> Int {
        min(max(page, 0), pageCount(total: total, maximumItems: maximumItems) - 1)
    }

    /// The slice of a list that is already in memory.
    public static func slice<Element>(_ all: [Element], page: Int, maximumItems: Int) -> (rows: [Element], page: Int, pageCount: Int) {
        let shown = clamp(page, total: all.count, maximumItems: maximumItems)
        let perPage = rowsPerPage(total: all.count, maximumItems: maximumItems)
        let start = min(shown * perPage, all.count)
        return (Array(all[start..<min(start + perPage, all.count)]), shown, pageCount(total: all.count, maximumItems: maximumItems))
    }
}

/// Reads the pages of the car's Library and Playlists. A struct of one closure so the screens can be tested without a server.
public struct CarPlayLibrary: Sendable {
    public let page: @Sendable (_ list: CarPlayList, _ page: Int, _ maximumItems: Int) async throws -> CarPlayListPage

    public init(page: @escaping @Sendable (CarPlayList, Int, Int) async throws -> CarPlayListPage) {
        self.page = page
    }

    /// Backed by the server.
    public static func live(_ client: LibraryClient) -> CarPlayLibrary {
        CarPlayLibrary { list, page, maximumItems in
            switch list {
            case .artists:
                return try await serverPaged(client, kind: .artists, page: page, maximumItems: maximumItems) { entry in
                    guard case .artist(let artist) = entry else { return nil }
                    return CarPlayRow(title: artist.name, subtitle: artist.albumCount.map { "\($0) album\($0 == 1 ? "" : "s")" },
                                      image: artist.image, action: .open(.artist(artist)))
                }
            case .albums:
                return try await serverPaged(client, kind: .albums, page: page, maximumItems: maximumItems) { entry in
                    guard case .album(let album) = entry else { return nil }
                    return CarPlayRow(title: album.title, subtitle: album.artistName, image: album.image, action: .open(.album(album)))
                }
            case .playlists:
                return try await serverPaged(client, kind: .playlists, page: page, maximumItems: maximumItems) { entry in
                    guard case .playlist(let playlist) = entry else { return nil }
                    return CarPlayRow(title: playlist.name, subtitle: playlist.trackCount.map { "\($0) song\($0 == 1 ? "" : "s")" },
                                      image: playlist.image, action: .open(.playlist(playlist)))
                }
            case .playlist(let playlist):
                let tracks = try await client.playlistTracks(playlistID: playlist.id)
                // An empty playlist has no playable rows; show the same empty state as an empty Library list.
                guard !tracks.isEmpty else { return CarPlayListPage(rows: [], page: 0, pageCount: 1) }
                let rows = [
                    CarPlayRow(title: "Play Playlist", symbol: "play.fill", action: .play(.tracks(tracks, startingAt: 0, shuffled: false))),
                    CarPlayRow(title: "Shuffle", symbol: "shuffle", action: .play(.tracks(tracks, startingAt: nil, shuffled: true))),
                ] + tracks.enumerated().map { index, track in
                    CarPlayRow(title: track.title, subtitle: track.artistName, image: track.image,
                               action: .play(.tracks(tracks, startingAt: index, shuffled: false)))
                }
                let slice = CarPlayPaging.slice(rows, page: page, maximumItems: maximumItems)
                return CarPlayListPage(rows: slice.rows, page: slice.page, pageCount: slice.pageCount)
            case .artist(let artist):
                let albums = try await client.artistAlbums(artistID: artist.id)
                let rows = [
                    CarPlayRow(title: "Most Played", subtitle: "Their top songs", symbol: "play.fill", action: .play(.artist(artist))),
                    CarPlayRow(title: "Start a Mix", subtitle: "Opens with their own song", symbol: "dot.radiowaves.left.and.right",
                               action: .play(.artistMix(artist))),
                ] + albums.map { album in
                    CarPlayRow(title: album.title, subtitle: album.year.map(String.init), image: album.image, action: .open(.album(album)))
                }
                let slice = CarPlayPaging.slice(rows, page: page, maximumItems: maximumItems)
                return CarPlayListPage(rows: slice.rows, page: slice.page, pageCount: slice.pageCount)
            case .album(let album):
                let tracks = try await client.albumTracks(albumID: album.id)
                let rows = [
                    CarPlayRow(title: "Play Album", symbol: "play.fill", action: .play(.tracks(tracks, startingAt: 0, shuffled: false))),
                    CarPlayRow(title: "Shuffle", symbol: "shuffle", action: .play(.tracks(tracks, startingAt: nil, shuffled: true))),
                ] + tracks.enumerated().map { index, track in
                    CarPlayRow(title: track.title, subtitle: [track.trackNumber.map(String.init), clock(track.duration)]
                                    .compactMap { $0 }.joined(separator: " · "),
                               action: .play(.tracks(tracks, startingAt: index, shuffled: false)))
                }
                let slice = CarPlayPaging.slice(rows, page: page, maximumItems: maximumItems)
                return CarPlayListPage(rows: slice.rows, page: slice.page, pageCount: slice.pageCount)
            }
        }
    }

    /// A list the server pages: only the rows of the wanted page are read. The first page is read with the whole limit
    /// (so a short list needs one request) and trimmed if the list turns out to need pages.
    private static func serverPaged(_ client: LibraryClient, kind: LibraryKind, page: Int, maximumItems: Int,
                                    row: (LibraryEntry) -> CarPlayRow?) async throws -> CarPlayListPage {
        let limit = max(1, maximumItems)
        let content = LibraryContent(kind: kind)
        let first = try await client.libraryPage(content, startIndex: 0, limit: limit)
        let total = first.totalCount
        let shown = CarPlayPaging.clamp(page, total: total, maximumItems: maximumItems)
        let perPage = CarPlayPaging.rowsPerPage(total: total, maximumItems: maximumItems)
        let entries: [LibraryEntry?]
        if shown == 0 {
            entries = Array(first.items.prefix(perPage))
        } else {
            entries = try await client.libraryPage(content, startIndex: shown * perPage, limit: perPage).items
        }
        return CarPlayListPage(rows: entries.compactMap { $0.flatMap(row) }, page: shown,
                               pageCount: CarPlayPaging.pageCount(total: total, maximumItems: maximumItems))
    }

    private static func clock(_ seconds: TimeInterval) -> String? {
        guard seconds.isFinite, seconds > 0 else { return nil }
        let whole = Int(seconds.rounded())
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}
