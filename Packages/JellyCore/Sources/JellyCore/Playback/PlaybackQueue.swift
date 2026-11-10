import Foundation

public enum RepeatMode: String, Codable, Sendable, CaseIterable {
    case off
    /// Loop the whole queue.
    case all
    /// Loop the current track (a manual "next" still moves on).
    case one
}

/// One entry in the queue. The same track can appear twice, so entries get their own id (stable while dragging,
/// and used to find the current entry after a reorder or shuffle).
public struct QueueItem: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public let track: Track

    public init(track: Track, id: UUID = UUID()) {
        self.track = track
        self.id = id
    }
}

/// The playback queue: order, current position, shuffle and repeat. A plain value with no audio in it, so every
/// rule is unit-tested. `PlayerEngine` owns one and turns its decisions into audio.
///
/// - `items` is the order that will play (what the queue screen shows).
/// - Shuffle keeps the *original* order aside and restores it when turned off. Turning shuffle on keeps the
///   current entry playing, moves it to the front and shuffles all the others.
/// - "Play next" inserts right after the current entry, so the latest one added plays first.
/// - Edits made while shuffled (play next, add, remove) are mirrored into the original order; a manual reorder
///   is not, and is lost when shuffle is turned off.
public struct PlaybackQueue: Codable, Equatable, Sendable {
    public private(set) var items: [QueueItem] = []
    public private(set) var currentIndex: Int?
    public var repeatMode: RepeatMode = .off
    public private(set) var isShuffled = false
    private var originalOrder: [QueueItem] = []

    public init() {}

    public var current: QueueItem? {
        guard let currentIndex, items.indices.contains(currentIndex) else { return nil }
        return items[currentIndex]
    }
    public var currentTrack: Track? { current?.track }
    public var tracks: [Track] { items.map(\.track) }
    public var isEmpty: Bool { items.isEmpty }

    public enum RemovalOutcome: Equatable, Sendable {
        case notFound
        case removed
        /// The current entry was removed: `currentIndex` now points at the entry that took its place, or is nil.
        case removedCurrent
    }

    // MARK: Replacing

    /// Replaces the queue. `startAt` is clamped; with `shuffled` and no `startAt`, a random entry starts.
    /// The repeat mode is a preference and is kept.
    public mutating func replace<G: RandomNumberGenerator>(
        with tracks: [Track], startAt index: Int? = nil, shuffled: Bool = false, using generator: inout G
    ) {
        items = tracks.map { QueueItem(track: $0) }
        originalOrder = []
        isShuffled = false
        guard !items.isEmpty else { currentIndex = nil; return }

        if let index {
            currentIndex = min(max(index, 0), items.count - 1)
        } else {
            currentIndex = shuffled ? Int.random(in: 0..<items.count, using: &generator) : 0
        }
        if shuffled { setShuffled(true, using: &generator) }
    }

    public mutating func replace(with tracks: [Track], startAt index: Int? = nil, shuffled: Bool = false) {
        var generator = SystemRandomNumberGenerator()
        replace(with: tracks, startAt: index, shuffled: shuffled, using: &generator)
    }

    public mutating func clear() {
        items = []
        originalOrder = []
        currentIndex = nil
        isShuffled = false
    }

    // MARK: Position

    /// Makes the entry at `index` current. Returns false (and changes nothing) when out of range.
    @discardableResult
    public mutating func jump(to index: Int) -> Bool {
        guard items.indices.contains(index) else { return false }
        currentIndex = index
        return true
    }

    /// Where playback goes when the current track ends (`automatic`) or the user skips forward.
    /// Nil means the queue is finished (or there is no current entry).
    public func indexAfterCurrent(automatic: Bool) -> Int? {
        guard let currentIndex, !items.isEmpty else { return nil }
        if automatic, repeatMode == .one { return currentIndex }
        let next = currentIndex + 1
        if next < items.count { return next }
        return repeatMode == .all ? 0 : nil
    }

    /// Where "previous" goes, or nil at the start of the queue (repeat all wraps to the last entry).
    public var indexBeforeCurrent: Int? {
        guard let currentIndex, !items.isEmpty else { return nil }
        if currentIndex > 0 { return currentIndex - 1 }
        return repeatMode == .all ? items.count - 1 : nil
    }

    // MARK: Editing

    public mutating func playNext(_ tracks: [Track]) {
        let added = tracks.map { QueueItem(track: $0) }
        guard !added.isEmpty else { return }
        let originalIndex = current.flatMap { current in originalOrder.firstIndex { $0.id == current.id } }
        items.insert(contentsOf: added, at: (currentIndex ?? -1) + 1)
        if isShuffled { originalOrder.insert(contentsOf: added, at: (originalIndex ?? -1) + 1) }
    }

    public mutating func addToEnd(_ tracks: [Track]) {
        let added = tracks.map { QueueItem(track: $0) }
        guard !added.isEmpty else { return }
        items.append(contentsOf: added)
        if isShuffled { originalOrder.append(contentsOf: added) }
    }

    @discardableResult
    public mutating func remove(at index: Int) -> RemovalOutcome {
        guard items.indices.contains(index) else { return .notFound }
        let removed = items.remove(at: index)
        if isShuffled { originalOrder.removeAll { $0.id == removed.id } }

        guard let current = currentIndex else { return .removed }
        if index < current {
            currentIndex = current - 1
            return .removed
        }
        if index > current { return .removed }

        // The current entry was removed: the one after it takes over; if it was the last, repeat all wraps.
        if items.isEmpty {
            currentIndex = nil
        } else if index < items.count {
            currentIndex = index
        } else {
            currentIndex = repeatMode == .all ? 0 : nil
        }
        return .removedCurrent
    }

    /// Moves the entry at `from` so that it ends up at index `to` of the resulting array. The current entry stays current.
    public mutating func move(from: Int, to: Int) {
        guard items.indices.contains(from), items.indices.contains(to), from != to else { return }
        let currentID = current?.id
        items.insert(items.remove(at: from), at: to)
        if let currentID { currentIndex = items.firstIndex { $0.id == currentID } }
    }

    /// Updates the favorite flag of every entry holding this track (it may be queued more than once).
    public mutating func setFavorite(_ value: Bool, forTrackID trackID: String) {
        func update(_ list: inout [QueueItem]) {
            for index in list.indices where list[index].track.id == trackID {
                list[index] = QueueItem(track: list[index].track.settingFavorite(value), id: list[index].id)
            }
        }
        update(&items)
        update(&originalOrder)
    }

    // MARK: Shuffle

    public mutating func setShuffled<G: RandomNumberGenerator>(_ on: Bool, using generator: inout G) {
        guard on != isShuffled else { return }
        if on {
            originalOrder = items
            if let currentIndex {
                let current = items[currentIndex]
                var rest = items
                rest.remove(at: currentIndex)
                rest.shuffle(using: &generator)
                items = [current] + rest
                self.currentIndex = 0
            } else {
                items.shuffle(using: &generator)
            }
            isShuffled = true
        } else {
            let currentID = current?.id
            items = originalOrder
            originalOrder = []
            isShuffled = false
            currentIndex = currentID.flatMap { id in items.firstIndex { $0.id == id } }
        }
    }

    public mutating func setShuffled(_ on: Bool) {
        var generator = SystemRandomNumberGenerator()
        setShuffled(on, using: &generator)
    }
}
