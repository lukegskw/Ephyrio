import Foundation

/// Repeat state mirrored between the iPhone player and the Apple Watch companion app.
enum WatchRepeatMode: String, Codable, Hashable, Sendable {
    case off
    case all
    case one
}

/// Compact queue entry pushed to Apple Watch (identifier matches `QueueItem.id`).
struct WatchQueueEntry: Codable, Hashable, Sendable, Identifiable {
    let id: UUID
    let trackID: String
    let title: String
    let artist: String
}

/// Compact browse entry pushed to Apple Watch (Recently Played, Favorites, Playlists).
struct WatchBrowseItem: Codable, Hashable, Sendable, Identifiable {
    enum Kind: String, Codable, Hashable, Sendable {
        case track
        case playlist
    }

    let id: String
    let kind: Kind
    let title: String
    let subtitle: String
}

/// Compact playback snapshot displayed on Apple Watch Now Playing and Up Next views.
struct WatchPlaybackSnapshot: Codable, Hashable, Sendable {
    var isSignedIn: Bool
    var trackID: String?
    var title: String?
    var artist: String?
    var isPlaying: Bool
    var isShuffled: Bool
    var repeatMode: WatchRepeatMode
    var isFavorite: Bool
    var elapsed: TimeInterval
    var duration: TimeInterval
    var volume: Double
    var castDeviceName: String?
    var artworkData: Data?
    var queue: [WatchQueueEntry]
    var currentQueueID: UUID?

    static let signedOut = WatchPlaybackSnapshot(
        isSignedIn: false,
        trackID: nil,
        title: nil,
        artist: nil,
        isPlaying: false,
        isShuffled: false,
        repeatMode: .off,
        isFavorite: false,
        elapsed: 0,
        duration: 0,
        volume: 1,
        castDeviceName: nil,
        artworkData: nil,
        queue: [],
        currentQueueID: nil
    )
}

/// Bounded quick-start shelves mirrored to Apple Watch Browse.
struct WatchBrowseSnapshot: Codable, Hashable, Sendable {
    var recentlyPlayed: [WatchBrowseItem]
    var favorites: [WatchBrowseItem]
    var playlists: [WatchBrowseItem]

    static let empty = WatchBrowseSnapshot(recentlyPlayed: [], favorites: [], playlists: [])
}

/// Complete state payload pushed from iPhone to Apple Watch over `WatchConnectivity`.
struct WatchStatePayload: Codable, Hashable, Sendable {
    var playback: WatchPlaybackSnapshot
    var browse: WatchBrowseSnapshot
    var updatedAt: Date

    static let signedOut = WatchStatePayload(
        playback: .signedOut,
        browse: .empty,
        updatedAt: .distantPast
    )
}

/// Remote control commands sent from Apple Watch to the iPhone `PlayerEngine`.
enum WatchCommand: Codable, Hashable, Sendable {
    case togglePlayPause
    case next
    case previous
    case seek(TimeInterval)
    case setShuffle(Bool)
    case cycleRepeat
    case toggleFavorite
    case jumpToQueueItem(UUID)
    case setVolume(Double)
    case playTrack(String)
    case playPlaylist(String)
    case requestRefresh
}

/// Dictionary keys and codecs shared by both sides of `WCSession`.
enum WatchBridgeWire {
    static let stateKey = "ephyrio.watch.state"
    static let commandKey = "ephyrio.watch.command"

    static func encodeState(_ payload: WatchStatePayload) -> Data? {
        try? JSONEncoder().encode(payload)
    }

    static func decodeState(_ data: Data) -> WatchStatePayload? {
        try? JSONDecoder().decode(WatchStatePayload.self, from: data)
    }

    static func encodeCommand(_ command: WatchCommand) -> Data? {
        try? JSONEncoder().encode(command)
    }

    static func decodeCommand(_ data: Data) -> WatchCommand? {
        try? JSONDecoder().decode(WatchCommand.self, from: data)
    }
}
