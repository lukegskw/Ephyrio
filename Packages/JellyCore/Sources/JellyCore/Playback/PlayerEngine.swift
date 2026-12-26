import Foundation
import Observation

public enum PlayerError: Error, Equatable, Sendable {
    /// No stream URL could be built (signed out, or an unusable track id).
    case noStreamURL(trackID: String)
    case playbackFailed(String)

    /// Fallback English message for debugging/tests; UI displays localized keys via UserFacingError.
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
/// The order, shuffle and repeat rules live in `PlaybackQueue`; this class turns them into audio. The system audio
/// session (iOS/tvOS) is behind `AudioSessionController`: the engine claims it when playing, releases it when playback
/// ends, pauses on interruptions (and resumes if the system says so) and when the output device goes away.
@MainActor @Observable
public final class PlayerEngine {
    /// A restart threshold like most players: "previous" within the first seconds goes to the previous track,
    /// later it restarts the current one.
    static let restartThreshold: TimeInterval = 3
    public static let maxConsecutiveFailures = 3

    /// The full queue state (order, current entry, shuffle, repeat). Read-only: change it through the engine.
    public private(set) var queueState = PlaybackQueue()

    public var queue: [Track] { queueState.tracks }
    /// The queue entries with stable ids, for lists with drag-to-reorder.
    public var queueItems: [QueueItem] { queueState.items }
    public var currentIndex: Int? { queueState.currentIndex }
    public var currentTrack: Track? { queueState.currentTrack }
    public var repeatMode: RepeatMode { queueState.repeatMode }
    public var isShuffled: Bool { queueState.isShuffled }

    /// What the user asked for: true from "play" until "pause", even while buffering.
    public private(set) var isPlaying = false
    public private(set) var isBuffering = false
    /// Seconds into the current track.
    public private(set) var elapsed: TimeInterval = 0
    /// Seconds. Starts as the track's tagged length and is replaced by the real one once the audio reports it.
    public private(set) var duration: TimeInterval = 0
    /// App-local gain, kept across track changes and stops for this process.
    public private(set) var volume: Double
    public private(set) var replayGainMode: ReplayGainMode = .off
    public private(set) var error: PlayerError?
    public private(set) var failureRevision = 0
    public private(set) var lastFailure: PlayerError?
    /// Changes whenever the playback position jumps instead of flowing (new track, seek, restart, replay). The lock
    /// screen watches it to resync its own clock; ordinary ticks of `elapsed` do not change it.
    public private(set) var positionEpoch = 0
    /// Identifies the track being played: new for every track that starts (including a repeat or a replay), unchanged
    /// by pause, resume and seek, nil when nothing is playing. It doubles as the server's `PlaySessionId`.
    public private(set) var playSessionID: String?
    /// Incremented whenever playback reaches the natural end of the last track with repeat off.
    public private(set) var naturalEndRevision = 0
    /// True only while stopped at the natural end of the last track, before any subsequent play/pause/seek/load.
    public private(set) var endedNaturallyAtLastTrack = false
    /// What the badge shows about the playing track (delivery, codec, bitrate, sample rate). Starts as a baseline
    /// estimate and is refined as the audio layer reports live measurements.
    public private(set) var streamInfo: StreamInfo?
    /// Seconds of crossfade overlap between tracks; `0` is the gapless path.
    public private(set) var crossfadeDuration: TimeInterval = 0
    /// The real-time equalizer applied to the audio output.
    public private(set) var equalizerSettings = EqualizerSettings()

    @ObservationIgnored private let backend: PlaybackBackend
    @ObservationIgnored private let session: AudioSessionController?
    @ObservationIgnored private let localURL: @MainActor (Track) -> URL?
    @ObservationIgnored private let streamInfoProvider: @MainActor (Track, URL?) -> StreamInfo
    @ObservationIgnored private let streamURL: @MainActor (Track) -> URL?
    /// True once the queue ran out: `play()` then restarts the current track instead of resuming.
    @ObservationIgnored private var needsReload = false
    /// True while paused by an interruption (call, Siri...) that was cut in while playing.
    @ObservationIgnored private var resumeAfterInterruption = false
    /// Set by `restore`: until the user plays or seeks, the audio layer's clock is not trusted, because `AVPlayer` may
    /// report 0 for a moment before it has applied the restored position, which would wipe it.
    @ObservationIgnored private var keepsRestoredPosition = false
    /// True while the currently loaded stream is a local file (offline download or a `file://` URL). Local audio is
    /// trusted to report an accurate duration, unlike a remote VBR/progressive stream.
    @ObservationIgnored private var playingLocalFile = false
    @ObservationIgnored private var consecutiveFailures = 0

    /// - Parameters:
    ///   - session: the platform audio session; nil where there is none (macOS) or in tests that do not need it.
    ///   - streamInfoProvider: how to label a track before live measurements arrive; defaults to an original-quality baseline.
    ///   - streamURL: how to reach a track's audio right now (signed-in server, quality for the network).
    public init(
        backend: PlaybackBackend,
        session: AudioSessionController? = nil,
        localURL: @escaping @MainActor (Track) -> URL? = { _ in nil },
        streamInfoProvider: (@MainActor (Track, URL?) -> StreamInfo)? = nil,
        streamURL: @escaping @MainActor (Track) -> URL?
    ) {
        self.backend = backend
        volume = Double(backend.volume)
        self.session = session
        self.streamURL = streamURL
        self.localURL = localURL
        self.streamInfoProvider = streamInfoProvider ?? { track, local in
            StreamInfo.baseline(track: track, localURL: local, quality: .original)
        }
        backend.onEvent = { [weak self] event in self?.handle(event) }
        session?.onEvent = { [weak self] event in self?.handleSession(event) }
    }

    // MARK: Transport

    /// Replaces the queue and starts. `startingAt` is clamped; with `shuffled` and no index, a random track starts.
    /// Does nothing for an empty list. Repeat mode is kept.
    public func play(_ tracks: [Track], startingAt index: Int? = nil, shuffled: Bool = false) {
        guard !tracks.isEmpty else { return }
        consecutiveFailures = 0
        queueState.replace(with: tracks, startAt: index, shuffled: shuffled)
        load(from: queueState.currentIndex ?? 0, autoplay: true, forceReclaim: true)
    }

    public func play() {
        guard currentTrack != nil else { return }
        let wasPlaying = isPlaying
        consecutiveFailures = 0
        resumeAfterInterruption = false
        keepsRestoredPosition = false
        endedNaturallyAtLastTrack = false
        error = nil
        if needsReload, let currentIndex {
            load(from: currentIndex, autoplay: true)
        } else {
            session?.activate(forceReclaim: !wasPlaying)
            if playSessionID == nil {            // first play after a restore: a new listening session starts here
                playSessionID = UUID().uuidString
                positionEpoch += 1
            }
            isPlaying = true
            backend.play()
        }
    }

    public func pause() {
        resumeAfterInterruption = false   // a deliberate pause wins over any automatic resume
        pauseNow()
    }

    private func pauseNow() {
        isPlaying = false
        isBuffering = false
        endedNaturallyAtLastTrack = false
        backend.pause()
    }

    public func togglePlayPause() {
        isPlaying ? pause() : play()
    }

    public func setVolume(_ value: Double) {
        guard value.isFinite else { return }
        volume = min(max(value, 0), 1)
        backend.volume = Float(volume)
    }

    public func setReplayGainMode(_ mode: ReplayGainMode) {
        replayGainMode = mode
        applyNormalizationGain()
    }

    public func setCrossfadeDuration(_ duration: TimeInterval) {
        let clamped = min(max(duration, 0), Double(CrossfadeSettings.maxSeconds))
        crossfadeDuration = clamped
        backend.crossfadeDuration = clamped
    }

    public func setEqualizerSettings(_ settings: EqualizerSettings) {
        equalizerSettings = settings
        backend.equalizerSettings = settings
    }

    nonisolated public static func linearGain(for track: Track?, mode: ReplayGainMode) -> Float {
        guard mode != .off, let track else { return 1 }
        let gainDB: Double?
        switch mode {
        case .off:
            return 1
        case .track:
            gainDB = track.normalizationGain ?? track.albumNormalizationGain
        case .album:
            gainDB = track.albumNormalizationGain ?? track.normalizationGain
        }
        guard let gainDB, gainDB.isFinite else { return 1 }
        return Float(min(max(pow(10.0, gainDB / 20.0), 0.05), 1.0))
    }

    public func seek(to seconds: TimeInterval) async {
        guard currentTrack != nil else { return }
        keepsRestoredPosition = false
        endedNaturallyAtLastTrack = false
        let target = min(max(seconds, 0), duration > 0 ? duration : seconds)
        elapsed = target
        positionEpoch += 1
        await backend.seek(to: target)
    }

    /// Skips forward. At the end of the queue it wraps with repeat all and otherwise does nothing.
    public func next() {
        guard let next = queueState.indexAfterCurrent(automatic: false) else { return }
        consecutiveFailures = 0
        load(from: next, autoplay: true)
    }

    public func previous() {
        guard currentIndex != nil else { return }
        consecutiveFailures = 0
        if elapsed > Self.restartThreshold {
            Task { await seek(to: 0) }
        } else if let previous = queueState.indexBeforeCurrent {
            load(from: previous, autoplay: true)
        } else {
            Task { await seek(to: 0) }
        }
    }

    /// Empties the queue and goes silent. Repeat mode is kept.
    public func stop() {
        backend.stop()
        backend.normalizationGain = 1
        backend.currentTrackDuration = 0
        session?.deactivate()
        consecutiveFailures = 0
        resumeAfterInterruption = false
        playSessionID = nil
        queueState.clear()
        isPlaying = false
        isBuffering = false
        elapsed = 0
        duration = 0
        needsReload = false
        endedNaturallyAtLastTrack = false
        streamInfo = nil
        playingLocalFile = false
    }

    /// Brings back what `PlaybackStatePersister` saved: the queue, shuffle and repeat, and the current track *paused* at
    /// its saved position. Nothing plays until the user presses play. Ignored if something is already queued (the user
    /// was faster than the restore) or the saved queue has no current track.
    public func restore(_ saved: SavedPlayback) async {
        guard queueState.isEmpty, saved.queue.currentTrack != nil, let index = saved.queue.currentIndex else { return }
        queueState = saved.queue
        load(from: index, autoplay: false)
        guard let track = currentTrack else { return }

        // Too close to the end to be worth resuming there: start the track over.
        var position = max(saved.position, 0)
        if track.duration > 0, position >= track.duration - 3 { position = 0 }
        guard position > 0 else { return }

        keepsRestoredPosition = true
        elapsed = position
        positionEpoch += 1
        await backend.seek(to: position)
    }

    // MARK: Queue

    /// Plays right after the current track. With nothing playing, starts them instead.
    public func playNext(_ tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        guard currentTrack != nil else { play(tracks); return }
        queueState.playNext(tracks)
        refreshPreload()
    }

    /// Adds to the end of the queue. With nothing playing, starts them instead.
    public func addToQueue(_ tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        guard currentTrack != nil else { play(tracks); return }
        queueState.addToEnd(tracks)
        refreshPreload()
    }

    /// Removes the entry at `index`. Removing the playing one moves on to the next (or goes silent at the end).
    public func removeFromQueue(at index: Int) {
        switch queueState.remove(at: index) {
        case .notFound:
            break
        case .removed:
            refreshPreload()
        case .removedCurrent:
            if let replacement = queueState.currentIndex {
                load(from: replacement, autoplay: isPlaying)
            } else {
                backend.stop()
                session?.deactivate()
                playSessionID = nil
                isPlaying = false
                isBuffering = false
                elapsed = 0
                duration = 0
                needsReload = false
                endedNaturallyAtLastTrack = false
                streamInfo = nil
            }
        }
    }

    /// Moves an entry so it ends up at `to`. The playing track keeps playing.
    public func moveInQueue(from: Int, to: Int) {
        queueState.move(from: from, to: to)
        refreshPreload()
    }

    /// A drag in a SwiftUI list (`onMove`): `destination` counts positions in the list *before* the move, so moving an
    /// entry down by one is destination `from + 2`. Only one entry at a time (what the list's drag handle produces).
    public func moveInQueue(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        guard offsets.count == 1, let from = offsets.first else { return }
        moveInQueue(from: from, to: destination > from ? destination - 1 : destination)
    }

    /// Starts the entry at `index` (tapping a row in the queue).
    public func jump(to index: Int) {
        guard queueState.items.indices.contains(index) else { return }
        consecutiveFailures = 0
        load(from: index, autoplay: true)
    }

    /// Marks a track (wherever it is queued) as favorite or not, after the server accepted the change.
    public func setFavorite(_ value: Bool, forTrackID trackID: String) {
        queueState.setFavorite(value, forTrackID: trackID)
    }

    /// Turning it on keeps the current track playing and shuffles the rest; turning it off restores the original order.
    public func setShuffle(_ on: Bool) {
        queueState.setShuffled(on)
        refreshPreload()
    }

    public func setRepeat(_ mode: RepeatMode) {
        queueState.repeatMode = mode
        refreshPreload()
    }

    /// Reloads the currently loaded remote stream with the latest quality settings, preserving its playback position
    /// and play/pause state. Offline tracks stay untouched (only the preloaded next track is refreshed).
    public func reloadCurrentStreamForQualityChange() {
        guard let currentIndex, let track = currentTrack, !needsReload else { return }
        if resolvedLocalURL(track) != nil {
            refreshPreload()
            return
        }
        let position = elapsed
        let wasPlaying = isPlaying
        let nextURL = streamURL(track)
        let usesProgressiveOffset = position > 0.5 && nextURL.map(StreamURLBuilder.isProgressiveTranscodeURL) == true
        let needsSilentSeek = position > 0.5 && !usesProgressiveOffset

        load(
            from: currentIndex,
            autoplay: wasPlaying,
            startAt: usesProgressiveOffset ? position : nil,
            deferBackendPlay: needsSilentSeek
        )

        if needsSilentSeek {
            // Keep the visible clock anchored at `position` while the fresh item loads and seeks there silently, so
            // there is no brief intro blip or scrubber jump to 0:00.
            keepsRestoredPosition = true
            elapsed = position
            let epoch = positionEpoch
            Task { @MainActor [weak self] in
                guard let self, self.positionEpoch == epoch else { return }
                await self.backend.seek(to: position)
                guard self.positionEpoch == epoch else { return }
                if wasPlaying {
                    self.keepsRestoredPosition = false
                    if self.isPlaying {
                        self.backend.play()
                    }
                }
            }
        }
    }

    /// Recomputes the current track's baseline `streamInfo`. Used after routing changes (Chromecast connect/disconnect)
    /// where the delivery method and transcode codec change without a new track load.
    public func refreshStreamInfo() {
        guard let track = currentTrack else {
            streamInfo = nil
            return
        }
        streamInfo = streamInfoProvider(track, resolvedLocalURL(track))
    }

    // MARK: Loading

    /// Starts the first playable track at or after `index`, skipping tracks without a stream URL.
    private func load(from index: Int, autoplay: Bool, forceReclaim: Bool = false,
                      startAt: TimeInterval? = nil, deferBackendPlay: Bool = false) {
        var candidate = index
        while queueState.items.indices.contains(candidate) {
            let track = queueState.items[candidate].track
            let local = resolvedLocalURL(track)
            if let url = local ?? streamURL(track) {
                queueState.jump(to: candidate)
                positionEpoch += 1
                // A track that is only being made ready (paused) has not started a listening session yet.
                playSessionID = autoplay ? UUID().uuidString : nil
                keepsRestoredPosition = false
                endedNaturallyAtLastTrack = false

                let startURL: URL
                if let startAt, startAt > 0.5, StreamURLBuilder.isProgressiveTranscodeURL(url) {
                    startURL = StreamURLBuilder.withStartTimeTicks(startAt, on: url)
                    elapsed = startAt
                } else {
                    startURL = url
                    elapsed = 0
                }

                duration = track.duration
                error = nil
                needsReload = false
                streamInfo = streamInfoProvider(track, local)
                let wasPlaying = isPlaying
                isPlaying = autoplay
                isBuffering = false
                playingLocalFile = url.isFileURL
                if autoplay { session?.activate(forceReclaim: forceReclaim || !wasPlaying) }
                applyNormalizationGain()
                backend.currentTrackDuration = track.duration
                backend.load(current: startURL, next: preloadURL(), autoplay: autoplay && !deferBackendPlay)
                return
            }
            error = .noStreamURL(trackID: track.id)
            lastFailure = error; failureRevision += 1
            candidate += 1
        }
        // Nothing playable from here on.
        isPlaying = false
        isBuffering = false
        playSessionID = nil
        endedNaturallyAtLastTrack = false
        streamInfo = nil
        backend.stop()
        session?.deactivate()
    }

    private func applyNormalizationGain() {
        backend.normalizationGain = Self.linearGain(for: currentTrack, mode: replayGainMode)
        backend.nextNormalizationGain = Self.linearGain(for: nextPreloadTrack, mode: replayGainMode)
    }

    /// The downloaded file for `track`, when one exists on disk (a missing or empty file means "not downloaded").
    private func resolvedLocalURL(_ track: Track) -> URL? {
        guard let url = localURL(track), url.isFileURL,
              let values = try? FileManager.default.attributesOfItem(atPath: url.path),
              values[.type] as? FileAttributeType == .typeRegular,
              (values[.size] as? NSNumber)?.int64Value ?? 0 > 0 else { return nil }
        return url
    }

    private func audioURL(_ track: Track) -> URL? {
        resolvedLocalURL(track) ?? streamURL(track)
    }

    /// The URL of whatever plays after the current track ends on its own (honors shuffle order and repeat).
    private func preloadURL() -> URL? {
        nextPreloadTrack.flatMap { audioURL($0) }
    }

    /// The track that follows the current one on its own (honors shuffle order and repeat).
    private var nextPreloadTrack: Track? {
        guard let index = queueState.indexAfterCurrent(automatic: true) else { return nil }
        return queueState.items[index].track
    }

    /// Queue edits can change what follows the current track: tell the audio layer.
    private func refreshPreload() {
        guard currentTrack != nil, !needsReload else { return }
        backend.setNext(preloadURL())
        backend.nextNormalizationGain = Self.linearGain(for: nextPreloadTrack, mode: replayGainMode)
    }

    /// Index to try after a failure: strictly forward and never wrapping, so a queue of broken tracks cannot loop.
    private var nextIndexAfterFailure: Int? {
        guard let currentIndex, currentIndex + 1 < queueState.items.count else { return nil }
        return currentIndex + 1
    }

    // MARK: Backend events

    private func handle(_ event: PlaybackEvent) {
        switch event {
        case .advancedToNext:
            guard let next = queueState.indexAfterCurrent(automatic: true) else { return }
            queueState.jump(to: next)
            applyNormalizationGain()
            positionEpoch += 1
            playSessionID = UUID().uuidString
            endedNaturallyAtLastTrack = false
            elapsed = 0
            duration = currentTrack?.duration ?? 0
            error = nil
            if let track = currentTrack {
                streamInfo = streamInfoProvider(track, resolvedLocalURL(track))
                backend.currentTrackDuration = track.duration
                playingLocalFile = audioURL(track)?.isFileURL ?? false
            }
            backend.setNext(preloadURL())

        case .finishedQueue:
            // A track whose URL could not be preloaded ends the backend queue early: carry on if tracks remain.
            if let next = queueState.indexAfterCurrent(automatic: true) {
                load(from: next, autoplay: true)
            } else {
                isPlaying = false
                isBuffering = false
                elapsed = 0
                positionEpoch += 1
                playSessionID = nil
                needsReload = true
                endedNaturallyAtLastTrack = true
                naturalEndRevision += 1
                session?.deactivate()   // the music ended: let other apps have the audio back
            }

        case .activityChanged(let activity):
            switch activity {
            case .playing:
                isBuffering = false
            case .buffering: isBuffering = true
            case .paused: isBuffering = false
            }

        case .timeChanged(let seconds, let reportedDuration):
            if !keepsRestoredPosition {
                elapsed = seconds
                if seconds > 0.5 { consecutiveFailures = 0 }
            }
            let taggedDuration = currentTrack?.duration ?? 0
            let isLocalFile = playingLocalFile
            if let reportedDuration, reportedDuration.isFinite, reportedDuration > 0 {
                // Only adopt the backend's duration when it is authoritative: a local file, an untagged remote track, or
                // a value that grows past the current estimate. Never let an inaccurate remote VBR/progressive-MP3
                // `AVPlayerItem` estimate shrink `duration` below the server's exact `track.duration` (the `-0:00` bug).
                if isLocalFile || taggedDuration <= 0 || reportedDuration > duration {
                    duration = reportedDuration
                }
            }
            if seconds > duration, duration > 0 {
                duration = seconds
            }

        case .streamMetricsChanged(let metrics):
            if let current = streamInfo {
                streamInfo = current.merging(metrics)
            }

        case .itemFailed(let reason):
            error = .playbackFailed(reason)
            lastFailure = error; failureRevision += 1
            endedNaturallyAtLastTrack = false
            guard isPlaying else {
                needsReload = true
                playSessionID = nil
                return
            }
            consecutiveFailures += 1
            if consecutiveFailures < Self.maxConsecutiveFailures, let next = nextIndexAfterFailure {
                load(from: next, autoplay: true)
            } else {
                isPlaying = false
                isBuffering = false
                needsReload = true
                playSessionID = nil
                backend.stop()
                session?.deactivate()
            }
        }
    }

    // MARK: Audio session events

    private func handleSession(_ event: AudioSessionEvent) {
        switch event {
        case .interruptionBegan:
            guard isPlaying else { return }
            resumeAfterInterruption = true
            pauseNow()

        case .interruptionEnded(let shouldResume):
            let resume = resumeAfterInterruption && shouldResume
            resumeAfterInterruption = false
            if resume { play() }

        case .outputDeviceLost:
            resumeAfterInterruption = false
            if isPlaying { pauseNow() }

        case .mediaServicesReset:
            resumeAfterInterruption = false
            guard let currentIndex else { return }
            if isPlaying {
                // Rebuild the audio render pipeline cleanly after mediaserverd restarts, reclaiming focus.
                isPlaying = false
                load(from: currentIndex, autoplay: true)
            } else {
                needsReload = true
            }
        }
    }
}
