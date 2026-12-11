#if os(iOS)
import Foundation
import JellyCore
import OSLog
import UIKit
import WatchConnectivity

/// Transport abstraction over `WCSession` so unit tests can inspect outgoing snapshots and inject Watch commands.
@MainActor
protocol WatchSessionTransport: AnyObject {
    var isReachable: Bool { get }
    var onCommand: (@MainActor (WatchCommand) -> Void)? { get set }
    var onReachabilityChanged: (@MainActor (Bool) -> Void)? { get set }
    func activate()
    func sendState(_ data: Data)
}

/// Live iPhone `WCSession` transport. Never activates unless `WCSession.isSupported()` is true.
@MainActor
final class SystemWatchSessionTransport: NSObject, WatchSessionTransport, WCSessionDelegate {
    private static let log = Logger(subsystem: "com.gigliodev.ephyrio", category: "WatchBridge")

    var onCommand: (@MainActor (WatchCommand) -> Void)?
    var onReachabilityChanged: (@MainActor (Bool) -> Void)?

    private var session: WCSession? {
        WCSession.isSupported() ? WCSession.default : nil
    }

    var isReachable: Bool {
        session?.isReachable ?? false
    }

    func activate() {
        guard let session else { return }
        session.delegate = self
        session.activate()
    }

    func sendState(_ data: Data) {
        guard let session,
              session.activationState == .activated,
              session.isPaired,
              session.isWatchAppInstalled else {
            return
        }
        do {
            try session.updateApplicationContext([WatchBridgeWire.stateKey: data])
        } catch {
            Self.log.debug("Watch application context update deferred")
        }
        if session.isReachable {
            session.sendMessage([WatchBridgeWire.stateKey: data], replyHandler: nil) { @Sendable _ in }
        }
    }

    // MARK: WCSessionDelegate (nonisolated; extract Sendable values before hopping to MainActor)

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        let reachable = activationState == .activated && session.isReachable
        Task { @MainActor [weak self] in
            self?.onReachabilityChanged?(reachable)
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor [weak self] in
            self?.onReachabilityChanged?(reachable)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let data = message[WatchBridgeWire.commandKey] as? Data,
              let command = WatchBridgeWire.decodeCommand(data) else {
            return
        }
        Task { @MainActor [weak self] in
            self?.onCommand?(command)
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        let command = (message[WatchBridgeWire.commandKey] as? Data).flatMap(WatchBridgeWire.decodeCommand)
        replyHandler([:])
        guard let command else { return }
        Task { @MainActor [weak self] in
            self?.onCommand?(command)
        }
    }
}

/// Bridges the single iPhone `PlayerEngine`, `ChromecastService`, and library shortcuts to Apple Watch.
@MainActor
final class WatchCompanionBridge {
    private static let maxQueueEntries = 30
    private static let maxBrowseItems = 12
    private static let maxArtworkBytes = 24_000

    private let transport: any WatchSessionTransport
    private let player: PlayerEngine
    private let chromecast: ChromecastService
    private let isSignedIn: @MainActor () -> Bool
    private let isSigningOut: @MainActor () -> Bool
    private let toggleFavorite: @MainActor (String, Bool) async -> Bool
    private let playTrack: @MainActor (Track) async -> Void
    private let playPlaylist: @MainActor (Playlist) async -> Void
    private let loadBrowse: @MainActor () async -> (recent: [Track], favorites: [Track], playlists: [Playlist])
    private let loadArtworkData: @MainActor (ImageRef) async -> Data?

    private var started = false
    private var observationGeneration = 0
    private var debounceTask: Task<Void, Never>?
    private var artworkTask: Task<Void, Never>?
    private var lastObservedSignedIn = false
    private var cachedArtworkRef: ImageRef?
    private var cachedArtworkData: Data?
    private var browseSnapshot: WatchBrowseSnapshot = .empty
    private var tracksByID: [String: Track] = [:]
    private var playlistsByID: [String: Playlist] = [:]

    init(
        transport: any WatchSessionTransport,
        player: PlayerEngine,
        chromecast: ChromecastService,
        isSignedIn: @escaping @MainActor () -> Bool,
        isSigningOut: @escaping @MainActor () -> Bool,
        toggleFavorite: @escaping @MainActor (String, Bool) async -> Bool,
        playTrack: @escaping @MainActor (Track) async -> Void,
        playPlaylist: @escaping @MainActor (Playlist) async -> Void,
        loadBrowse: @escaping @MainActor () async -> (recent: [Track], favorites: [Track], playlists: [Playlist]),
        loadArtworkData: @escaping @MainActor (ImageRef) async -> Data?
    ) {
        self.transport = transport
        self.player = player
        self.chromecast = chromecast
        self.isSignedIn = isSignedIn
        self.isSigningOut = isSigningOut
        self.toggleFavorite = toggleFavorite
        self.playTrack = playTrack
        self.playPlaylist = playPlaylist
        self.loadBrowse = loadBrowse
        self.loadArtworkData = loadArtworkData
    }

    func start() {
        guard !started else { return }
        started = true
        lastObservedSignedIn = isSignedIn() && !isSigningOut()
        transport.onCommand = { [weak self] command in
            self?.handle(command)
        }
        transport.onReachabilityChanged = { [weak self] reachable in
            guard let self, reachable else { return }
            self.pushSnapshotNow()
            Task { @MainActor [weak self] in
                await self?.refreshBrowse()
            }
        }
        transport.activate()
        observePlayerAndCast()
        pushSnapshotNow()
        Task { @MainActor [weak self] in
            await self?.refreshBrowse()
        }
    }

    func notifySessionChanged() {
        if !isSignedIn() || isSigningOut() {
            browseSnapshot = .empty
            tracksByID = [:]
            playlistsByID = [:]
            cachedArtworkRef = nil
            cachedArtworkData = nil
            artworkTask?.cancel()
            artworkTask = nil
            pushSnapshotNow()
            return
        }
        pushSnapshotNow()
        Task { @MainActor [weak self] in
            await self?.refreshBrowse()
        }
    }

    func handle(_ command: WatchCommand) {
        if command == .requestRefresh {
            pushSnapshotNow()
            if isSignedIn() && !isSigningOut() {
                Task { @MainActor [weak self] in
                    await self?.refreshBrowse()
                }
            }
            return
        }

        guard isSignedIn(), !isSigningOut() else {
            pushSnapshotNow()
            return
        }

        switch command {
        case .togglePlayPause:
            player.togglePlayPause()
        case .next:
            player.next()
        case .previous:
            player.previous()
        case .seek(let seconds):
            Task { @MainActor [player] in
                await player.seek(to: seconds)
            }
        case .setShuffle(let enabled):
            player.setShuffle(enabled)
        case .cycleRepeat:
            player.setRepeat(player.repeatMode.cycled)
        case .toggleFavorite:
            guard let track = player.currentTrack else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                _ = await self.toggleFavorite(track.id, !track.isFavorite)
                self.pushSnapshotNow()
            }
        case .jumpToQueueItem(let id):
            if let index = player.queueItems.firstIndex(where: { $0.id == id }) {
                player.jump(to: index)
            }
        case .setVolume(let volume):
            let clamped = min(max(volume, 0), 1)
            if chromecast.isConnected {
                chromecast.setVolume(clamped)
            } else {
                player.setVolume(clamped)
            }
        case .playTrack(let id):
            let candidate = tracksByID[id] ?? player.queue.first(where: { $0.id == id })
            guard let track = candidate else { return }
            Task { @MainActor [weak self] in
                await self?.playTrack(track)
            }
        case .playPlaylist(let id):
            guard let playlist = playlistsByID[id] else { return }
            Task { @MainActor [weak self] in
                await self?.playPlaylist(playlist)
            }
        case .requestRefresh:
            break
        }
    }

    func refreshBrowse() async {
        guard isSignedIn(), !isSigningOut() else {
            browseSnapshot = .empty
            pushSnapshotNow()
            return
        }
        let fetched = await loadBrowse()
        guard isSignedIn(), !isSigningOut() else { return }

        var nextTracks: [String: Track] = [:]
        for track in fetched.recent + fetched.favorites {
            nextTracks[track.id] = track
        }
        var nextPlaylists: [String: Playlist] = [:]
        for playlist in fetched.playlists {
            nextPlaylists[playlist.id] = playlist
        }
        tracksByID = nextTracks
        playlistsByID = nextPlaylists

        browseSnapshot = WatchBrowseSnapshot(
            recentlyPlayed: fetched.recent.prefix(Self.maxBrowseItems).map {
                WatchBrowseItem(id: $0.id, kind: .track, title: $0.title, subtitle: $0.artistName)
            },
            favorites: fetched.favorites.prefix(Self.maxBrowseItems).map {
                WatchBrowseItem(id: $0.id, kind: .track, title: $0.title, subtitle: $0.artistName)
            },
            playlists: fetched.playlists.prefix(Self.maxBrowseItems).map {
                WatchBrowseItem(id: $0.id, kind: .playlist, title: $0.name, subtitle: $0.trackCount.map { "\($0)" } ?? "")
            }
        )
        pushSnapshotNow()
    }

    func currentPayload() -> WatchStatePayload {
        guard isSignedIn(), !isSigningOut() else {
            return .signedOut
        }
        let track = player.currentTrack
        let artworkData = track?.image == cachedArtworkRef ? cachedArtworkData : nil
        let windowedQueue = Self.windowedQueue(items: player.queueItems, currentIndex: player.currentIndex)
        let currentQueueID = player.currentIndex.flatMap { index in
            player.queueItems.indices.contains(index) ? player.queueItems[index].id : nil
        }

        let playback = WatchPlaybackSnapshot(
            isSignedIn: true,
            trackID: track?.id,
            title: track?.title,
            artist: track?.artistName,
            isPlaying: player.isPlaying,
            isShuffled: player.isShuffled,
            repeatMode: Self.mapRepeat(player.repeatMode),
            isFavorite: track?.isFavorite ?? false,
            elapsed: player.elapsed,
            duration: player.duration,
            volume: chromecast.isConnected ? chromecast.volume : player.volume,
            castDeviceName: chromecast.connectedDevice?.name,
            artworkData: artworkData,
            queue: windowedQueue,
            currentQueueID: currentQueueID
        )
        return WatchStatePayload(playback: playback, browse: browseSnapshot, updatedAt: Date())
    }

    /// Pushes immediately to `transport` (also used directly in unit tests).
    func pushSnapshotNow() {
        scheduleArtworkFetchIfNeeded()
        guard let data = WatchBridgeWire.encodeState(currentPayload()) else { return }
        transport.sendState(data)
    }

    // MARK: Private

    private func observePlayerAndCast() {
        observationGeneration += 1
        let generation = observationGeneration
        // Track structural playback properties rather than `elapsed` to avoid 5 Hz WCSession chatter.
        withObservationTracking {
            _ = isSignedIn()
            _ = player.currentTrack
            _ = player.isPlaying
            _ = player.isShuffled
            _ = player.repeatMode
            _ = player.positionEpoch
            _ = player.queueItems
            _ = player.currentIndex
            _ = player.volume
            _ = chromecast.connectedDevice
            _ = chromecast.volume
        } onChange: {
            Task { @MainActor [weak self] in
                guard let self, self.observationGeneration == generation else { return }
                let signedInNow = self.isSignedIn() && !self.isSigningOut()
                if signedInNow != self.lastObservedSignedIn {
                    self.lastObservedSignedIn = signedInNow
                    self.notifySessionChanged()
                } else {
                    self.schedulePush()
                }
                self.observePlayerAndCast()
            }
        }
    }

    private func schedulePush() {
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            self.pushSnapshotNow()
        }
    }

    private func scheduleArtworkFetchIfNeeded() {
        guard isSignedIn(), !isSigningOut(), let image = player.currentTrack?.image else {
            cachedArtworkRef = nil
            cachedArtworkData = nil
            return
        }
        if image == cachedArtworkRef { return }
        cachedArtworkRef = image
        cachedArtworkData = nil
        artworkTask?.cancel()
        artworkTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let raw = await self.loadArtworkData(image)
            guard !Task.isCancelled, self.cachedArtworkRef == image else { return }
            self.cachedArtworkData = Self.thumbnailJPEG(from: raw)
            if self.cachedArtworkData != nil {
                guard let data = WatchBridgeWire.encodeState(self.currentPayload()) else { return }
                self.transport.sendState(data)
            }
        }
    }

    static func windowedQueue(items: [QueueItem], currentIndex: Int?) -> [WatchQueueEntry] {
        guard !items.isEmpty else { return [] }
        let start: Int
        if items.count <= maxQueueEntries {
            start = 0
        } else {
            let anchor = currentIndex ?? 0
            let half = maxQueueEntries / 2
            start = max(0, min(anchor - half, items.count - maxQueueEntries))
        }
        let end = min(items.count, start + maxQueueEntries)
        return items[start..<end].map {
            WatchQueueEntry(id: $0.id, trackID: $0.track.id, title: $0.track.title, artist: $0.track.artistName)
        }
    }

    private static func mapRepeat(_ mode: RepeatMode) -> WatchRepeatMode {
        switch mode {
        case .off: .off
        case .all: .all
        case .one: .one
        }
    }

    static func thumbnailJPEG(from raw: Data?) -> Data? {
        guard let raw, let image = UIImage(data: raw) else { return nil }
        let targetSize = CGSize(width: 200, height: 200)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let scaled = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        for quality in [0.65, 0.45, 0.3] {
            if let jpeg = scaled.jpegData(compressionQuality: quality), jpeg.count <= maxArtworkBytes {
                return jpeg
            }
        }
        return nil
    }
}
#endif
