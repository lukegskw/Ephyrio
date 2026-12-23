/// A bounded projection of the shared Home feed. No artwork decoding or CarPlay framework types belong here.
public enum CarPlayHomeItem: Hashable, Sendable {
    case track(Track)
    case album(Album)
    /// An artist the user plays a lot: a tap plays their most played songs.
    case artist(Artist)
    /// An artist to start a mix from: a tap starts the mix (it opens with the artist's own song).
    case mix(Artist)

    public var title: String {
        switch self {
        case .track(let value): value.title
        case .album(let value): value.title
        case .artist(let value), .mix(let value): value.name
        }
    }

    public var image: ImageRef? {
        switch self {
        case .track(let value): value.image
        case .album(let value): value.image
        case .artist(let value), .mix(let value): value.image
        }
    }

    public var request: PlaybackRequest {
        switch self {
        case .track(let value): .track(value)
        case .album(let value): .album(value)
        case .artist(let value): .artist(value)
        case .mix(let value): .artistMix(value)
        }
    }

    public var isCircular: Bool {
        switch self {
        case .track: false
        case .album: false
        case .artist: true
        case .mix: false
        }
    }
}

public struct CarPlayHomeShelf: Sendable {
    public let kind: HomeSection
    public let items: [CarPlayHomeItem]

    public static func project(_ snapshot: HomeSnapshot, maximumSections: Int,
                               maximumRows: Int, maximumImages: Int) -> [Self] {
        guard maximumImages > 0 else { return [] }
        // The same shelves, in the same order, as the phone's Home.
        let candidates: [(HomeSection, [CarPlayHomeItem])] = [
            (.recentlyPlayed, snapshot.recentlyPlayed.map(CarPlayHomeItem.track)),
            (.recentlyAdded, snapshot.recentlyAdded.map(CarPlayHomeItem.album)),
            (.favorites, snapshot.favorites.map {
                switch $0 {
                case .track(let track): .track(track)
                case .album(let album): .album(album)
                case .artist(let artist): .mix(artist)
                }
            }),
            (.artists, snapshot.artists.map(CarPlayHomeItem.artist)),
            (.mixes, snapshot.mixes.map(CarPlayHomeItem.mix)),
            (.randomAlbums, snapshot.randomAlbums.map(CarPlayHomeItem.album)),
        ]
        return candidates.filter { !$0.1.isEmpty }
            .prefix(max(0, min(maximumSections, maximumRows)))
            .map { Self(kind: $0.0, items: Array($0.1.prefix(maximumImages))) }
    }
}
