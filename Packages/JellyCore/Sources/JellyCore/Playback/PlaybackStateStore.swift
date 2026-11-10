import Foundation

/// What is remembered between launches: the whole queue (order, shuffle, repeat, current entry), the position in the
/// current track, and whose queue it is (a different user signing in must never inherit it).
public struct SavedPlayback: Codable, Equatable, Sendable {
    /// Bump when the stored shape changes incompatibly; an older file is then ignored instead of misread.
    public static let currentVersion = 1

    public let version: Int
    public let userID: String
    public let queue: PlaybackQueue
    /// Seconds into the current track.
    public let position: TimeInterval
    public let savedAt: Date

    public init(userID: String, queue: PlaybackQueue, position: TimeInterval, savedAt: Date = Date()) {
        self.version = Self.currentVersion
        self.userID = userID
        self.queue = queue
        self.position = position
        self.savedAt = savedAt
    }
}

/// Where the playback state is kept (a file on a device, a fake in tests).
public protocol PlaybackStateStore: Sendable {
    /// The saved state, or nil if there is none or it cannot be used (damaged, written by an incompatible version).
    func load() -> SavedPlayback?
    func save(_ state: SavedPlayback)
    func clear()
}

/// Keeps the state in one JSON file, written atomically so a crash mid-write cannot leave half a file.
public struct FilePlaybackStateStore: PlaybackStateStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// `Application Support/JellyBeat/playback-state.json`. Application Support (not Documents or Caches): it is
    /// private to the app, backed up with it, and not purged by the system.
    public static func standard() -> FilePlaybackStateStore {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return FilePlaybackStateStore(fileURL: base.appendingPathComponent("JellyBeat", isDirectory: true)
            .appendingPathComponent("playback-state.json"))
    }

    public func load() -> SavedPlayback? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        guard let state = try? JSONDecoder().decode(SavedPlayback.self, from: data), state.version == SavedPlayback.currentVersion else {
            clear()      // damaged or from another version: it can never be used, so do not keep tripping over it
            return nil
        }
        return state
    }

    public func save(_ state: SavedPlayback) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS) || os(tvOS)
        // Readable after the first unlock, so a CarPlay cold start with the phone locked can still restore the queue.
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        try? data.write(to: fileURL, options: options)
    }

    public func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
