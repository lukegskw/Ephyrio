#if os(iOS)
import ActivityKit
import Foundation

struct EphyrioNowPlayingAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        let trackID: String
        let title: String
        let artist: String
        let album: String?
        let isPlaying: Bool
        let isFavorite: Bool
        let elapsed: TimeInterval
        let duration: TimeInterval
        let updatedAt: Date
        let artworkFileName: String?

        var playbackInterval: ClosedRange<Date>? {
            guard isPlaying, duration > 0 else { return nil }
            let start = updatedAt.addingTimeInterval(-max(0, elapsed))
            let end = start.addingTimeInterval(duration)
            guard end > start else { return nil }
            return start...end
        }
    }

    let sessionScope: String
}
#endif
