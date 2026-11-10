import Foundation
import MediaPlayer
import Observation

/// Connects the system's remote controls (lock screen, Control Center, headphone buttons, CarPlay, Mac media keys)
/// to `PlayerEngine`. Commands that make no sense right now are disabled, so the system greys them out.
///
/// Remote commands carry no way to be triggered from a test, so the logic lives in `PlayerEngine` (tested) and this
/// class only maps commands to it and keeps their enabled state in step.
@MainActor
public final class RemoteCommandService {
    private let engine: PlayerEngine
    private let center: MPRemoteCommandCenter
    private let setFavorite: (@MainActor (Track, Bool) async -> Void)?
    private var registrations: [(command: MPRemoteCommand, token: Any)] = []
    private var isObserving = true

    /// - Parameter setFavorite: called when the user taps "like" (track, wanted state); it should tell the server and
    ///   then update the engine (`PlayerEngine.setFavorite`). Without it the like button stays disabled.
    public init(
        engine: PlayerEngine,
        center: MPRemoteCommandCenter = .shared(),
        setFavorite: (@MainActor (Track, Bool) async -> Void)? = nil
    ) {
        self.engine = engine
        self.center = center
        self.setFavorite = setFavorite
        register()
        updateAvailability()
        observe()
    }

    /// Unregisters every handler (the shared command center outlives this object).
    public func stop() {
        isObserving = false
        for (command, token) in registrations { command.removeTarget(token) }
        registrations = []
    }

    // MARK: Registering

    private func register() {
        add(center.playCommand) { $0.engine.play() }
        add(center.pauseCommand) { $0.engine.pause() }
        add(center.togglePlayPauseCommand) { $0.engine.togglePlayPause() }
        add(center.nextTrackCommand) { $0.engine.next() }
        add(center.previousTrackCommand) { $0.engine.previous() }

        let seek = center.changePlaybackPositionCommand
        // Every handler below is `@Sendable` on purpose: MediaPlayer may call them from any queue, and a closure formed
        // in this `@MainActor` class would otherwise be bound to the main actor and crash the app off the main thread.
        let seekToken = seek.addTarget { @Sendable [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            Task { @MainActor in await self?.engine.seek(to: position) }
            return .success
        }
        registrations.append((seek, seekToken))

        let like = center.likeCommand
        like.localizedTitle = "Favorite"
        let likeToken = like.addTarget { @Sendable [weak self] _ in
            Task { @MainActor in
                guard let self, let track = self.engine.currentTrack, let setFavorite = self.setFavorite else { return }
                await setFavorite(track, !track.isFavorite)
            }
            return .success
        }
        registrations.append((like, likeToken))

        // Not offered: fixed-interval skips make no sense for music.
        for command in [center.skipForwardCommand, center.skipBackwardCommand, center.seekForwardCommand, center.seekBackwardCommand] {
            command.isEnabled = false
        }
    }

    private func add(_ command: MPRemoteCommand, _ action: @escaping @MainActor @Sendable (RemoteCommandService) -> Void) {
        let token = command.addTarget { @Sendable [weak self] _ in
            Task { @MainActor in if let self { action(self) } }
            return .success
        }
        registrations.append((command, token))
    }

    // MARK: Enabled state

    private func observe() {
        guard isObserving else { return }
        withObservationTracking {
            _ = engine.currentTrack
            _ = engine.queueState.currentIndex
            _ = engine.queueState.items.count
            _ = engine.repeatMode
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.isObserving else { return }
                self.updateAvailability()
                self.observe()
            }
        }
    }

    private func updateAvailability() {
        let hasTrack = engine.currentTrack != nil
        center.playCommand.isEnabled = hasTrack
        center.pauseCommand.isEnabled = hasTrack
        center.togglePlayPauseCommand.isEnabled = hasTrack
        center.previousTrackCommand.isEnabled = hasTrack
        center.nextTrackCommand.isEnabled = engine.queueState.indexAfterCurrent(automatic: false) != nil
        center.changePlaybackPositionCommand.isEnabled = hasTrack
        center.likeCommand.isEnabled = hasTrack && setFavorite != nil
        center.likeCommand.isActive = engine.currentTrack?.isFavorite ?? false
    }
}
