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

    private var player = AVQueuePlayer()
    private var currentItem: AVPlayerItem?
    private var nextItem: AVPlayerItem?
    private var pendingNextURL: URL?
    private var intendedPlaying = false
    private var observations: [NSKeyValueObservation] = []
    private var itemObservations: [ObjectIdentifier: NSKeyValueObservation] = [:]
    private var reportedFailureIDs: Set<ObjectIdentifier> = []
    private var timeObserver: Any?
    private var metricsTask: Task<Void, Never>?
    private var lastReportedMetrics: StreamMetrics?
    private nonisolated(unsafe) var accessLogObserver: NSObjectProtocol?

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
        if player.status == .failed {
            rebuildPlayer()
        }
        player.removeAllItems()
        itemObservations.removeAll()
        reportedFailureIDs.removeAll()
        resetMetrics()
        nextItem = nil
        pendingNextURL = next

        player.automaticallyWaitsToMinimizeStalling = !current.isFileURL

        let item = makeItem(current)
        currentItem = item
        player.insert(item, after: nil)

        intendedPlaying = autoplay
        autoplay ? player.play() : player.pause()
    }

    public func setNext(_ url: URL?) {
        pendingNextURL = url
        if let nextItem {
            player.remove(nextItem)
            itemObservations[ObjectIdentifier(nextItem)] = nil
            self.nextItem = nil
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
        reportedFailureIDs.removeAll()
        resetMetrics()
        currentItem = nil
        nextItem = nil
        pendingNextURL = nil
    }

    private func attachPlayer(_ target: AVQueuePlayer) {
        target.automaticallyWaitsToMinimizeStalling = true
        target.volume = max(0, min(1, userVolume * gainScale))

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
        nextItem = nil
        pendingNextURL = nil

        let fresh = AVQueuePlayer()
        player = fresh
        attachPlayer(fresh)
    }

    private func applyVolume() {
        player.volume = max(0, min(1, userVolume * gainScale))
    }

    private func materializeNextIfReady() {
        guard nextItem == nil, let url = pendingNextURL, let currentItem else { return }
        guard currentItem.status == .readyToPlay && intendedPlaying else { return }

        let item = makeItem(url)
        nextItem = item
        player.insert(item, after: currentItem)
    }

    private func makeItem(_ url: URL) -> AVPlayerItem {
        let asset: AVURLAsset
        if url.isFileURL {
            asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        } else {
            asset = AVURLAsset(url: url)
        }
        let item = AVPlayerItem(asset: asset)
        if !url.isFileURL {
            item.preferredForwardBufferDuration = 2
            item.canUseNetworkResourcesForLiveStreamingWhilePaused = false
        }
        itemObservations[ObjectIdentifier(item)] = item.observe(\.status) { @Sendable [weak self] observed, _ in
            let id = ObjectIdentifier(observed)
            let status = observed.status
            let message = observed.error?.localizedDescription
            Task { @MainActor in
                self?.itemStatusChanged(id, status: status, message: message)
            }
        }
        return item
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
        guard now !== currentItem else { return }

        if let previous = currentItem, previous.status == .failed || previous.error != nil {
            let previousID = ObjectIdentifier(previous)
            let reason = previous.error?.localizedDescription ?? "unknown error"
            currentItem = nil
            nextItem = nil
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
            nextItem = nil
            pendingNextURL = nil
            resetMetrics()
            onEvent?(.advancedToNext)
            reportFailureIfAny(now)
            inspectCurrentItemMetrics()
        } else if now == nil, currentItem != nil {
            currentItem = nil
            nextItem = nil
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
        var duration: TimeInterval?
        if let itemDuration = currentItem?.duration, itemDuration.isNumeric, itemDuration.seconds > 0 {
            duration = itemDuration.seconds
        }
        onEvent?(.timeChanged(elapsed: max(time.seconds, 0), duration: duration))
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
        let uri = lastEvent?.uri?.lowercased() ?? ""
        let isHLS = uri.contains(".m3u8") || uri.contains(".ts") || uri.contains("/hls")
        let accessLogBitrateKbps: Int? = {
            let indicated = lastEvent?.indicatedBitrate ?? 0
            let observed = lastEvent?.observedBitrate ?? 0
            let bps = indicated > 0 ? indicated : observed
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
            if let rate = try? await track.load(.estimatedDataRate), rate > 8000 {
                trackBitrateKbps = Int((Double(rate) / 1000.0).rounded())
            }
        }

        guard !Task.isCancelled, currentItem === item else { return }

        let bitrateKbps = isHLS ? (accessLogBitrateKbps ?? trackBitrateKbps) : (trackBitrateKbps ?? accessLogBitrateKbps)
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
}
