import Foundation
import Observation

public enum PlayerError: Error, Equatable, Sendable {
    /// No stream URL could be built (signed out, or an unusable track id).
    case noStreamURL(trackID: String)
    case playbackFailed(String)

    /// English text for the UI; localize with the rest of the copy (P6.5).
    public var message: String {
        switch self {
        case .noStreamURL: "This track can't be played right now. Sign in again and retry."
        case .playbackFailed(let reason): "Playback failed: \(reason)"
        }
    }
}

/// The single audio player of the app (one instance per process, shared by the phone/TV/Mac UI, CarPlay and
/// remote commands). Holds the queue and the observable playback state, and drives a `PlaybackBackend`.
///
/// P2.2 scope: play, pause, seek, next, previous and preloading the next track. Shuffle, repeat and queue
/// editing arrive with `PlaybackQueue` (P2.3); audio session and interruptions with P2.4.
@MainActor @Observable
public final class PlayerEngine {
    /// A restart threshold like most players: "previous" within the first seconds goes to the previous track,
    /// later it restarts the current one.
    static let restartThreshold: TimeInterval = 3

    public private(set) var queue: [Track] = []
    public private(set) var currentIndex: Int?
    public var currentTrack: Track? {
        guard let currentIndex, queue.indices.contains(currentIndex) else { return nil }
        return queue[currentIndex]
    }
    /// What the user asked for: true from "play" until "pause", even while buffering.
    public private(set) var isPlaying = false
    public private(set) var isBuffering = false
    /// Seconds into the current track.
    public private(set) var elapsed: TimeInterval = 0
    /// Seconds. Starts as the track's tagged length and is replaced by the real one once the audio reports it.
    public private(set) var duration: TimeInterval = 0
    public private(set) var error: PlayerError?

    @ObservationIgnored private let backend: PlaybackBackend
    @ObservationIgnored private let streamURL: @MainActor (Track) -> URL?
    /// True once the queue ran out: `play()` then restarts the current track instead of resuming.
    @ObservationIgnored private var needsReload = false

    /// - Parameter streamURL: how to reach a track's audio right now (signed-in server, quality for the network).
    public init(backend: PlaybackBackend, streamURL: @escaping @MainActor (Track) -> URL?) {
        self.backend = backend
        self.streamURL = streamURL
        backend.onEvent = { [weak self] event in self?.handle(event) }
    }

    // MARK: Transport

    /// Replaces the queue and starts at `index` (clamped). Does nothing for an empty list.
    public func play(_ tracks: [Track], startingAt index: Int = 0) {
        guard !tracks.isEmpty else { return }
        queue = tracks
        load(from: min(max(index, 0), tracks.count - 1), autoplay: true)
    }

    public func play() {
        guard currentTrack != nil else { return }
        error = nil
        if needsReload, let currentIndex {
            load(from: currentIndex, autoplay: true)
        } else {
            isPlaying = true
            backend.play()
        }
    }

    public func pause() {
        isPlaying = false
        isBuffering = false
        backend.pause()
    }

    public func togglePlayPause() {
        isPlaying ? pause() : play()
    }

    public func seek(to seconds: TimeInterval) async {
        guard currentTrack != nil else { return }
        let target = min(max(seconds, 0), duration > 0 ? duration : seconds)
        elapsed = target
        await backend.seek(to: target)
    }

    public func next() {
        guard let currentIndex, currentIndex + 1 < queue.count else { return }
        load(from: currentIndex + 1, autoplay: true)
    }

    public func previous() {
        guard let currentIndex else { return }
        if elapsed > Self.restartThreshold || currentIndex == 0 {
            Task { await seek(to: 0) }
        } else {
            load(from: currentIndex - 1, autoplay: true)
        }
    }

    /// Empties the queue and goes silent.
    public func stop() {
        backend.stop()
        queue = []
        currentIndex = nil
        isPlaying = false
        isBuffering = false
        elapsed = 0
        duration = 0
        needsReload = false
    }

    // MARK: Loading

    /// Starts the first playable track at or after `index`, skipping tracks without a stream URL.
    private func load(from index: Int, autoplay: Bool) {
        var candidate = index
        while queue.indices.contains(candidate) {
            if let url = streamURL(queue[candidate]) {
                currentIndex = candidate
                elapsed = 0
                duration = queue[candidate].duration
                error = nil
                needsReload = false
                isPlaying = autoplay
                isBuffering = false
                backend.load(current: url, next: preloadURL(after: candidate), autoplay: autoplay)
                return
            }
            error = .noStreamURL(trackID: queue[candidate].id)
            candidate += 1
        }
        // Nothing playable from here on.
        isPlaying = false
        isBuffering = false
        backend.stop()
    }

    private func preloadURL(after index: Int) -> URL? {
        queue.indices.contains(index + 1) ? streamURL(queue[index + 1]) : nil
    }

    // MARK: Backend events

    private func handle(_ event: PlaybackEvent) {
        switch event {
        case .advancedToNext:
            guard let currentIndex, currentIndex + 1 < queue.count else { return }
            self.currentIndex = currentIndex + 1
            elapsed = 0
            duration = queue[currentIndex + 1].duration
            error = nil
            backend.setNext(preloadURL(after: currentIndex + 1))

        case .finishedQueue:
            // A track whose URL could not be preloaded ends the backend queue early: carry on if tracks remain.
            if let currentIndex, currentIndex + 1 < queue.count {
                load(from: currentIndex + 1, autoplay: true)
            } else {
                isPlaying = false
                isBuffering = false
                elapsed = 0
                needsReload = true
            }

        case .activityChanged(let activity):
            switch activity {
            case .playing: isBuffering = false
            case .buffering: isBuffering = true
            case .paused: isBuffering = false
            }

        case .timeChanged(let seconds, let reportedDuration):
            elapsed = seconds
            if let reportedDuration, reportedDuration.isFinite, reportedDuration > 0 { duration = reportedDuration }

        case .itemFailed(let reason):
            error = .playbackFailed(reason)
            if let currentIndex, currentIndex + 1 < queue.count {
                load(from: currentIndex + 1, autoplay: true)
            } else {
                isPlaying = false
                isBuffering = false
                needsReload = true
                backend.stop()
            }
        }
    }
}
