#if os(iOS)
import Foundation

struct WidgetNowPlayingSnapshot: Codable, Equatable, Sendable {
    let isSignedIn: Bool
    let trackID: String?
    let title: String?
    let artist: String?
    let album: String?
    let isPlaying: Bool
    let isFavorite: Bool
    let elapsed: TimeInterval
    let duration: TimeInterval
    let updatedAt: Date
    let artworkFileName: String?

    static func empty(isSignedIn: Bool) -> Self {
        Self(
            isSignedIn: isSignedIn,
            trackID: nil,
            title: nil,
            artist: nil,
            album: nil,
            isPlaying: false,
            isFavorite: false,
            elapsed: 0,
            duration: 0,
            updatedAt: .distantPast,
            artworkFileName: nil
        )
    }

    var playbackInterval: ClosedRange<Date>? {
        guard isPlaying, duration > 0 else { return nil }
        let start = updatedAt.addingTimeInterval(-max(0, elapsed))
        let end = start.addingTimeInterval(duration)
        guard end > start else { return nil }
        return start...end
    }
}

enum WidgetAppGroup {
    static let identifier = "group.com.gigliodev.ephyrio"
    static let widgetKind = "com.gigliodev.ephyrio.now-playing"
}
#endif
