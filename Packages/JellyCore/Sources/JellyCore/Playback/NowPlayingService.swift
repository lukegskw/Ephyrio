import Foundation
import MediaPlayer
import Observation

public enum NowPlayingState: Sendable, Equatable {
    case playing
    case paused
    case stopped
}

/// Where "now playing" information goes: the system (lock screen, Control Center, Mac media keys) or a fake in tests.
@MainActor
public protocol NowPlayingPublishing: AnyObject {
    /// `nil` info clears the entry.
    func publish(_ info: [String: Any]?, state: NowPlayingState)
}

@MainActor
public final class SystemNowPlayingPublisher: NowPlayingPublishing {
    public init() {}

    public func publish(_ info: [String: Any]?, state: NowPlayingState) {
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = info
        // Required on macOS so the media keys know which app owns playback; harmless elsewhere.
        center.playbackState = switch state {
        case .playing: .playing
        case .paused: .paused
        case .stopped: .stopped
        }
    }
}

/// Keeps the system's "now playing" entry in step with `PlayerEngine`: title, artist, album, cover, duration, queue
/// position and the playback clock.
///
/// The system extrapolates the clock from `elapsed` + `rate`, so this only republishes on real changes (track,
/// play/pause, queue position, duration, a position jump), never on every tick of `elapsed`.
///
/// Artwork needs a platform image (`UIImage`/`NSImage`), which `JellyCore` must not touch, so the app passes
/// `makeArtwork`; downloading is also injected (`loadArtwork`).
@MainActor
public final class NowPlayingService {
    private let engine: PlayerEngine
    private let publisher: NowPlayingPublishing
    private let loadArtwork: @Sendable (ImageRef) async -> Data?
    private let makeArtwork: @MainActor (Data) -> MPMediaItemArtwork?

    private var artwork: MPMediaItemArtwork?
    private var artworkRef: ImageRef?
    private var loadingRef: ImageRef?
    private var artworkTask: Task<Void, Never>?
    private var isObserving = true

    public init(
        engine: PlayerEngine,
        publisher: NowPlayingPublishing,
        loadArtwork: @escaping @Sendable (ImageRef) async -> Data?,
        makeArtwork: @escaping @MainActor (Data) -> MPMediaItemArtwork?
    ) {
        self.engine = engine
        self.publisher = publisher
        self.loadArtwork = loadArtwork
        self.makeArtwork = makeArtwork
        refresh()
        observe()
    }

    /// Stops following the engine and clears the entry.
    public func stop() {
        isObserving = false
        artworkTask?.cancel()
        publisher.publish(nil, state: .stopped)
    }

    // MARK: Observing

    private func observe() {
        guard isObserving else { return }
        withObservationTracking {
            // Not `elapsed`: ticks every half second would flood the system. `positionEpoch` marks the real jumps.
            _ = engine.currentTrack
            _ = engine.isPlaying
            _ = engine.duration
            _ = engine.positionEpoch
            _ = engine.queueState.currentIndex
            _ = engine.queueState.items.count
        } onChange: { [weak self] in
            // Fires just before the change lands; refresh after it did.
            Task { @MainActor in
                guard let self, self.isObserving else { return }
                self.refresh()
                self.observe()
            }
        }
    }

    // MARK: Publishing

    private func refresh() {
        guard let track = engine.currentTrack else {
            artworkTask?.cancel()
            loadingRef = nil
            artwork = nil
            artworkRef = nil
            publisher.publish(nil, state: .stopped)
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artistName,
            MPMediaItemPropertyPlaybackDuration: engine.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: engine.elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: engine.isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyIsLiveStream: false,
            MPNowPlayingInfoPropertyPlaybackQueueCount: engine.queueState.items.count,
        ]
        if let index = engine.currentIndex { info[MPNowPlayingInfoPropertyPlaybackQueueIndex] = index }
        if let album = track.album { info[MPMediaItemPropertyAlbumTitle] = album.name }
        if let albumArtist = track.albumArtistName { info[MPMediaItemPropertyAlbumArtist] = albumArtist }
        if let number = track.trackNumber { info[MPMediaItemPropertyAlbumTrackNumber] = number }

        updateArtwork(for: track)
        if let artwork, artworkRef == track.image { info[MPMediaItemPropertyArtwork] = artwork }

        publisher.publish(info, state: engine.isPlaying ? .playing : .paused)
    }

    /// Keeps the cover of the same album across tracks, drops a stale one, and fetches a missing one.
    private func updateArtwork(for track: Track) {
        let wanted = track.image
        if artworkRef != wanted {
            artwork = nil
            artworkRef = nil
        }
        guard let wanted, artworkRef == nil, loadingRef != wanted else { return }

        artworkTask?.cancel()
        loadingRef = wanted
        artworkTask = Task { [loadArtwork] in
            let data = await loadArtwork(wanted)
            guard !Task.isCancelled else { return }
            self.finishLoadingArtwork(for: wanted, data: data)
        }
    }

    private func finishLoadingArtwork(for ref: ImageRef, data: Data?) {
        guard loadingRef == ref else { return }
        loadingRef = nil
        // The track may have changed while the image was downloading.
        guard engine.currentTrack?.image == ref, let data, let made = makeArtwork(data) else { return }
        artwork = made
        artworkRef = ref
        refresh()
    }
}
