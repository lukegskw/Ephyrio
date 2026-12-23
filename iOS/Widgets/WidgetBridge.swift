#if os(iOS)
import ActivityKit
import Foundation
import JellyCore
import Observation
import UIKit
import WidgetKit

@MainActor
protocol LiveActivityDriver: AnyObject {
    var areActivitiesEnabled: Bool { get }
    func start(attributes: EphyrioNowPlayingAttributes, state: EphyrioNowPlayingAttributes.ContentState)
    func update(_ state: EphyrioNowPlayingAttributes.ContentState)
    func end()
}

final class LiveActivityBox: @unchecked Sendable {
    private let activity: Activity<EphyrioNowPlayingAttributes>

    init(_ activity: Activity<EphyrioNowPlayingAttributes>) {
        self.activity = activity
    }

    func update(_ content: ActivityContent<EphyrioNowPlayingAttributes.ContentState>) async {
        await activity.update(content)
    }

    func end() async {
        await activity.end(nil, dismissalPolicy: .immediate)
    }
}

@MainActor
final class SystemLiveActivityDriver: LiveActivityDriver {
    private var activity: LiveActivityBox?
    private var pending: Task<Void, Never>?

    var areActivitiesEnabled: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    func start(attributes: EphyrioNowPlayingAttributes, state: EphyrioNowPlayingAttributes.ContentState) {
        guard areActivitiesEnabled else { return }
        if activity != nil {
            update(state)
            return
        }
        let content = ActivityContent(state: state, staleDate: nil)
        do {
            activity = LiveActivityBox(try Activity.request(attributes: attributes, content: content))
        } catch {
            activity = nil
        }
    }

    func update(_ state: EphyrioNowPlayingAttributes.ContentState) {
        let content = ActivityContent(state: state, staleDate: nil)
        let target = activity
        let previous = pending
        pending = Task { @MainActor in
            await previous?.value
            await target?.update(content)
        }
    }

    func end() {
        let target = activity
        activity = nil
        let previous = pending
        pending = Task { @MainActor in
            await previous?.value
            await target?.end()
        }
    }
}

@MainActor
final class WidgetBridge {
    private let player: PlayerEngine
    private let store: WidgetSnapshotStore
    private let driver: any LiveActivityDriver
    private let isSignedIn: @MainActor () -> Bool
    private let isSigningOut: @MainActor () -> Bool
    private let now: @MainActor () -> Date
    private let loadArtwork: @MainActor (ImageRef) async -> Data?
    private let reloadTimelines: @MainActor () -> Void

    private var started = false
    private var observationGeneration = 0
    private var artworkTask: Task<Void, Never>?
    private var artworkTrackID: String?
    private var artworkRef: ImageRef?
    private var artworkFileName: String?
    private var hasLiveActivity = false

    init(
        player: PlayerEngine,
        store: WidgetSnapshotStore = WidgetSnapshotStore(),
        driver: any LiveActivityDriver = SystemLiveActivityDriver(),
        isSignedIn: @escaping @MainActor () -> Bool,
        isSigningOut: @escaping @MainActor () -> Bool = { false },
        now: @escaping @MainActor () -> Date = { Date() },
        loadArtwork: @escaping @MainActor (ImageRef) async -> Data? = { _ in nil },
        reloadTimelines: @escaping @MainActor () -> Void = {
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetAppGroup.widgetKind)
        }
    ) {
        self.player = player
        self.store = store
        self.driver = driver
        self.isSignedIn = isSignedIn
        self.isSigningOut = isSigningOut
        self.now = now
        self.loadArtwork = loadArtwork
        self.reloadTimelines = reloadTimelines
    }

    func start() {
        guard !started else { return }
        started = true
        observe()
        publish()
    }

    func notifySessionChanged() {
        if isSignedIn(), !isSigningOut() {
            publish()
        } else {
            clear()
        }
    }

    private func observe() {
        observationGeneration += 1
        let generation = observationGeneration
        withObservationTracking {
            _ = isSignedIn()
            _ = player.currentTrack
            _ = player.isPlaying
            _ = player.positionEpoch
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.observationGeneration == generation else { return }
                if self.isSignedIn(), !self.isSigningOut() {
                    self.publish()
                } else {
                    self.clear()
                }
                self.observe()
            }
        }
    }

    private func publish() {
        guard isSignedIn(), !isSigningOut() else {
            clear(signedIn: false)
            return
        }
        guard let track = player.currentTrack else {
            clear(signedIn: true)
            return
        }
        ensureArtwork(for: track)
        let duration = player.duration > 0 ? player.duration : track.duration
        let elapsed = player.elapsed
        let updatedAt = now()
        let artworkName = artworkTrackID == track.id ? artworkFileName : nil
        let snapshot = WidgetNowPlayingSnapshot(
            isSignedIn: true,
            trackID: track.id,
            title: track.title,
            artist: track.artistName,
            album: track.album?.name,
            isPlaying: player.isPlaying,
            isFavorite: track.isFavorite,
            elapsed: elapsed,
            duration: duration,
            updatedAt: updatedAt,
            artworkFileName: artworkName
        )
        store.save(snapshot)
        let state = EphyrioNowPlayingAttributes.ContentState(
            trackID: track.id,
            title: track.title,
            artist: track.artistName,
            album: track.album?.name,
            isPlaying: player.isPlaying,
            isFavorite: track.isFavorite,
            elapsed: elapsed,
            duration: duration,
            updatedAt: updatedAt,
            artworkFileName: artworkName
        )
        if driver.areActivitiesEnabled {
            if hasLiveActivity {
                driver.update(state)
            } else {
                driver.start(attributes: EphyrioNowPlayingAttributes(sessionScope: "now-playing"), state: state)
                hasLiveActivity = true
            }
        }
        reloadTimelines()
    }

    private func clear(signedIn: Bool = false) {
        artworkTask?.cancel()
        artworkTask = nil
        artworkTrackID = nil
        artworkRef = nil
        artworkFileName = nil
        store.clear()
        if signedIn {
            store.save(.empty(isSignedIn: true))
        }
        if hasLiveActivity {
            driver.end()
            hasLiveActivity = false
        }
        reloadTimelines()
    }

    private func ensureArtwork(for track: Track) {
        guard let image = track.image else {
            artworkTask?.cancel()
            artworkTask = nil
            artworkTrackID = nil
            artworkRef = nil
            artworkFileName = nil
            return
        }
        if artworkTrackID == track.id, artworkRef == image {
            if artworkFileName != nil || artworkTask != nil { return }
        }
        artworkTask?.cancel()
        artworkTrackID = track.id
        artworkRef = image
        artworkFileName = nil
        let trackID = track.id
        artworkTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let raw = await self.loadArtwork(image)
            guard !Task.isCancelled, self.artworkTrackID == trackID, self.artworkRef == image else { return }
            guard let raw,
                  let jpeg = Self.downscaledArtworkJPEG(from: raw),
                  let fileName = self.store.saveArtwork(jpeg, forTrackID: trackID) else {
                self.artworkTask = nil
                return
            }
            self.artworkFileName = fileName
            self.artworkTask = nil
            self.publish()
        }
    }

    static func downscaledArtworkJPEG(from data: Data) -> Data? {
        let maxPixel: CGFloat = 240
        let compression: CGFloat = 0.75
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        let scale = min(1, maxPixel / max(image.size.width, image.size.height))
        let size = CGSize(
            width: max(1, (image.size.width * scale).rounded()),
            height: max(1, (image.size.height * scale).rounded())
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: compression)
    }
}
#endif
