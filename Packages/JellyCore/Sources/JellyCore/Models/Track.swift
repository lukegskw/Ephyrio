import Foundation

public struct Track: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    /// Names of the performing artists joined for display ("A, B"), or the album artist, or "Unknown Artist".
    public let artistName: String
    /// Artists with ids, for "go to artist". Empty when the server sent only names.
    public let artists: [EntityRef]
    public let albumArtistName: String?
    public let album: EntityRef?
    public let trackNumber: Int?
    public let discNumber: Int?
    /// Seconds.
    public let duration: TimeInterval
    public let year: Int?
    public let genres: [String]
    /// File container reported by the server (`flac`, `mp3`...); informational, playback uses the universal endpoint.
    public let container: String?
    public let isFavorite: Bool
    public let playCount: Int
    /// The track's own artwork, or its album's when it has none.
    public let image: ImageRef?

    /// The same track with a different favorite flag (models are immutable values).
    func settingFavorite(_ value: Bool) -> Track {
        Track(id: id, title: title, artistName: artistName, artists: artists, albumArtistName: albumArtistName,
              album: album, trackNumber: trackNumber, discNumber: discNumber, duration: duration, year: year,
              genres: genres, container: container, isFavorite: value, playCount: playCount, image: image)
    }
}
