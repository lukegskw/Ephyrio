import Foundation
import JellyCore
import Testing
import UIKit
@testable import Ephyrio

@MainActor
private final class StubWidgetBackend: PlaybackBackend {
    var volume: Float = 1
    var onEvent: (@MainActor (PlaybackEvent) -> Void)?
    var loadedURLs: [URL] = []
    var playCalls = 0
    var pauseCalls = 0
    var stopCalls = 0

    func load(current: URL, next: URL?, autoplay: Bool) {
        loadedURLs.append(current)
    }

    func setNext(_ url: URL?) {}
    func play() { playCalls += 1 }
    func pause() { pauseCalls += 1 }
    func seek(to seconds: TimeInterval) async {}
    func stop() { stopCalls += 1 }
}

@MainActor
private final class FakeLiveActivityDriver: LiveActivityDriver {
    var areActivitiesEnabled = true
    var started: [(attributes: EphyrioNowPlayingAttributes, state: EphyrioNowPlayingAttributes.ContentState)] = []
    var updates: [EphyrioNowPlayingAttributes.ContentState] = []
    var endCount = 0

    func start(attributes: EphyrioNowPlayingAttributes, state: EphyrioNowPlayingAttributes.ContentState) {
        started.append((attributes, state))
    }

    func update(_ state: EphyrioNowPlayingAttributes.ContentState) {
        updates.append(state)
    }

    func end() {
        endCount += 1
    }
}

@MainActor
private final class FlagBox {
    var value: Bool

    init(_ value: Bool) {
        self.value = value
    }
}

@MainActor
private func waitUntil(_ condition: @MainActor () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    while !condition() {
        if ContinuousClock.now >= deadline { return false }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return true
}

@MainActor
private func makeTrack(_ id: String, favorite: Bool = false, image: ImageRef? = nil) -> Track {
    Track(
        id: id,
        title: "Title \(id)",
        artistName: "Artist \(id)",
        album: EntityRef(id: "album-\(id)", name: "Album \(id)"),
        duration: 180,
        isFavorite: favorite,
        image: image
    )
}

@MainActor
private func makeEngine() -> (PlayerEngine, StubWidgetBackend) {
    let backend = StubWidgetBackend()
    let engine = PlayerEngine(backend: backend) { track in
        URL(string: "https://example.invalid/audio/\(track.id)")
    }
    return (engine, backend)
}

@MainActor
private func makeTemporaryRoot() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("EphyrioWidgetTests-\(UUID().uuidString)", isDirectory: true)
}

@MainActor
@Suite struct WidgetAndIntentsTests {
    @Test func snapshotStoreRoundTripsPersistsSafelyAndManagesArtwork() throws {
        let root = makeTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = WidgetSnapshotStore(root: root)
        let updated = Date(timeIntervalSince1970: 1_700_000_000)
        let snapshot = WidgetNowPlayingSnapshot(
            isSignedIn: true,
            trackID: "track-1",
            title: "Low Tide",
            artist: "Nova Reyes",
            album: "Shoreline",
            isPlaying: true,
            isFavorite: true,
            elapsed: 42,
            duration: 222,
            updatedAt: updated,
            artworkFileName: nil
        )

        store.save(snapshot)
        #expect(store.load() == snapshot)

        let raw = try String(contentsOf: root.appendingPathComponent("snapshot.json"), encoding: .utf8)
        #expect(!raw.contains("https://"))
        #expect(!raw.contains("http://"))
        #expect(!raw.contains("accessToken"))
        #expect(!raw.contains("serverURL"))
        #expect(!raw.contains("token"))

        let first = try #require(store.saveArtwork(Data([0x01, 0x02, 0x03]), forTrackID: "track-1"))
        let second = try #require(store.saveArtwork(Data([0x04, 0x05, 0x06]), forTrackID: "track-2"))
        #expect(first.hasPrefix("artwork-") && first.hasSuffix(".jpg"))
        #expect(second.hasPrefix("artwork-") && second.hasSuffix(".jpg"))
        #expect(first != second)
        #expect(store.artworkURL(named: first) == nil)
        #expect(store.artworkURL(named: second) != nil)
        let artworkFiles = try FileManager.default.contentsOfDirectory(atPath: root.path)
            .filter { $0.hasPrefix("artwork-") && $0.hasSuffix(".jpg") }
        #expect(artworkFiles == [second])

        for invalid in [
            "../snapshot.json",
            "artwork-../x.jpg",
            "artwork-a/b.jpg",
            "/tmp/artwork-x.jpg",
            "artwork-x.png",
            "artwork-missing.jpg",
            "other.jpg",
        ] {
            #expect(store.artworkURL(named: invalid) == nil)
        }
        #expect(store.artworkURL(named: nil) == nil)

        try Data("not json".utf8).write(to: root.appendingPathComponent("snapshot.json"))
        #expect(store.load() == .empty(isSignedIn: false))

        store.save(snapshot)
        store.clear()
        #expect(store.load() == .empty(isSignedIn: false))
        #expect(store.artworkURL(named: second) == nil)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("snapshot.json").path))
        let remainingArtwork = try FileManager.default.contentsOfDirectory(atPath: root.path)
            .filter { $0.hasPrefix("artwork-") && $0.hasSuffix(".jpg") }
        #expect(remainingArtwork.isEmpty)
    }

    @Test func playbackIntervalsReflectPlayingValidDurationsAndIgnorePaused() throws {
        let updated = Date(timeIntervalSince1970: 1_000)
        let playing = WidgetNowPlayingSnapshot(
            isSignedIn: true,
            trackID: "t1",
            title: "Title",
            artist: "Artist",
            album: nil,
            isPlaying: true,
            isFavorite: false,
            elapsed: 50,
            duration: 200,
            updatedAt: updated,
            artworkFileName: nil
        )
        let snapshotInterval = try #require(playing.playbackInterval)
        #expect(snapshotInterval.lowerBound == updated.addingTimeInterval(-50))
        #expect(snapshotInterval.upperBound == updated.addingTimeInterval(150))

        let negativeElapsed = WidgetNowPlayingSnapshot(
            isSignedIn: true,
            trackID: "t1",
            title: "Title",
            artist: "Artist",
            album: nil,
            isPlaying: true,
            isFavorite: false,
            elapsed: -10,
            duration: 100,
            updatedAt: updated,
            artworkFileName: nil
        )
        let clamped = try #require(negativeElapsed.playbackInterval)
        #expect(clamped.lowerBound == updated)
        #expect(clamped.upperBound == updated.addingTimeInterval(100))

        let paused = WidgetNowPlayingSnapshot(
            isSignedIn: true,
            trackID: "t1",
            title: "Title",
            artist: "Artist",
            album: nil,
            isPlaying: false,
            isFavorite: false,
            elapsed: 50,
            duration: 200,
            updatedAt: updated,
            artworkFileName: nil
        )
        #expect(paused.playbackInterval == nil)

        let zeroDuration = WidgetNowPlayingSnapshot(
            isSignedIn: true,
            trackID: "t1",
            title: "Title",
            artist: "Artist",
            album: nil,
            isPlaying: true,
            isFavorite: false,
            elapsed: 50,
            duration: 0,
            updatedAt: updated,
            artworkFileName: nil
        )
        #expect(zeroDuration.playbackInterval == nil)

        let activeState = EphyrioNowPlayingAttributes.ContentState(
            trackID: "t1",
            title: "Title",
            artist: "Artist",
            album: nil,
            isPlaying: true,
            isFavorite: false,
            elapsed: 50,
            duration: 200,
            updatedAt: updated,
            artworkFileName: nil
        )
        let stateInterval = try #require(activeState.playbackInterval)
        #expect(stateInterval.lowerBound == updated.addingTimeInterval(-50))
        #expect(stateInterval.upperBound == updated.addingTimeInterval(150))

        let pausedState = EphyrioNowPlayingAttributes.ContentState(
            trackID: "t1",
            title: "Title",
            artist: "Artist",
            album: nil,
            isPlaying: false,
            isFavorite: false,
            elapsed: 50,
            duration: 200,
            updatedAt: updated,
            artworkFileName: nil
        )
        #expect(pausedState.playbackInterval == nil)

        let zeroState = EphyrioNowPlayingAttributes.ContentState(
            trackID: "t1",
            title: "Title",
            artist: "Artist",
            album: nil,
            isPlaying: true,
            isFavorite: false,
            elapsed: 50,
            duration: 0,
            updatedAt: updated,
            artworkFileName: nil
        )
        #expect(zeroState.playbackInterval == nil)
    }

    @Test func bridgePublishesSnapshotsUpdatesLiveActivityAndIgnoresElapsedTicks() async throws {
        let root = makeTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = WidgetSnapshotStore(root: root)
        let driver = FakeLiveActivityDriver()
        let (engine, backend) = makeEngine()
        var reloads = 0
        let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)
        let bridge = WidgetBridge(
            player: engine,
            store: store,
            driver: driver,
            isSignedIn: { true },
            now: { fixedDate },
            reloadTimelines: { reloads += 1 }
        )

        bridge.start()
        #expect(store.load() == .empty(isSignedIn: true))

        let tracks = [makeTrack("track-0"), makeTrack("track-1")]
        engine.play(tracks)

        #expect(await waitUntil { store.load().trackID == "track-0" })
        let snapshot = store.load()
        #expect(snapshot.isSignedIn)
        #expect(snapshot.title == "Title track-0")
        #expect(snapshot.artist == "Artist track-0")
        #expect(snapshot.album == "Album track-0")
        #expect(snapshot.isPlaying)
        #expect(!snapshot.isFavorite)
        #expect(snapshot.updatedAt == fixedDate)
        #expect(reloads >= 2)

        let started = try #require(driver.started.first)
        #expect(started.attributes.sessionScope == "now-playing")
        #expect(started.state.trackID == "track-0")
        #expect(started.state.isPlaying)
        #expect(started.state.duration == 180)

        engine.pause()
        #expect(await waitUntil { !store.load().isPlaying })
        #expect(driver.updates.last?.trackID == "track-0")
        #expect(driver.updates.last?.isPlaying == false)

        engine.setFavorite(true, forTrackID: "track-0")
        #expect(await waitUntil { store.load().isFavorite })
        #expect(driver.updates.last?.isFavorite == true)

        let reloadsBeforeTick = reloads
        let updatesBeforeTick = driver.updates.count
        backend.onEvent?(.timeChanged(elapsed: 12.5, duration: nil))
        for _ in 0..<20 { await Task.yield() }
        #expect(engine.elapsed == 12.5)
        #expect(reloads == reloadsBeforeTick)
        #expect(driver.updates.count == updatesBeforeTick)
        #expect(store.load().elapsed == 0)

        engine.stop()
        #expect(await waitUntil { driver.endCount == 1 && store.load() == .empty(isSignedIn: true) })
        #expect(store.load() == .empty(isSignedIn: true))
        #expect(driver.endCount == 1)
    }

    @Test func bridgeDownscalesAndPublishesArtwork() async throws {
        let root = makeTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = WidgetSnapshotStore(root: root)
        let driver = FakeLiveActivityDriver()
        let (engine, _) = makeEngine()
        let imageRef = ImageRef(itemID: "artwork-1", tag: "1")
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 480, height: 300), format: format)
        let source = renderer.image { context in
            UIColor.systemGreen.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 480, height: 300))
        }
        let sourceData = try #require(source.pngData())
        var loadedRefs: [ImageRef] = []
        let bridge = WidgetBridge(
            player: engine,
            store: store,
            driver: driver,
            isSignedIn: { true },
            loadArtwork: { ref in
                loadedRefs.append(ref)
                return sourceData
            },
            reloadTimelines: {}
        )
        engine.play([makeTrack("art-track", image: imageRef)])
        bridge.start()

        #expect(await waitUntil { store.load().artworkFileName != nil })
        #expect(loadedRefs == [imageRef])
        let fileName = try #require(store.load().artworkFileName)
        let artworkURL = try #require(store.artworkURL(named: fileName))
        let jpeg = try Data(contentsOf: artworkURL)
        let image = try #require(UIImage(data: jpeg))
        let cgImage = try #require(image.cgImage)
        #expect(max(cgImage.width, cgImage.height) == 240)
        #expect(driver.updates.last?.artworkFileName == fileName)

        let direct = try #require(WidgetBridge.downscaledArtworkJPEG(from: sourceData))
        let directImage = try #require(UIImage(data: direct)?.cgImage)
        #expect(max(directImage.width, directImage.height) == 240)
    }

    @Test func bridgeClearsSnapshotAndEndsActivityOnSignOut() async throws {
        let root = makeTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = WidgetSnapshotStore(root: root)
        let driver = FakeLiveActivityDriver()
        let (engine, _) = makeEngine()
        let signedIn = FlagBox(true)
        let signingOut = FlagBox(false)
        let bridge = WidgetBridge(
            player: engine,
            store: store,
            driver: driver,
            isSignedIn: { signedIn.value },
            isSigningOut: { signingOut.value },
            reloadTimelines: {}
        )
        bridge.start()
        engine.play([makeTrack("track-0")])
        #expect(await waitUntil { store.load().trackID == "track-0" && driver.started.count == 1 })

        signingOut.value = true
        bridge.notifySessionChanged()
        #expect(store.load() == .empty(isSignedIn: false))
        #expect(driver.endCount == 1)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("snapshot.json").path))

        signedIn.value = false
        signingOut.value = false
        bridge.notifySessionChanged()
        #expect(store.load() == .empty(isSignedIn: false))
        #expect(driver.endCount == 1)
    }

    @Test func intentActionsAndSleepTimerOptionsMapAndExecute() async throws {
        let (engine, _) = makeEngine()
        let sleepTimer = SleepTimer(engine: engine, sleep: { _ in throw CancellationError() })
        var events: [String] = []
        var timerPresets: [SleepTimerPreset?] = []
        let actions = EphyrioIntentActions(
            togglePlayPause: { events.append("toggle") },
            nextTrack: { events.append("next") },
            previousTrack: { events.append("previous") },
            toggleFavorite: { events.append("favorite"); return true },
            setSleepTimer: { preset in
                events.append("timer")
                timerPresets.append(preset)
                if let preset { sleepTimer.start(preset) } else { sleepTimer.cancel() }
            },
            shuffleFavorites: { events.append("shuffleFavorites"); return true },
            playQuery: { query, shuffled in
                events.append("query:\(query):\(shuffled)")
                return true
            }
        )

        actions.togglePlayPause()
        actions.nextTrack()
        actions.previousTrack()
        #expect(await actions.toggleFavorite())
        actions.setSleepTimer(SleepTimerPresetOption.minutes30.preset)
        actions.setSleepTimer(SleepTimerPresetOption.off.preset)
        #expect(try await actions.shuffleFavorites())
        #expect(try await actions.playQuery("Echo", true))
        #expect(events == ["toggle", "next", "previous", "favorite", "timer", "timer", "shuffleFavorites", "query:Echo:true"])
        #expect(timerPresets.count == 2)
        #expect(timerPresets[0] == .minutes30)
        #expect(timerPresets[1] == nil)
        #expect(sleepTimer.mode == .off)

        actions.setSleepTimer(SleepTimerPresetOption.minutes15.preset)
        guard case .countdown(let endDate) = sleepTimer.mode else {
            Issue.record("expected countdown")
            return
        }
        #expect(endDate > Date())
        actions.setSleepTimer(SleepTimerPresetOption.off.preset)
        #expect(sleepTimer.mode == .off)

        #expect(SleepTimerPresetOption.minutes5.preset == .minutes5)
        #expect(SleepTimerPresetOption.minutes15.preset == .minutes15)
        #expect(SleepTimerPresetOption.minutes30.preset == .minutes30)
        #expect(SleepTimerPresetOption.minutes45.preset == .minutes45)
        #expect(SleepTimerPresetOption.minutes60.preset == .minutes60)
        #expect(SleepTimerPresetOption.endOfTrack.preset == .endOfTrack)
        #expect(SleepTimerPresetOption.off.preset == nil)
        for option in [SleepTimerPresetOption.minutes5, .minutes15, .minutes30, .minutes45, .minutes60, .endOfTrack, .off] {
            #expect(SleepTimerPresetOption.caseDisplayRepresentations[option] != nil)
        }

        let original = EphyrioIntentActions.shared
        defer { EphyrioIntentActions.shared = original }
        var routed: [String] = []
        EphyrioIntentActions.shared = EphyrioIntentActions(
            togglePlayPause: { routed.append("toggle") },
            nextTrack: { routed.append("next") },
            previousTrack: { routed.append("previous") },
            toggleFavorite: { routed.append("favorite"); return true },
            setSleepTimer: { preset in routed.append("timer:\(preset?.rawValue ?? "off")") },
            shuffleFavorites: { routed.append("shuffleFavorites"); return true },
            playQuery: { query, shuffled in
                routed.append("query:\(query):\(shuffled)")
                return true
            }
        )

        _ = try await TogglePlaybackIntent().perform()
        _ = try await NextTrackIntent().perform()
        _ = try await PreviousTrackIntent().perform()
        _ = try await ToggleFavoriteIntent().perform()
        let sleepIntent = SetSleepTimerIntent()
        sleepIntent.duration = .minutes15
        _ = try await sleepIntent.perform()
        sleepIntent.duration = .off
        _ = try await sleepIntent.perform()
        _ = try await ShuffleFavoritesIntent().perform()
        let playIntent = PlayMusicIntent()
        playIntent.query = "Echo"
        playIntent.shuffled = true
        _ = try await playIntent.perform()

        #expect(routed == [
            "toggle", "next", "previous", "favorite",
            "timer:minutes15", "timer:off",
            "shuffleFavorites", "query:Echo:true",
        ])
        #expect(EphyrioAppShortcuts.appShortcuts.count == 5)
    }

    @Test func intentsThrowLocalizedErrorsWhenActionsReturnFalse() async {
        let original = EphyrioIntentActions.shared
        defer { EphyrioIntentActions.shared = original }
        EphyrioIntentActions.shared = EphyrioIntentActions(
            togglePlayPause: {},
            nextTrack: {},
            previousTrack: {},
            toggleFavorite: { false },
            setSleepTimer: { _ in },
            shuffleFavorites: { false },
            playQuery: { _, _ in false }
        )

        do {
            _ = try await ShuffleFavoritesIntent().perform()
            Issue.record("expected noFavorites")
        } catch let error as EphyrioIntentError {
            guard case .noFavorites = error else {
                Issue.record("unexpected error \(error)")
                return
            }
        } catch {
            Issue.record("unexpected error \(error)")
        }

        let playIntent = PlayMusicIntent()
        playIntent.query = "Echo"
        playIntent.shuffled = false
        do {
            _ = try await playIntent.perform()
            Issue.record("expected noMatches")
        } catch let error as EphyrioIntentError {
            guard case .noMatches = error else {
                Issue.record("unexpected error \(error)")
                return
            }
        } catch {
            Issue.record("unexpected error \(error)")
        }
    }
}
