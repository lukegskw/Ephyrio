/// A bounded projection of the shared Home feed. No artwork decoding or CarPlay framework types belong here.
public enum CarPlayHomeItem: Hashable, Sendable {
    case track(Track)
    case album(Album)
    case mix(Artist)

    public var title: String {
        switch self {
        case .track(let value): value.title
        case .album(let value): value.title
        case .mix(let value): value.name
        }
    }

    public var image: ImageRef? {
        switch self {
        case .track(let value): value.image
        case .album(let value): value.image
        case .mix(let value): value.image
        }
    }

    public var request: PlaybackRequest {
        switch self {
        case .track(let value): .track(value)
        case .album(let value): .album(value)
        case .mix(let value): .artistMix(value)
        }
    }
}

public struct CarPlayHomeShelf: Sendable {
    public let kind: HomeSection
    public let items: [CarPlayHomeItem]

    public static func project(_ snapshot: HomeSnapshot, maximumSections: Int,
                               maximumRows: Int, maximumImages: Int) -> [Self] {
        guard maximumImages > 0 else { return [] }
        let candidates: [(HomeSection, [CarPlayHomeItem])] = [
            (.recentlyPlayed, snapshot.recentlyPlayed.map(CarPlayHomeItem.track)),
            (.mixes, snapshot.mixes.map(CarPlayHomeItem.mix)),
            (.favorites, snapshot.favorites.map {
                switch $0 {
                case .track(let track): .track(track)
                case .album(let album): .album(album)
                case .artist(let artist): .mix(artist)
                }
            }),
        ]
        return candidates.filter { !$0.1.isEmpty }
            .prefix(max(0, min(maximumSections, maximumRows)))
            .map { Self(kind: $0.0, items: Array($0.1.prefix(maximumImages))) }
    }
}
