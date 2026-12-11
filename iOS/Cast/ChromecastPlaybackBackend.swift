import Foundation
import GoogleCast
import JellyCore

/// `PlaybackBackend` implementation driving an active `GCKCastSession`'s `GCKRemoteMediaClient`.
@MainActor
final class ChromecastPlaybackBackend: NSObject, PlaybackBackend {
    var onEvent: (@MainActor (PlaybackEvent) -> Void)?

    var volume: Float {
        get { session.currentDeviceVolume }
        set { session.setDeviceVolume(newValue) }
    }

    private let session: GCKCastSession
    private let metadataProvider: @MainActor () -> CastTrackMetadata?
    private var pendingNextURL: URL?
    private var pollTask: Task<Void, Never>?
    private var lastPlayerState: GCKMediaPlayerState = .unknown
    private var currentRequestID: Int?
    private var advancingNext = false

    init(session: GCKCastSession, metadataProvider: @escaping @MainActor () -> CastTrackMetadata?) {
        self.session = session
        self.metadataProvider = metadataProvider
        super.init()
        session.remoteMediaClient?.add(self)
        startPolling()
    }

    deinit {
        pollTask?.cancel()
    }

    func load(current: URL, next: URL?, autoplay: Bool) {
        pendingNextURL = next
        advancingNext = false
        loadMedia(url: current, autoplay: autoplay)
    }

    func setNext(_ url: URL?) {
        pendingNextURL = url
    }

    func play() {
        session.remoteMediaClient?.play()
    }

    func pause() {
        session.remoteMediaClient?.pause()
    }

    func seek(to seconds: TimeInterval) async {
        guard let client = session.remoteMediaClient else { return }
        let options = GCKMediaSeekOptions()
        options.interval = max(seconds, 0)
        client.seek(with: options)
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
        pendingNextURL = nil
        session.remoteMediaClient?.remove(self)
        session.remoteMediaClient?.stop()
    }

    private func loadMedia(url: URL, autoplay: Bool) {
        guard let client = session.remoteMediaClient else {
            onEvent?(.itemFailed("Cast media client unavailable"))
            return
        }

        let infoBuilder = GCKMediaInformationBuilder(contentURL: url)
        infoBuilder.streamType = .buffered
        infoBuilder.contentType = Self.inferContentType(for: url)

        if let meta = metadataProvider() {
            let metadata = GCKMediaMetadata(metadataType: .musicTrack)
            metadata.setString(meta.title, forKey: kGCKMetadataKeyTitle)
            metadata.setString(meta.artist, forKey: kGCKMetadataKeyArtist)
            if let album = meta.album {
                metadata.setString(album, forKey: kGCKMetadataKeyAlbumTitle)
            }
            if let artworkURL = meta.artworkURL {
                metadata.addImage(GCKImage(url: artworkURL, width: 600, height: 600))
            }
            infoBuilder.metadata = metadata
            if meta.duration > 0 {
                infoBuilder.streamDuration = meta.duration
            }
        }

        let loadOptions = GCKMediaLoadOptions()
        loadOptions.autoplay = autoplay
        let request = client.loadMedia(infoBuilder.build(), with: loadOptions)
        currentRequestID = Int(request.requestID)
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, !Task.isCancelled, let client = self.session.remoteMediaClient else { continue }
                let status = client.mediaStatus
                guard status?.playerState == .playing || status?.playerState == .buffering else { continue }
                let elapsed = max(client.approximateStreamPosition(), 0)
                let duration = status?.mediaInformation?.streamDuration
                let reportedDuration: TimeInterval? = if let duration, duration.isFinite, duration > 0 { duration } else { nil }
                self.onEvent?(.timeChanged(elapsed: elapsed, duration: reportedDuration))
            }
        }
    }

    private func handleMediaStatusUpdated(_ status: GCKMediaStatus?) {
        guard let status else { return }
        if status.playerState != lastPlayerState {
            lastPlayerState = status.playerState
            switch status.playerState {
            case .playing:
                advancingNext = false
                onEvent?(.activityChanged(.playing))
            case .buffering, .loading:
                onEvent?(.activityChanged(.buffering))
            case .paused:
                onEvent?(.activityChanged(.paused))
            case .idle:
                if status.idleReason == .finished, !advancingNext {
                    if let next = pendingNextURL {
                        advancingNext = true
                        pendingNextURL = nil
                        loadMedia(url: next, autoplay: true)
                        onEvent?(.advancedToNext)
                    } else {
                        onEvent?(.finishedQueue)
                    }
                } else if status.idleReason == .error {
                    onEvent?(.itemFailed("Chromecast playback failed"))
                }
            default:
                break
            }
        }

        if let client = session.remoteMediaClient {
            let elapsed = max(client.approximateStreamPosition(), 0)
            let duration = status.mediaInformation?.streamDuration
            let reportedDuration: TimeInterval? = if let duration, duration.isFinite, duration > 0 { duration } else { nil }
            if elapsed.isFinite {
                onEvent?(.timeChanged(elapsed: elapsed, duration: reportedDuration))
            }
        }
    }

    private static func inferContentType(for url: URL) -> String {
        let query = url.query?.lowercased() ?? ""
        if query.contains("transcodingcontainer=mp3") || query.contains("audiocodec=mp3") {
            return "audio/mpeg"
        }
        return "audio/mpeg"
    }
}

extension ChromecastPlaybackBackend: @preconcurrency GCKRemoteMediaClientListener {
    func remoteMediaClient(_ client: GCKRemoteMediaClient, didUpdate mediaStatus: GCKMediaStatus?) {
        handleMediaStatusUpdated(mediaStatus)
    }
}
