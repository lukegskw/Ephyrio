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
