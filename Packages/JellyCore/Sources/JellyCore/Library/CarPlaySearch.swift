import Foundation

/// A group of playable search results, without framework types.
public struct CarPlaySearchSection: Sendable {
    public let title: String
    public let rows: [CarPlayRow]
}

public enum CarPlaySearch {
    /// Keep the phone's group order. Share a small row allowance across the nonempty groups so songs cannot hide
    /// every album/artist/playlist on a display with a low limit. The total, including all sections, stays bounded.
    public static func sections(_ results: SearchResults, maximumItems: Int, maximumSections: Int) -> [CarPlaySearchSection] {
        guard maximumItems > 0, maximumSections > 0 else { return [] }
        let groups: [CarPlaySearchSection] = [
            .init(title: "Songs", rows: results.tracks.map {
                CarPlayRow(title: $0.title, subtitle: $0.artistName, image: $0.image, action: .play(.track($0)))
            }),
            .init(title: "Albums", rows: results.albums.map {
                CarPlayRow(title: $0.title, subtitle: $0.artistName, image: $0.image, action: .play(.album($0)))
            }),
            .init(title: "Artists", rows: results.artists.map {
                CarPlayRow(title: $0.name, subtitle: "Most played songs", image: $0.image, isCircular: true, action: .play(.artist($0)))
            }),
            .init(title: "Playlists", rows: results.playlists.map {
                CarPlayRow(title: $0.name, subtitle: $0.trackCount.map { "\($0) song\($0 == 1 ? "" : "s")" }, image: $0.image, action: .play(.playlist($0)))
            }),
        ].filter { !$0.rows.isEmpty }
        let visible = Array(groups.prefix(min(maximumSections, maximumItems)))
        var counts = Array(repeating: 0, count: visible.count)
        var remaining = maximumItems
        while remaining > 0 {
            var added = false
            for index in visible.indices where remaining > 0 && counts[index] < visible[index].rows.count {
                counts[index] += 1
                remaining -= 1
                added = true
            }
            if !added { break }
        }
        return visible.indices.map { .init(title: visible[$0].title, rows: Array(visible[$0].rows.prefix(counts[$0]))) }
    }
}
