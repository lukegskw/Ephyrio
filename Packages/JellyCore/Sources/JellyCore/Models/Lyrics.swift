import Foundation

/// A single lyric line for a track, optionally synchronized to a playback offset in seconds.
public struct LyricsLine: Codable, Hashable, Sendable, Identifiable {
    public let id: Int
    /// Seconds from the start of the track, or `nil` for unsynced lyrics.
    public let startTime: TimeInterval?
    public let text: String

    public init(id: Int, startTime: TimeInterval? = nil, text: String) {
        self.id = id
        self.startTime = startTime
        self.text = text
    }
}

/// Cleaned, normalized lyrics for a track, supporting both time-synced and plain-text lyrics.
public struct TrackLyrics: Codable, Hashable, Sendable {
    public let lines: [LyricsLine]

    public var isSynced: Bool { lines.contains { $0.startTime != nil } }
    public var isEmpty: Bool { lines.isEmpty }

    public init(lines: [LyricsLine]) {
        let cleaned: [(index: Int, startTime: TimeInterval?, text: String)] = lines.enumerated().compactMap { index, line in
            let text = line.text
                .replacingOccurrences(of: "\r", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let start: TimeInterval? = if let time = line.startTime, time.isFinite, time >= 0 { time } else { nil }
            return (index: index, startTime: start, text: text)
        }

        let hasSyncedLines = cleaned.contains { $0.startTime != nil }
        if hasSyncedLines {
            let synced = cleaned
                .filter { $0.startTime != nil }
                .sorted { lhs, rhs in
                    let leftTime = lhs.startTime!
                    let rightTime = rhs.startTime!
                    if leftTime == rightTime { return lhs.index < rhs.index }
                    return leftTime < rightTime
                }
            self.lines = synced.enumerated().map { index, item in
                LyricsLine(id: index, startTime: item.startTime, text: item.text)
            }
        } else {
            self.lines = cleaned.enumerated().map { index, item in
                LyricsLine(id: index, startTime: nil, text: item.text)
            }
        }
    }

    /// Returns the index of the active synced line for `elapsed` seconds, or `nil` when unsynced or before the first line.
    public func activeLineIndex(at elapsed: TimeInterval) -> Int? {
        guard isSynced, !lines.isEmpty, elapsed.isFinite, elapsed >= 0 else { return nil }
        if let first = lines[0].startTime, elapsed < first { return nil }

        var low = 0
        var high = lines.count - 1
        var match = 0
        while low <= high {
            let mid = low + (high - low) / 2
            if let start = lines[mid].startTime, start <= elapsed {
                match = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return match
    }
}
