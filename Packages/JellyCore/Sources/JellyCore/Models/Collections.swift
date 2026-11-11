import Foundation

public struct Album: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let artistName: String
    public let artists: [EntityRef]
    public let year: Int?
    public let trackCount: Int?
    /// Seconds, when the server reports it.
    public let duration: TimeInterval?
    public let genres: [String]
    public let isFavorite: Bool
    public let image: ImageRef?

    public init(id: String, title: String, artistName: String, artists: [EntityRef] = [], year: Int? = nil,
                trackCount: Int? = nil, duration: TimeInterval? = nil, genres: [String] = [],
                isFavorite: Bool = false, image: ImageRef? = nil) {
        self.id = id
        self.title = title
        self.artistName = artistName
        self.artists = artists
        self.year = year
        self.trackCount = trackCount
        self.duration = duration
        self.genres = genres
        self.isFavorite = isFavorite
        self.image = image
    }
}

public struct Artist: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let albumCount: Int?
    public let trackCount: Int?
    public let genres: [String]
    public let isFavorite: Bool
    public let image: ImageRef?

    public init(id: String, name: String, albumCount: Int? = nil, trackCount: Int? = nil,
                genres: [String] = [], isFavorite: Bool = false, image: ImageRef? = nil) {
        self.id = id
        self.name = name
        self.albumCount = albumCount
        self.trackCount = trackCount
        self.genres = genres
        self.isFavorite = isFavorite
        self.image = image
    }
}

public struct Playlist: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let trackCount: Int?
    /// Seconds, when the server reports it.
    public let duration: TimeInterval?
    public let isFavorite: Bool
    public let image: ImageRef?

    public init(id: String, name: String, trackCount: Int? = nil, duration: TimeInterval? = nil,
                isFavorite: Bool = false, image: ImageRef? = nil) {
        self.id = id
        self.name = name
        self.trackCount = trackCount
        self.duration = duration
        self.isFavorite = isFavorite
        self.image = image
    }
}

public struct Genre: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let image: ImageRef?

    public init(id: String, name: String, image: ImageRef? = nil) {
        self.id = id
        self.name = name
        self.image = image
    }
}
