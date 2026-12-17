import Foundation
import Observation
import WatchConnectivity

/// Receives playback snapshots and browse shelves from the companion iPhone and forwards Watch remote commands.
@MainActor
@Observable
final class WatchSessionClient: NSObject, WCSessionDelegate {
    var state: WatchStatePayload = .signedOut
    var isReachable = false
    var volume: Double = 1.0

    private var activated = false
    private var volumeDebounceTask: Task<Void, Never>?

    func activate() {
        #if DEBUG
        if applyStoreCaptureFixtureIfNeeded() { return }
        #endif
        guard !activated, WCSession.isSupported() else { return }
        activated = true
        let session = WCSession.default
        session.delegate = self
        session.activate()
        applyContext(session.receivedApplicationContext)
        isReachable = session.isReachable
    }

    func send(_ command: WatchCommand) {
        applyOptimisticUpdate(for: command)
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated,
              session.isReachable,
              let data = WatchBridgeWire.encodeCommand(command) else {
            return
        }
        session.sendMessage([WatchBridgeWire.commandKey: data], replyHandler: nil) { @Sendable _ in }
    }

    func setVolumeDebounced(_ target: Double) {
        let clamped = min(max(target, 0), 1)
        volume = clamped
        state.playback.volume = clamped
        volumeDebounceTask?.cancel()
        volumeDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let self else { return }
            guard WCSession.isSupported() else { return }
            let session = WCSession.default
            guard session.activationState == .activated,
                  session.isReachable,
                  let data = WatchBridgeWire.encodeCommand(.setVolume(clamped)) else {
                return
            }
            session.sendMessage([WatchBridgeWire.commandKey: data], replyHandler: nil) { @Sendable _ in }
        }
    }

    // MARK: Private

    #if DEBUG
    private func applyStoreCaptureFixtureIfNeeded() -> Bool {
        guard ProcessInfo.processInfo.arguments.contains("--store-capture") else { return false }
        activated = true
        isReachable = true
        volume = 0.75

        let artworkURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("StoreCovers")
            .appendingPathComponent("glass-tides.png")
        let artworkData = artworkURL.flatMap { try? Data(contentsOf: $0) }

        let q1 = UUID(uuidString: "00000000-0000-0000-0000-000000000001") ?? UUID()
        let q2 = UUID(uuidString: "00000000-0000-0000-0000-000000000002") ?? UUID()
        let q3 = UUID(uuidString: "00000000-0000-0000-0000-000000000003") ?? UUID()
        let q4 = UUID(uuidString: "00000000-0000-0000-0000-000000000004") ?? UUID()

        let queue = [
            WatchQueueEntry(id: q1, trackID: "low-tide", title: "Low Tide", artist: "Nova Reyes"),
            WatchQueueEntry(id: q2, trackID: "glass-tides", title: "Glass Tides", artist: "Nova Reyes"),
            WatchQueueEntry(id: q3, trackID: "harbor", title: "Harbor Lights over the Northern Coast", artist: "Nova Reyes"),
            WatchQueueEntry(id: q4, trackID: "amber-current", title: "Amber Current", artist: "The Parallels"),
        ]

        let playback = WatchPlaybackSnapshot(
            isSignedIn: true,
            trackID: "low-tide",
            title: "Low Tide",
            artist: "Nova Reyes",
            isPlaying: false,
            isShuffled: false,
            repeatMode: .off,
            isFavorite: true,
            elapsed: 94,
            duration: 222,
            volume: 0.75,
            castDeviceName: nil,
            artworkData: artworkData,
            queue: queue,
            currentQueueID: q1
        )

        let browse = WatchBrowseSnapshot(
            recentlyPlayed: [
                WatchBrowseItem(id: "low-tide", kind: .track, title: "Low Tide", subtitle: "Nova Reyes"),
                WatchBrowseItem(id: "amber-current", kind: .track, title: "Amber Current", subtitle: "The Parallels"),
                WatchBrowseItem(id: "fieldnotes", kind: .track, title: "Fieldnotes", subtitle: "Mira Vale"),
            ],
            favorites: [
                WatchBrowseItem(id: "glass-tides", kind: .track, title: "Glass Tides", subtitle: "Nova Reyes"),
                WatchBrowseItem(id: "static-bloom", kind: .track, title: "Static Bloom", subtitle: "Okaro"),
            ],
            playlists: [
                WatchBrowseItem(id: "night-waves", kind: .playlist, title: "Night Waves", subtitle: ""),
            ]
        )

        state = WatchStatePayload(playback: playback, browse: browse, updatedAt: .now)
        return true
    }
    #endif

    private func applyStateData(_ data: Data) {
        guard let decoded = WatchBridgeWire.decodeState(data) else { return }
        state = decoded
        volume = decoded.playback.volume
    }

    private func applyContext(_ context: [String: Any]) {
        guard let data = context[WatchBridgeWire.stateKey] as? Data else { return }
        applyStateData(data)
    }

    private func applyOptimisticUpdate(for command: WatchCommand) {
        switch command {
        case .togglePlayPause:
            state.playback.isPlaying.toggle()
        case .setShuffle(let enabled):
            state.playback.isShuffled = enabled
        case .cycleRepeat:
            state.playback.repeatMode = switch state.playback.repeatMode {
            case .off: .all
            case .all: .one
            case .one: .off
            }
        case .toggleFavorite:
            state.playback.isFavorite.toggle()
        default:
            break
        }
    }

    // MARK: WCSessionDelegate (nonisolated callbacks extract Sendable values before hopping to MainActor)

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        let reachable = activationState == .activated && session.isReachable
        let stateData = session.receivedApplicationContext[WatchBridgeWire.stateKey] as? Data
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isReachable = reachable
            if let stateData {
                self.applyStateData(stateData)
            }
            if reachable {
                self.send(.requestRefresh)
            }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isReachable = reachable
            if reachable {
                self.send(.requestRefresh)
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let stateData = applicationContext[WatchBridgeWire.stateKey] as? Data else { return }
        Task { @MainActor [weak self] in
            self?.applyStateData(stateData)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let stateData = message[WatchBridgeWire.stateKey] as? Data else { return }
        Task { @MainActor [weak self] in
            self?.applyStateData(stateData)
        }
    }
}
