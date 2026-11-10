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
}

public struct Artist: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let albumCount: Int?
    public let trackCount: Int?
    public let genres: [String]
    public let isFavorite: Bool
    public let image: ImageRef?
}

public struct Playlist: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let trackCount: Int?
    /// Seconds, when the server reports it.
    public let duration: TimeInterval?
    public let isFavorite: Bool
    public let image: ImageRef?
}

public struct Genre: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let image: ImageRef?
}
