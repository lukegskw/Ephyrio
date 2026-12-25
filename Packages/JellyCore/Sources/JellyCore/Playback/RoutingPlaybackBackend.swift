import Foundation

/// Hot-swaps between the local audio backend and an active remote output (such as Chromecast)
/// underneath a single `PlayerEngine`, keeping events from the inactive backend isolated.
@MainActor
public final class RoutingPlaybackBackend: PlaybackBackend {
    public var onEvent: (@MainActor (PlaybackEvent) -> Void)?
    public let local: any PlaybackBackend
    private var remote: (any PlaybackBackend)?

    public var isUsingRemote: Bool { remote != nil }
    private var active: any PlaybackBackend { remote ?? local }

    public var volume: Float {
        get { active.volume }
        set { active.volume = newValue }
    }
    public var normalizationGain: Float {
        get { local.normalizationGain }
        set { local.normalizationGain = newValue }
    }
    public var nextNormalizationGain: Float {
        get { local.nextNormalizationGain }
        set { local.nextNormalizationGain = newValue }
    }
    public var crossfadeDuration: TimeInterval {
        get { local.crossfadeDuration }
        set { local.crossfadeDuration = newValue }
    }
    public var equalizerSettings: EqualizerSettings {
        get { local.equalizerSettings }
        set { local.equalizerSettings = newValue }
    }
    public var currentTrackDuration: TimeInterval {
        get { local.currentTrackDuration }
        set { local.currentTrackDuration = newValue }
    }

    public init(local: any PlaybackBackend) {
        self.local = local
        local.onEvent = { [weak self] event in
            self?.forward(event, fromRemote: false)
        }
    }

    public func load(current: URL, next: URL?, autoplay: Bool) {
        active.load(current: current, next: next, autoplay: autoplay)
    }

    public func setNext(_ url: URL?) {
        active.setNext(url)
    }

    public func play() {
        active.play()
    }

    public func pause() {
        active.pause()
    }

    public func seek(to seconds: TimeInterval) async {
        await active.seek(to: seconds)
    }

    public func stop() {
        active.stop()
    }

    /// Transfers active playback to a remote backend, pausing local output and isolating local events.
    public func activateRemote(
        _ remoteBackend: any PlaybackBackend,
        currentURL: URL?,
        nextURL: URL?,
        position: TimeInterval,
        shouldPlay: Bool
    ) {
        local.pause()
        remote?.onEvent = nil
        remote = remoteBackend
        remoteBackend.onEvent = { [weak self] event in
            self?.forward(event, fromRemote: true)
        }
        guard let currentURL else { return }
        remoteBackend.load(current: currentURL, next: nextURL, autoplay: shouldPlay)
        if position > 0.5 {
            Task { @MainActor [weak remoteBackend] in
                await remoteBackend?.seek(to: position)
            }
        }
    }

    /// Returns control to the local backend paused so disconnecting never blasts audio out of the speaker.
    public func deactivateRemote(resumeURL: URL?, nextURL: URL?, position: TimeInterval) {
        guard let oldRemote = remote else { return }
        oldRemote.onEvent = nil
        remote = nil
        guard let resumeURL else { return }
        local.load(current: resumeURL, next: nextURL, autoplay: false)
        if position > 0.5 {
            Task { @MainActor [weak local] in
                await local?.seek(to: position)
            }
        }
    }

    private func forward(_ event: PlaybackEvent, fromRemote: Bool) {
        guard fromRemote == isUsingRemote else { return }
        onEvent?(event)
    }
}
