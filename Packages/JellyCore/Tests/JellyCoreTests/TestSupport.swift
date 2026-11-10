import Foundation
@testable import JellyCore

/// Decodes Jellyfin JSON the way the app does (see `JellyfinJSON`).
func jellyfinDecoder() -> JSONDecoder { JellyfinJSON.decoder() }

/// A track with only an id and a title; enough for queue logic.
func testTrack(_ id: String, duration: TimeInterval = 200) -> Track {
    Track(id: id, title: "Song \(id)", artistName: "Artist", artists: [], albumArtistName: nil, album: nil,
          trackNumber: nil, discNumber: nil, duration: duration, year: nil, genres: [], container: nil,
          isFavorite: false, playCount: 0, image: nil)
}

/// SplitMix64: a tiny seeded generator, so shuffle tests are deterministic.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
