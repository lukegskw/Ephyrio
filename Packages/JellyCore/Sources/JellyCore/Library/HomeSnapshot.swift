import Foundation

public enum HomeSection: String, Codable, Hashable, CaseIterable, Sendable {
    case recentlyPlayed, recentlyAdded, favorites, artists, mixes, randomAlbums
}

public enum HomeFavorite: Codable, Hashable, Sendable, Identifiable {
    case track(Track)
    case album(Album)
    case artist(Artist)

    public var id: String {
        switch self {
        case .track(let track): "track-\(track.id)"
        case .album(let album): "album-\(album.id)"
        case .artist(let artist): "artist-\(artist.id)"
        }
    }
    var entry: LibraryEntry {
        switch self { case .track(let x): .track(x); case .album(let x): .album(x); case .artist(let x): .artist(x) }
    }
    func settingFavorite(_ wanted: Bool) -> Self {
        switch entry.settingFavorite(wanted) {
        case .track(let x): .track(x)
        case .album(let x): .album(x)
        case .artist(let x): .artist(x)
        default: self
        }
    }
}

/// A small Home feed, not a complete library cache. Item/image references carry no server URL or token.
public struct HomeSnapshot: Codable, Hashable, Sendable {
    public var recentlyPlayed: [Track]
    public var recentlyAdded: [Album]
    public var favorites: [HomeFavorite]
    /// The artists the user plays most ("Your artists").
    public var artists: [Artist]
    /// Artists to start a mix from ("Made for you"): never the ones already in `artists`.
    public var mixes: [Artist]
    public var randomAlbums: [Album]
    public var fetchedAt: Date

    public init(recentlyPlayed: [Track] = [], recentlyAdded: [Album] = [], favorites: [HomeFavorite] = [],
                artists: [Artist] = [], mixes: [Artist] = [], randomAlbums: [Album] = [], fetchedAt: Date = Date()) {
        self.recentlyPlayed = recentlyPlayed
        self.recentlyAdded = recentlyAdded
        self.favorites = favorites
        self.artists = artists
        self.mixes = mixes
        self.randomAlbums = randomAlbums
        self.fetchedAt = fetchedAt
    }

    public var isEmpty: Bool {
        recentlyPlayed.isEmpty && recentlyAdded.isEmpty && favorites.isEmpty && artists.isEmpty && mixes.isEmpty && randomAlbums.isEmpty
    }
}

public struct HomeLoadResult: Sendable {
    public let snapshot: HomeSnapshot
    public let failedSections: Set<HomeSection>

    public init(snapshot: HomeSnapshot, failedSections: Set<HomeSection> = []) {
        self.snapshot = snapshot
        self.failedSections = failedSections
    }
}
