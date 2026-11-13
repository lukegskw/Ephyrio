import Foundation

extension RepeatMode {
    /// What the repeat button does next: off, then the whole queue, then the current track, then off again.
    public var cycled: RepeatMode {
        switch self {
        case .off: .all
        case .all: .one
        case .one: .off
        }
    }
}

/// One row of the car's "Up Next" list. `index` is the position in the player's queue, so a tap can jump to exactly that
/// entry even when the same song is queued twice.
public struct CarPlayUpNextRow: Sendable, Equatable {
    public let index: Int
    public let title: String
    public let subtitle: String
    public let image: ImageRef?
}

public enum CarPlayUpNext {
    /// The entries after the one playing, at most `limit` of them (the display's list limit). Without a current entry
    /// the list starts at the top of the queue.
    public static func rows(queue: [QueueItem], currentIndex: Int?, limit: Int) -> [CarPlayUpNextRow] {
        guard limit > 0 else { return [] }
        let first = (currentIndex.map { min(max($0, -1), queue.count - 1) } ?? -1) + 1
        guard first < queue.count else { return [] }
        return queue.indices.dropFirst(first).prefix(limit).map { index in
            let track = queue[index].track
            return CarPlayUpNextRow(index: index, title: track.title, subtitle: track.artistName, image: track.image)
        }
    }
}
