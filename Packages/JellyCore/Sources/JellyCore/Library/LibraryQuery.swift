import Foundation

public enum LibraryKind: String, Codable, Hashable, Sendable, CaseIterable {
    case albums, artists, tracks, playlists, genres

    /// The ways this kind can be ordered. Genres have no meaningful order but their name.
    public var sortFields: [LibrarySort.Field] {
        switch self {
        case .albums: [.name, .dateAdded, .year]
        case .artists: [.name, .dateAdded]
        case .tracks: [.name, .dateAdded, .playCount]
        case .playlists: [.name, .dateAdded]
        case .genres: [.name]
        }
    }
}

public struct LibrarySort: Codable, Hashable, Sendable {
    public enum Field: String, Codable, Hashable, Sendable, CaseIterable {
        case name, dateAdded, year, playCount, artist, album, duration, favorite
    }

    public var field: Field
    public var descending: Bool

    public init(field: Field, descending: Bool = false) {
        self.field = field
        self.descending = descending
    }

    /// A to Z by name: the only order the A to Z index understands.
    public static let name = LibrarySort(field: .name)

    /// The natural direction when the user first picks a field: names A to Z, everything else newest/most first.
    public static func natural(_ field: Field) -> LibrarySort {
        LibrarySort(field: field, descending: field != .name)
    }

    var serverSortBy: String {
        switch field {
        case .name: "SortName"
        case .dateAdded: "DateCreated,SortName"
        case .year: "ProductionYear,SortName"
        case .playCount: "PlayCount,SortName"
        case .artist: "Artist,Name"
        case .album: "Album,Name"
        case .duration: "Runtime,Name"
        case .favorite: "IsFavoriteOrLiked,Name"
        }
    }
    var serverSortOrder: String { descending ? "Descending" : "Ascending" }
}

/// What a library list shows: one kind of item, in one order, optionally only favorites or only one genre.
public struct LibraryContent: Codable, Hashable, Sendable {
    public var kind: LibraryKind
    public var sort: LibrarySort
    public var favoritesOnly: Bool
    /// Only albums of this genre (used when drilling into a genre).
    public var genreID: String?

    public init(kind: LibraryKind, sort: LibrarySort = .name, favoritesOnly: Bool = false, genreID: String? = nil) {
        self.kind = kind
        self.sort = sort
        self.favoritesOnly = favoritesOnly
        self.genreID = genreID
    }

    /// What the server sorts by. Songs by name use `Name`: on the owner's Jellyfin 12.4.0 `SortName` orders songs by
    /// track number first (all the "track 1" songs A to Z, then all the "track 2" ones...), which is not A to Z.
    var serverSortBy: String {
        sort.field == .name && kind == .tracks ? "Name" : sort.serverSortBy
    }

    /// The A to Z index jumps by name, so it only makes sense for names in ascending order.
    public var supportsLetterIndex: Bool { sort.field == .name && !sort.descending }
}

/// One entry of a library list, whatever its kind.
public enum LibraryEntry: Codable, Hashable, Sendable, Identifiable {
    case track(Track)
    case album(Album)
    case artist(Artist)
    case playlist(Playlist)
    case genre(Genre)

    public var id: String {
        switch self {
        case .track(let value): "track-\(value.id)"
        case .album(let value): "album-\(value.id)"
        case .artist(let value): "artist-\(value.id)"
        case .playlist(let value): "playlist-\(value.id)"
        case .genre(let value): "genre-\(value.id)"
        }
    }

    public var track: Track? { if case .track(let value) = self { value } else { nil } }
}

/// A window of a list. `items` keeps one slot per server row, nil for a row that could not be turned into a model, so
/// the position of every other row stays exactly what the server says it is (the A to Z index depends on that).
public struct LibraryPage: Codable, Sendable {
    public let items: [LibraryEntry?]
    public let startIndex: Int
    /// How many rows the whole list has.
    public let totalCount: Int

    public init(items: [LibraryEntry?], startIndex: Int, totalCount: Int) {
        self.items = items
        self.startIndex = startIndex
        self.totalCount = totalCount
    }
}

/// The letters of the index: everything before "A" (digits, symbols) first, then A to Z.
public enum LibraryIndex {
    public static let letters: [Character] = ["#"] + "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
}
