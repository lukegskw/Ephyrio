import AVFoundation
import Foundation

/// `PlaybackBackend` on top of `AVQueuePlayer`. Keeps at most two items loaded, the current one and the
/// preloaded next, for best-effort gapless transitions.
///
/// Audio session category, interruptions and route changes are handled by `AudioSessionController`.
@MainActor
public final class AVQueuePlayerBackend: PlaybackBackend {
    public var onEvent: (@MainActor (PlaybackEvent) -> Void)?
    private var userVolume: Float = 1
    private var gainScale: Float = 1
    public var volume: Float {
        get { userVolume }
        set {
            userVolume = min(max(newValue, 0), 1)
            applyVolume()
        }
    }
    public var normalizationGain: Float {
        get { gainScale }
        set {
            gainScale = min(max(newValue, 0), 1)
            applyVolume()
        }
    }

    private let player = AVQueuePlayer()
    private var currentItem: AVPlayerItem?
    private var nextItem: AVPlayerItem?
    private var intendedPlaying = false
    private var observations: [NSKeyValueObservation] = []
    private var itemObservations: [ObjectIdentifier: NSKeyValueObservation] = [:]
    private var timeObserver: Any?

    public init() {
        player.automaticallyWaitsToMinimizeStalling = true

        // AVFoundation calls these from whatever thread changed the property. Each closure is `@Sendable` so it is not
        // bound to the main actor (the Swift 6 runtime would crash the app off the main thread) and only hops over.
        observations.append(player.observe(\.currentItem) { @Sendable [weak self] _, _ in
            Task { @MainActor in self?.currentItemChanged() }
        })
        observations.append(player.observe(\.timeControlStatus) { @Sendable [weak self] _, _ in
            Task { @MainActor in self?.timeControlChanged() }
        })
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main
        ) { @Sendable [weak self] time in
            MainActor.assumeIsolated { self?.tick(time) }
        }
    }

    // MARK: PlaybackBackend

    public func load(current: URL, next: URL?, autoplay: Bool) {
        player.removeAllItems()
        itemObservations.removeAll()

        let item = makeItem(current)
        currentItem = item
        player.insert(item, after: nil)
        nextItem = nil
        setNext(next)

        intendedPlaying = autoplay
        autoplay ? player.play() : player.pause()
    }

    public func setNext(_ url: URL?) {
        if let nextItem {
            player.remove(nextItem)
            itemObservations[ObjectIdentifier(nextItem)] = nil
            self.nextItem = nil
        }
        guard let url, let currentItem else { return }
        let item = makeItem(url)
        nextItem = item
        player.insert(item, after: currentItem)
    }

    public func play() {
        intendedPlaying = true
        player.play()
    }

    public func pause() {
        intendedPlaying = false
        player.pause()
    }

    public func seek(to seconds: TimeInterval) async {
        let currentTimescale = currentItem?.currentTime().timescale ?? 0
        let timescale: CMTimeScale = currentTimescale > 0 ? currentTimescale : 600
        await player.seek(
            to: CMTime(seconds: seconds, preferredTimescale: timescale),
            toleranceBefore: .zero,
            toleranceAfter: .zero)
        tick(player.currentTime())
    }

    public func stop() {
        intendedPlaying = false
        player.pause()
        player.removeAllItems()
        itemObservations.removeAll()
        currentItem = nil
        nextItem = nil
    }

    // MARK: Observation

    private func applyVolume() {
        player.volume = max(0, min(1, userVolume * gainScale))
    }

    private func makeItem(_ url: URL) -> AVPlayerItem {
        // Without precise duration and timing, AVPlayer estimates byte offsets linearly on FLAC and VBR MP3
        // streams, which causes audio and synced lyrics to drift out of sync after seeking to a line.
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let item = AVPlayerItem(asset: asset)
        // The handler receives the observed item; only Sendable values (id, flag, message) cross to the main actor.
        itemObservations[ObjectIdentifier(item)] = item.observe(\.status) { @Sendable [weak self] observed, _ in
            let id = ObjectIdentifier(observed)
            let failed = observed.status == .failed
            let message = observed.error?.localizedDescription
            Task { @MainActor in self?.itemStatusChanged(id, failed: failed, message: message) }
        }
        return item
    }

    private func itemStatusChanged(_ id: ObjectIdentifier, failed: Bool, message: String?) {
        guard failed, let currentItem, ObjectIdentifier(currentItem) == id else { return }
        onEvent?(.itemFailed(message ?? "unknown error"))
    }

    private func reportFailureIfAny(_ item: AVPlayerItem) {
        guard item.status == .failed else { return }
        onEvent?(.itemFailed(item.error?.localizedDescription ?? "unknown error"))
    }

    /// `AVQueuePlayer` moves to the next item by itself when one ends. A settled `currentItem` that equals what we
    /// loaded means nothing happened (the KVO fires during our own reloads too); anything else is an advance or the end.
    private func currentItemChanged() {
        let now = player.currentItem
        guard now !== currentItem else { return }

        if let now, now === nextItem {
            currentItem = now
            nextItem = nil
            onEvent?(.advancedToNext)
            reportFailureIfAny(now)   // it may have failed while it was only preloaded
        } else if now == nil, currentItem != nil {
            currentItem = nil
            nextItem = nil
            onEvent?(.finishedQueue)
        }
    }

    private func timeControlChanged() {
        switch player.timeControlStatus {
        case .playing: onEvent?(.activityChanged(.playing))
        case .waitingToPlayAtSpecifiedRate: onEvent?(.activityChanged(.buffering))
        case .paused:
            // Pauses we asked for are reflected by the engine already; a pause while we meant to play
            // (system interruption) is handled in P2.4.
            if !intendedPlaying { onEvent?(.activityChanged(.paused)) }
        @unknown default: break
        }
    }

    private func tick(_ time: CMTime) {
        guard time.isNumeric else { return }
        var duration: TimeInterval?
        if let itemDuration = currentItem?.duration, itemDuration.isNumeric, itemDuration.seconds > 0 {
            duration = itemDuration.seconds
        }
        onEvent?(.timeChanged(elapsed: max(time.seconds, 0), duration: duration))
    }
}
