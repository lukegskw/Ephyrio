import Foundation

/// How the track reaches the player, as the Jellyfin dashboard shows it.
public enum ReportedPlayMethod: Sendable, Equatable {
    case directPlay
    case directStream
    case transcode
}

/// Everything one playback report says about the track that is playing.
public struct PlaybackReportInfo: Sendable, Equatable {
    public let itemID: String
    /// One per started track; ties the start, progress and stop reports together on the server.
    public let playSessionID: String
    /// Jellyfin counts time in ticks of 100 ns (`seconds * 10_000_000`).
    public let positionTicks: Int
    public let isPaused: Bool
    public let playMethod: ReportedPlayMethod
    public let repeatMode: RepeatMode
    public let isShuffled: Bool

    static func ticks(fromSeconds seconds: TimeInterval) -> Int {
        guard seconds.isFinite, seconds > 0 else { return 0 }
        return Int((seconds * 10_000_000).rounded())
    }
}

public enum PlaybackReport: Sendable, Equatable {
    /// `POST /Sessions/Playing`: a track started.
    case started(PlaybackReportInfo)
    /// `POST /Sessions/Playing/Progress`: still playing, paused, resumed or seeked.
    case progress(PlaybackReportInfo)
    /// `POST /Sessions/Playing/Stopped`: the track ended or was left. This is what makes the server count a play.
    case stopped(PlaybackReportInfo)
}

/// Where reports go: the Jellyfin server, or a recorder in tests.
public protocol PlaybackReportSending: Sendable {
    func send(_ report: PlaybackReport) async throws
}
