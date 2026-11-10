import Foundation
@testable import JellyCore

/// Decodes Jellyfin JSON the way the SDK client does. The SDK's own date strategy is internal, and Jellyfin sends
/// 7 fractional digits, so fractions are dropped before parsing (precision is irrelevant to these tests).
func jellyfinDecoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .custom { decoder in
        let raw = try decoder.singleValueContainer().decode(String.self)
        let whole = raw.replacing(/\.\d+/, with: "")
        guard let date = try? Date(whole, strategy: .iso8601) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: raw))
        }
        return date
    }
    return decoder
}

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
