import AVFoundation
import CoreAudioTypes
import Foundation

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
    public var nextNormalizationGain: Float {
        get { nextGainScale }
        set {
            nextGainScale = min(max(newValue, 0), 1)
            nextGainState?.setTargetGain(userVolume * nextGainScale)
        }
    }
    public var crossfadeDuration: TimeInterval {
        get { crossfadeSeconds }
        set { setCrossfadeDuration(newValue) }
    }
    public var equalizerSettings: EqualizerSettings {
        get { eqSettings }
        set { setEqualizerSettings(newValue) }
    }
    public var currentTrackDuration: TimeInterval {
        get { knownCurrentDuration ?? 0 }
        set { knownCurrentDuration = newValue > 0 ? newValue : nil }
    }

    private var player = AVQueuePlayer()
    private var currentItem: AVPlayerItem?
    private var currentLoadTask: Task<Void, Never>?
    private var currentLoadGeneration: UInt64 = 0
    private var nextItem: AVPlayerItem?
    private var pendingNextURL: URL?
    private var nextPreloadTask: Task<Void, Never>?
    private var nextPreloadGeneration: UInt64 = 0
    private var preloadingNextItemID: ObjectIdentifier?
    private var intendedPlaying = false
    private var observations: [NSKeyValueObservation] = []
    private var itemObservations: [ObjectIdentifier: NSKeyValueObservation] = [:]
    private var reportedFailureIDs: Set<ObjectIdentifier> = []
    private var timeObserver: Any?
    private var metricsTask: Task<Void, Never>?
    private var lastReportedMetrics: StreamMetrics?
    private nonisolated(unsafe) var accessLogObserver: NSObjectProtocol?

    // Progressive HTTP transcode seek state. A `StartTimeTicks` URL makes the server start the stream mid-track, so the
    // item's own clock is offset by `streamTimeOffset` seconds and its `duration` only covers the remainder.
    private var currentItemBaseURL: URL?
    private var streamTimeOffset: TimeInterval = 0
    private var knownCurrentDuration: TimeInterval?

    // Dual-deck crossfade.
    private var nextGainScale: Float = 1
    private var crossfadeSeconds: TimeInterval = 0
    private var standbyPlayer: AVQueuePlayer?
    private var standbyItem: AVPlayerItem?
    private var standbyItemObservation: NSKeyValueObservation?
    private var fadingOutPlayer: AVQueuePlayer?
    private var fadingOutGainState: DeckGainState?
    private var crossfadeTask: Task<Void, Never>?
    private var isCrossfading = false

    // Per-deck gain states bridged to the audio tap (real-time volume/ReplayGain/crossfade).
    private var currentGainState: DeckGainState?
    private var nextGainState: DeckGainState?
    private var standbyGainState: DeckGainState?

    // Real-time equalizer.
    private let equalizerTapState = EqualizerTapState()
    private var eqSettings = EqualizerSettings()
    private var eqAttachTasks: [ObjectIdentifier: Task<Void, Never>] = [:]

    public init() {
        accessLogObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemNewAccessLogEntry, object: nil, queue: nil
        ) { @Sendable [weak self] note in
            guard let item = note.object as? AVPlayerItem else { return }
            let id = ObjectIdentifier(item)
            Task { @MainActor in self?.accessLogEntryAdded(for: id) }
        }
        attachPlayer(player)
    }

    deinit {
        if let accessLogObserver {
            NotificationCenter.default.removeObserver(accessLogObserver)
        }
    }

    public func load(current: URL, next: URL?, autoplay: Bool) {
        cancelCrossfade()
        cancelCurrentLoad()
        cancelNextPreload()
        cancelEQAttachTasks()
        if player.status == .failed {
            rebuildPlayer()
        }
        player.removeAllItems()
        itemObservations.removeAll()
        reportedFailureIDs.removeAll()
        resetMetrics()
        nextItem = nil
        nextGainState = nil
        pendingNextURL = next
        clearStandby()

        if StreamURLBuilder.isProgressiveTranscodeURL(current),
           let offset = Self.startTimeTicks(in: current), offset > 0 {
            streamTimeOffset = offset
            currentItemBaseURL = StreamURLBuilder.withStartTimeTicks(0, on: current)
        } else {
            streamTimeOffset = 0
            currentItemBaseURL = current
        }

        player.automaticallyWaitsToMinimizeStalling = !current.isFileURL
        insertCurrentItem(url: current, autoplay: autoplay)
    }

    public func setNext(_ url: URL?) {
        // Same-URL guard: toggling the EQ (or any other refresh) that recomputes the same preload URL must never rip the
        // already-inserted `nextItem`/`standbyItem` out of the live player and re-insert it — that causes a stutter.
        if url == pendingNextURL {
            if url == nil && nextItem == nil && nextPreloadTask == nil && standbyItem == nil { return }
            if url != nil && (
                (crossfadeSeconds > 0 && standbyItem != nil) ||
                (crossfadeSeconds <= 0 && (nextItem != nil || nextPreloadTask != nil))
            ) {
                return
            }
        }
        pendingNextURL = url
        cancelNextPreload()
        if let nextItem {
            player.remove(nextItem)
            itemObservations[ObjectIdentifier(nextItem)] = nil
            self.nextItem = nil
            nextGainState = nil
        }
        if crossfadeSeconds > 0 {
            clearStandby()
        }
        materializeNextIfReady()
    }

    public func play() {
        if player.status == .failed {
            rebuildPlayer()
        }
        intendedPlaying = true
        player.play()
        materializeNextIfReady()
    }

    public func pause() {
        intendedPlaying = false
        cancelCrossfade()
        player.pause()
    }

    public func seek(to seconds: TimeInterval) async {
        cancelCrossfade()
        guard let item = currentItem else { return }

        // If the item is still loading, give it a brief window to report a status instead of seeking into `.unknown`.
        if item.status == .unknown {
            let deadline = ContinuousClock.now.advanced(by: .seconds(3))
            while item.status == .unknown, currentItem === item, ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(10))
            }
            guard currentItem === item, item.status != .failed else { return }
        }

        // Forced progressive HTTP transcode (`/Audio/{id}/stream.mp3?Static=false`): FFmpeg honors `StartTimeTicks`
        // via `-ss`, while byte-range seeking is unavailable on live stdout streams.
        if let baseURL = currentItemBaseURL, StreamURLBuilder.isProgressiveTranscodeURL(baseURL) {
            let target = max(seconds, 0)
            let seekURL = StreamURLBuilder.withStartTimeTicks(target, on: baseURL)
            streamTimeOffset = target

            cancelCurrentLoad()
            cancelNextPreload()
            cancelEQAttachTasks()
            player.removeAllItems()
            itemObservations.removeAll()
            reportedFailureIDs.removeAll()
            resetMetrics()
            nextItem = nil
            nextGainState = nil

            insertCurrentItem(url: seekURL, autoplay: intendedPlaying)

            onEvent?(.timeChanged(elapsed: target, duration: nil))
            return
        }

        // All direct-play HTTP streams, local files, and HLS streams support native `AVPlayer.seek` directly.
        let clampedTarget: TimeInterval
        if item.duration.isNumeric, item.duration.seconds.isFinite, item.duration.seconds > 0 {
            clampedTarget = min(max(seconds, 0), item.duration.seconds)
        } else {
            clampedTarget = max(seconds, 0)
        }
        let currentTimescale = item.currentTime().timescale
        let timescale: CMTimeScale = currentTimescale > 0 ? currentTimescale : 600
        await player.seek(
            to: CMTime(seconds: clampedTarget, preferredTimescale: timescale),
            toleranceBefore: .zero,
            toleranceAfter: .zero)
        tick(player.currentTime())
    }

    public func stop() {
        intendedPlaying = false
        cancelCrossfade()
        cancelCurrentLoad()
        cancelNextPreload()
        cancelEQAttachTasks()
        player.pause()
        player.removeAllItems()
        itemObservations.removeAll()
        reportedFailureIDs.removeAll()
        resetMetrics()
        currentItem = nil
        currentGainState = nil
        nextItem = nil
        nextGainState = nil
        pendingNextURL = nil
        clearStandby()
        streamTimeOffset = 0
        currentItemBaseURL = nil
        knownCurrentDuration = nil
    }

    private func attachPlayer(_ target: AVQueuePlayer, preserveStallingPolicy: Bool = false) {
        if !preserveStallingPolicy {
            target.automaticallyWaitsToMinimizeStalling = true
        }
        if !isCrossfading {
            target.volume = max(0, min(1, userVolume * gainScale))
        }

        observations.append(target.observe(\.currentItem) { @Sendable [weak self] _, _ in
            Task { @MainActor in self?.currentItemChanged() }
        })
        observations.append(target.observe(\.timeControlStatus) { @Sendable [weak self] _, _ in
            Task { @MainActor in self?.timeControlChanged() }
        })
        observations.append(target.observe(\.status) { @Sendable [weak self] _, _ in
            Task { @MainActor in self?.playerStatusChanged() }
        })
        timeObserver = target.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.2, preferredTimescale: 600), queue: .main
        ) { @Sendable [weak self] time in
            MainActor.assumeIsolated { self?.tick(time) }
        }
    }

    private func rebuildPlayer() {
        cancelCrossfade()
        cancelCurrentLoad()
        cancelNextPreload()
        cancelEQAttachTasks()
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        observations.removeAll()
        itemObservations.removeAll()
        reportedFailureIDs.removeAll()
        player.pause()
        player.removeAllItems()
        resetMetrics()
        currentItem = nil
        currentGainState = nil
        nextItem = nil
        nextGainState = nil
        pendingNextURL = nil
        clearStandby()
        streamTimeOffset = 0
        currentItemBaseURL = nil
        knownCurrentDuration = nil

        let fresh = AVQueuePlayer()
        player = fresh
        attachPlayer(fresh)
    }

    private func applyVolume() {
        guard !isCrossfading else { return }
        applyGain(userVolume * gainScale, to: player, gainState: currentGainState)
        nextGainState?.setTargetGain(userVolume * nextGainScale)
    }

    private func applyGain(_ gain: Float, to targetPlayer: AVQueuePlayer, gainState: DeckGainState?) {
        let clamped = max(0, min(1, gain))
        gainState?.setTargetGain(clamped)
        let desiredPlayerVolume: Float = (gainState?.isTapActive == true) ? 1.0 : clamped
        // Skip redundant writes to `AVPlayer.volume` so CoreAudio is not disturbed while playing.
        if targetPlayer.volume != desiredPlayerVolume {
            targetPlayer.volume = desiredPlayerVolume
        }
    }

    private func cancelCurrentLoad() {
        currentLoadGeneration &+= 1
        currentLoadTask?.cancel()
        currentLoadTask = nil
    }

    private func insertCurrentItem(url: URL, autoplay: Bool) {
        let (item, gainState) = makeItem(url, initialGain: userVolume * gainScale)
        currentItem = item
        currentGainState = gainState
        intendedPlaying = autoplay

        if looksLikeHLS(url) {
            player.insert(item, after: nil)
            autoplay ? player.play() : player.pause()
            return
        }

        // Prepare and attach the audio tap while `item` is still detached from `AVQueuePlayer`. Mutating
        // `currentItem.audioMix` after `player.play()` has already started rendering audio forces CoreAudio to rebuild
        // the live audio graph — most noticeable as a brief hiccup a few seconds into the first track after launch.
        currentLoadGeneration &+= 1
        let generation = currentLoadGeneration
        let expectedItemID = ObjectIdentifier(item)
        currentLoadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let tracks = (try? await item.asset.loadTracks(withMediaType: .audio)) ?? []
            if self.currentLoadGeneration == generation {
                self.currentLoadTask = nil
            }
            guard !Task.isCancelled,
                  self.currentLoadGeneration == generation,
                  let liveCurrent = self.currentItem,
                  ObjectIdentifier(liveCurrent) == expectedItemID else {
                return
            }
            gainState.setTargetGain(self.userVolume * self.gainScale)
            if let audioTrack = tracks.first {
                self.configureTapVolumeBridge(for: gainState)
                liveCurrent.audioMix = EqualizerAudioTap.makeAudioMix(
                    for: audioTrack, state: self.equalizerTapState, gainState: gainState
                )
            }
            self.player.insert(liveCurrent, after: nil)
            if self.intendedPlaying {
                self.player.play()
            } else {
                self.player.pause()
            }
        }
    }

    private func cancelNextPreload() {
        nextPreloadGeneration &+= 1
        nextPreloadTask?.cancel()
        nextPreloadTask = nil
        if let id = preloadingNextItemID {
            itemObservations[id] = nil
            preloadingNextItemID = nil
        }
    }

    private func materializeNextIfReady() {
        guard let url = pendingNextURL, let currentItem else { return }
        guard currentItem.status == .readyToPlay && intendedPlaying else { return }

        if crossfadeSeconds > 0 {
            guard standbyItem == nil else { return }
            materializeStandby(url: url)
        } else {
            guard nextItem == nil, nextPreloadTask == nil else { return }
            if looksLikeHLS(url) {
                let (item, gainState) = makeItem(url, initialGain: userVolume * nextGainScale)
                nextItem = item
                nextGainState = gainState
                player.insert(item, after: currentItem)
                return
            }

            // Prepare the next item's `AVAudioMix` while it is still detached from `AVQueuePlayer`. Attaching it later
            // when `AVQueuePlayer` pre-rolls `nextItem` (~5 s before the current track ends) mutates the live mix graph
            // and causes an audible hiccup near the end of the track.
            let expectedCurrentID = ObjectIdentifier(currentItem)
            nextPreloadGeneration &+= 1
            let generation = nextPreloadGeneration
            nextPreloadTask = Task { @MainActor [weak self] in
                guard let self else { return }
                let (item, gainState) = self.makeItem(url, initialGain: self.userVolume * self.nextGainScale)
                let itemID = ObjectIdentifier(item)
                self.preloadingNextItemID = itemID

                let tracks = (try? await item.asset.loadTracks(withMediaType: .audio)) ?? []
                if self.nextPreloadGeneration == generation {
                    self.nextPreloadTask = nil
                    self.preloadingNextItemID = nil
                }
                guard !Task.isCancelled,
                      self.nextPreloadGeneration == generation,
                      let liveCurrent = self.currentItem,
                      ObjectIdentifier(liveCurrent) == expectedCurrentID,
                      self.pendingNextURL == url,
                      self.crossfadeSeconds <= 0,
                      self.nextItem == nil else {
                    self.itemObservations[itemID] = nil
                    return
                }
                gainState.setTargetGain(self.userVolume * self.nextGainScale)
                if let audioTrack = tracks.first {
                    self.configureTapVolumeBridge(for: gainState)
                    item.audioMix = EqualizerAudioTap.makeAudioMix(
                        for: audioTrack, state: self.equalizerTapState, gainState: gainState
                    )
                }
                self.nextItem = item
                self.nextGainState = gainState
                self.player.insert(item, after: liveCurrent)
            }
        }
    }

    private func materializeStandby(url: URL) {
        let standby: AVQueuePlayer
        if let existing = standbyPlayer {
            standby = existing
            standby.removeAllItems()
        } else {
            standby = AVQueuePlayer()
            standbyPlayer = standby
        }
        standby.automaticallyWaitsToMinimizeStalling = !url.isFileURL
        standby.volume = 0
        standby.pause()

        let (item, gainState) = makeItem(url, initialGain: 0)
        standbyItem = item
        standbyGainState = gainState
        standby.insert(item, after: nil)

        standbyItemObservation?.invalidate()
        standbyItemObservation = item.observe(\.status) { @Sendable [weak self] observed, _ in
            let status = observed.status
            Task { @MainActor in self?.standbyItemStatusChanged(status) }
        }
    }

    private func clearStandby() {
        standbyItemObservation?.invalidate()
        standbyItemObservation = nil
        if let standbyItem {
            itemObservations[ObjectIdentifier(standbyItem)] = nil
        }
        standbyPlayer?.pause()
        standbyPlayer?.removeAllItems()
        standbyPlayer = nil
        standbyItem = nil
        standbyGainState = nil
    }

    private func standbyItemStatusChanged(_ status: AVPlayerItem.Status) {
        guard crossfadeSeconds > 0 else { return }
        switch status {
        case .failed:
            clearStandby()
        case .readyToPlay:
            if let standbyItem {
                attachAudioTapIfNeeded(to: standbyItem, gainState: standbyGainState)
            }
        default:
            break
        }
    }

    private func makeItem(_ url: URL, initialGain: Float) -> (AVPlayerItem, DeckGainState) {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let item = AVPlayerItem(asset: asset)
        if !url.isFileURL {
            item.preferredForwardBufferDuration = 2
            item.canUseNetworkResourcesForLiveStreamingWhilePaused = false
        }
        let gainState = DeckGainState(initialGain: initialGain)
        itemObservations[ObjectIdentifier(item)] = item.observe(\.status) { @Sendable [weak self] observed, _ in
            let id = ObjectIdentifier(observed)
            let status = observed.status
            let message = observed.error?.localizedDescription
            Task { @MainActor in
                self?.itemStatusChanged(id, status: status, message: message)
            }
        }
        return (item, gainState)
    }

    private func playerStatusChanged() {
        guard player.status == .failed else { return }
        let message = player.error?.localizedDescription ?? "unknown error"
        rebuildPlayer()
        onEvent?(.itemFailed(message))
    }

    private func itemStatusChanged(_ id: ObjectIdentifier, status: AVPlayerItem.Status, message: String?) {
        guard let currentItem, ObjectIdentifier(currentItem) == id else { return }
        switch status {
        case .failed:
            guard reportedFailureIDs.insert(id).inserted else { return }
            onEvent?(.itemFailed(message ?? "unknown error"))
        case .readyToPlay:
            materializeNextIfReady()
            inspectCurrentItemMetrics()
        default:
            break
        }
    }

    private func reportFailureIfAny(_ item: AVPlayerItem) {
        guard item.status == .failed else { return }
        let id = ObjectIdentifier(item)
        guard reportedFailureIDs.insert(id).inserted else { return }
        onEvent?(.itemFailed(item.error?.localizedDescription ?? "unknown error"))
    }

    private func currentItemChanged() {
        let now = player.currentItem
        // Ignore `player.currentItem == nil` notifications while a newly loaded `currentItem` is preparing its audio
        // mix before insertion (e.g. the async KVO from `player.removeAllItems()` during a track switch).
        if now == nil, currentLoadTask != nil { return }
        guard now !== currentItem else { return }

        cancelNextPreload()

        if let previous = currentItem, previous.status == .failed || previous.error != nil {
            let previousID = ObjectIdentifier(previous)
            let reason = previous.error?.localizedDescription ?? "unknown error"
            currentItem = nil
            currentGainState = nil
            nextItem = nil
            nextGainState = nil
            pendingNextURL = nil
            player.pause()
            player.removeAllItems()
            itemObservations.removeAll()
            if reportedFailureIDs.insert(previousID).inserted {
                onEvent?(.itemFailed(reason))
            }
            return
        }

        if let now, now === nextItem {
            currentItem = now
            currentGainState = nextGainState
            nextItem = nil
            nextGainState = nil
            pendingNextURL = nil
            applyVolume()
            resetMetrics()
            streamTimeOffset = 0
            currentItemBaseURL = (now.asset as? AVURLAsset).map { StreamURLBuilder.withStartTimeTicks(0, on: $0.url) }
            onEvent?(.advancedToNext)
            reportFailureIfAny(now)
            inspectCurrentItemMetrics()
        } else if now == nil, currentItem != nil {
            currentItem = nil
            currentGainState = nil
            nextItem = nil
            nextGainState = nil
            pendingNextURL = nil
            onEvent?(.finishedQueue)
        }
    }

    private func timeControlChanged() {
        switch player.timeControlStatus {
        case .playing:
            materializeNextIfReady()
            onEvent?(.activityChanged(.playing))
        case .waitingToPlayAtSpecifiedRate:
            onEvent?(.activityChanged(.buffering))
        case .paused:
            if !intendedPlaying { onEvent?(.activityChanged(.paused)) }
        @unknown default:
            break
        }
    }

    private func tick(_ time: CMTime) {
        guard time.isNumeric else { return }
        let elapsed = max(streamTimeOffset + time.seconds, 0)
        var duration: TimeInterval?
        if streamTimeOffset > 0 {
            // The item only holds the remainder after `streamTimeOffset`, so its `duration` is not the full track length.
            duration = nil
        } else if let itemDuration = currentItem?.duration, itemDuration.isNumeric, itemDuration.seconds > 0 {
            duration = itemDuration.seconds
        }
        onEvent?(.timeChanged(elapsed: elapsed, duration: duration))
        maybeStartCrossfade(elapsed: elapsed, duration: knownCurrentDuration ?? duration)
    }

    // MARK: Crossfade

    private func setCrossfadeDuration(_ duration: TimeInterval) {
        let clamped = min(max(duration, 0), Double(CrossfadeSettings.maxSeconds))
        let wasCrossfading = crossfadeSeconds > 0
        crossfadeSeconds = clamped
        let nowCrossfading = crossfadeSeconds > 0

        guard wasCrossfading != nowCrossfading else { return }
        cancelCrossfade()
        cancelNextPreload()
        if let nextItem {
            player.remove(nextItem)
            self.nextItem = nil
            nextGainState = nil
            itemObservations[ObjectIdentifier(nextItem)] = nil
        }
        clearStandby()
        materializeNextIfReady()
    }

    private func maybeStartCrossfade(elapsed: TimeInterval, duration: TimeInterval?) {
        guard crossfadeSeconds > 0, intendedPlaying, crossfadeTask == nil,
              let duration, duration.isFinite,
              let effectiveFade = CrossfadeSettings.effectiveDuration(requested: crossfadeSeconds, trackDuration: duration),
              let standbyItem, standbyItem.status == .readyToPlay,
              standbyPlayer != nil else { return }
        guard duration - elapsed <= effectiveFade, elapsed > 0.5 else { return }
        beginCrossfade(duration: effectiveFade)
    }

    private func beginCrossfade(duration effectiveFade: TimeInterval) {
        guard let standbyPlayer, let standbyItem, crossfadeTask == nil else { return }
        cancelCurrentLoad()
        cancelNextPreload()

        let outgoing = player
        let outgoingGainState = currentGainState
        let outgoingGain = gainScale

        detachPlayerObservers()

        fadingOutPlayer = outgoing
        fadingOutGainState = outgoingGainState
        player = standbyPlayer
        self.standbyPlayer = nil
        currentItem = standbyItem
        self.standbyItem = nil
        currentGainState = standbyGainState
        standbyGainState = nil
        standbyItemObservation?.invalidate()
        standbyItemObservation = nil
        pendingNextURL = nil
        streamTimeOffset = 0
        currentItemBaseURL = (standbyItem.asset as? AVURLAsset).map { StreamURLBuilder.withStartTimeTicks(0, on: $0.url) }

        isCrossfading = true
        gainScale = nextGainScale
        attachPlayer(player, preserveStallingPolicy: true)
        applyGain(0, to: player, gainState: currentGainState)
        player.play()

        resetMetrics()
        onEvent?(.advancedToNext)
        inspectCurrentItemMetrics()

        crossfadeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.runCrossfade(outgoing: outgoing, outgoingGain: outgoingGain, duration: effectiveFade)
        }
    }

    private func runCrossfade(outgoing: AVQueuePlayer, outgoingGain: Float, duration: TimeInterval) async {
        let start = ContinuousClock.now
        while !Task.isCancelled {
            let t = min(max((ContinuousClock.now - start) / .seconds(duration), 0), 1)
            let gains = CrossfadeSettings.equalPowerGains(progress: t)
            applyGain(userVolume * outgoingGain * gains.outgoing, to: outgoing, gainState: fadingOutGainState)
            applyGain(userVolume * gainScale * gains.incoming, to: player, gainState: currentGainState)
            if t >= 1 { break }
            try? await Task.sleep(for: .milliseconds(20))
        }
        guard !Task.isCancelled else { return }
        outgoing.pause()
        outgoing.removeAllItems()
        fadingOutPlayer = nil
        fadingOutGainState = nil
        crossfadeTask = nil
        isCrossfading = false
        applyVolume()
        materializeNextIfReady()
    }

    private func cancelCrossfade() {
        crossfadeTask?.cancel()
        crossfadeTask = nil
        isCrossfading = false
        if let fadingOutPlayer {
            fadingOutPlayer.pause()
            fadingOutPlayer.removeAllItems()
            self.fadingOutPlayer = nil
        }
        fadingOutGainState = nil
        applyVolume()
    }

    private func detachPlayerObservers() {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        observations.removeAll()
    }

    // MARK: Equalizer

    private func setEqualizerSettings(_ newValue: EqualizerSettings) {
        eqSettings = newValue
        equalizerTapState.update(newValue)
    }

    /// Attaches the real-time tap to an item, upfront and unconditionally (not gated on the EQ being enabled), so the
    /// tap owns volume/ReplayGain/crossfade gain from the very first sample. HLS streams are skipped: AVFoundation never
    /// calls a tap's `prepare` for them, so `isTapActive` stays false and `player.volume` keeps working on its own.
    private func attachAudioTapIfNeeded(to item: AVPlayerItem, gainState: DeckGainState?) {
        guard let gainState, item.audioMix == nil else { return }
        if let url = (item.asset as? AVURLAsset)?.url, looksLikeHLS(url) { return }

        configureTapVolumeBridge(for: gainState)

        // Synchronous fast path: once an item is ready, its tracks are already in memory (no network round-trip).
        if let audioTrack = item.tracks.compactMap(\.assetTrack).first(where: { $0.mediaType == .audio }) {
            item.audioMix = EqualizerAudioTap.makeAudioMix(for: audioTrack, state: equalizerTapState, gainState: gainState)
            return
        }

        // Async fallback for items whose tracks are not loaded yet.
        let id = ObjectIdentifier(item)
        eqAttachTasks[id]?.cancel()
        eqAttachTasks[id] = Task { @MainActor [weak self, weak item] in
            defer { self?.eqAttachTasks[id] = nil }
            guard let self, let item, item.audioMix == nil else { return }
            let tracks = (try? await item.asset.loadTracks(withMediaType: .audio)) ?? []
            guard !Task.isCancelled, item.audioMix == nil, let audioTrack = tracks.first else { return }
            item.audioMix = EqualizerAudioTap.makeAudioMix(for: audioTrack, state: self.equalizerTapState, gainState: gainState)
        }
    }

    /// Bridges tap activation to `AVPlayer.volume` for active decks only (never for `nextGainState` while `nextItem` is
    /// still queued behind `currentItem`), skipping redundant writes that could disturb live playback.
    private func configureTapVolumeBridge(for gainState: DeckGainState) {
        gainState.onTapActiveChanged = { @Sendable [weak self, weak gainState] active in
            Task { @MainActor in
                guard let self, let gainState, let targetPlayer = self.activePlayer(for: gainState) else { return }
                if active {
                    if targetPlayer.volume != 1.0 {
                        targetPlayer.volume = 1.0
                    }
                } else if self.currentGainState === gainState {
                    let target = gainState.targetGain
                    if targetPlayer.volume != target {
                        targetPlayer.volume = target
                    }
                }
            }
        }
    }

    /// The player whose live `volume` is currently owned by `gainState` (never the preloaded `nextGainState`, which
    /// shares `player` with `currentItem` until `currentItemChanged()` promotes it).
    private func activePlayer(for gainState: DeckGainState) -> AVQueuePlayer? {
        if currentGainState === gainState {
            return player
        } else if standbyGainState === gainState {
            return standbyPlayer
        } else if fadingOutGainState === gainState {
            return fadingOutPlayer
        }
        return nil
    }

    private func looksLikeHLS(_ url: URL) -> Bool {
        StreamMetrics.isHLSURL(url)
    }

    private func cancelEQAttachTasks() {
        for task in eqAttachTasks.values { task.cancel() }
        eqAttachTasks.removeAll()
    }

    // MARK: Stream metrics

    private func resetMetrics() {
        metricsTask?.cancel()
        metricsTask = nil
        lastReportedMetrics = nil
    }

    private func accessLogEntryAdded(for id: ObjectIdentifier) {
        guard let currentItem, ObjectIdentifier(currentItem) == id else { return }
        inspectCurrentItemMetrics()
    }

    private func inspectCurrentItemMetrics() {
        guard let item = currentItem else { return }
        metricsTask?.cancel()
        metricsTask = Task { @MainActor [weak self] in
            await self?.collectMetrics(for: item)
        }
    }

    private func collectMetrics(for item: AVPlayerItem) async {
        let lastEvent = item.accessLog()?.events.last
        let isHLS = StreamMetrics.isHLSURI(lastEvent?.uri)
        let isProgressiveTranscode = (item.asset as? AVURLAsset).map {
            StreamURLBuilder.isProgressiveTranscodeURL($0.url)
        } ?? false
        // Only trust `indicatedBitrate` (the manifest's declared encoding rate). `observedBitrate` measures
        // instantaneous network download throughput and fluctuates wildly across play/pause bursts.
        let indicatedBitrateKbps: Int? = {
            let bps = lastEvent?.indicatedBitrate ?? 0
            guard bps > 0 else { return nil }
            let kbps = Int((bps / 1000.0).rounded())
            return kbps >= 8 ? kbps : nil
        }()

        let tracks = (try? await item.asset.loadTracks(withMediaType: .audio)) ?? []
        guard !Task.isCancelled, currentItem === item else { return }

        var codec: String?
        var sampleRateHz: Int?
        var bitDepth: Int?
        var trackBitrateKbps: Int?

        if let track = tracks.first {
            if let desc = (try? await track.load(.formatDescriptions))?.first {
                codec = StreamMetrics.codecName(for: CMFormatDescriptionGetMediaSubType(desc))
                if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee {
                    if asbd.mSampleRate > 0 { sampleRateHz = Int(asbd.mSampleRate.rounded()) }
                    if asbd.mBitsPerChannel > 0 {
                        bitDepth = Int(asbd.mBitsPerChannel)
                    } else if asbd.mFormatID == kAudioFormatAppleLossless || asbd.mFormatID == kAudioFormatFLAC {
                        bitDepth = Self.appleLosslessBitDepth(flags: asbd.mFormatFlags)
                    }
                }
            }
            if !isProgressiveTranscode, let rate = try? await track.load(.estimatedDataRate), rate > 8000 {
                trackBitrateKbps = Int((Double(rate) / 1000.0).rounded())
            }
        }

        guard !Task.isCancelled, currentItem === item else { return }

        let bitrateKbps = isHLS ? (indicatedBitrateKbps ?? trackBitrateKbps) : (trackBitrateKbps ?? indicatedBitrateKbps)
        let metrics = StreamMetrics(codec: codec, bitrateKbps: bitrateKbps,
                                    sampleRateHz: sampleRateHz, bitDepth: bitDepth, isHLS: isHLS)

        guard codec != nil || bitrateKbps != nil || sampleRateHz != nil || isHLS else { return }
        guard metrics != lastReportedMetrics else { return }
        lastReportedMetrics = metrics
        onEvent?(.streamMetricsChanged(metrics))
    }

    /// Apple Lossless stores its source bit depth in `mFormatFlags` (16/20/24/32).
    private static func appleLosslessBitDepth(flags: AudioFormatFlags) -> Int? {
        switch flags {
        case kAppleLosslessFormatFlag_16BitSourceData: return 16
        case kAppleLosslessFormatFlag_20BitSourceData: return 20
        case kAppleLosslessFormatFlag_24BitSourceData: return 24
        case kAppleLosslessFormatFlag_32BitSourceData: return 32
        default: return nil
        }
    }

    /// The `StartTimeTicks` (Jellyfin) value of `url` in seconds, or `nil` when absent/unparseable.
    private static func startTimeTicks(in url: URL) -> TimeInterval? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let query = components.percentEncodedQuery else { return nil }
        for pair in query.split(separator: "&", omittingEmptySubsequences: true) {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, parts[0].lowercased() == "starttimeticks" else { continue }
            guard let ticks = Double(parts[1]) else { return nil }
            return ticks / 10_000_000.0
        }
        return nil
    }
}
