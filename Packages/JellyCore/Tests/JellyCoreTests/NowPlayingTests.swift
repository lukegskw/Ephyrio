import Foundation
import MediaPlayer
import Testing
@testable import JellyCore
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

@MainActor
final class FakePublisher: NowPlayingPublishing {
    struct Entry { let info: [String: Any]?; let state: NowPlayingState }
    private(set) var entries: [Entry] = []
    func publish(_ info: [String: Any]?, state: NowPlayingState) { entries.append(Entry(info: info, state: state)) }
    var last: Entry? { entries.last }
    var count: Int { entries.count }
}

/// A platform image wrapped as artwork (the app does the same in `Shared/NowPlayingArtwork.swift`).
@MainActor
private func testArtwork(_ data: Data) -> MPMediaItemArtwork? {
    #if canImport(UIKit)
    let image = UIImage()
    #else
    let image = NSImage()
    #endif
    return MPMediaItemArtwork(boundsSize: CGSize(width: 1, height: 1)) { _ in image }
}

private func albumTrack(_ id: String, album: String? = "Glass Tides", image: ImageRef? = nil, number: Int? = 2) -> Track {
    Track(id: id, title: "Song \(id)", artistName: "Nova Reyes", artists: [], albumArtistName: "Nova Reyes",
          album: album.map { EntityRef(id: "alb-1", name: $0) }, trackNumber: number, discNumber: nil, duration: 200,
          year: nil, genres: [], container: nil, isFavorite: false, playCount: 0, image: image)
}

private func settle() async { try? await Task.sleep(for: .milliseconds(60)) }

/// Repeats until `condition` holds (up to `timeout`); for results that arrive after asynchronous work, so slow
/// machines (the iOS simulator) do not turn a fixed sleep into a flaky test.
@MainActor
private func eventually(_ timeout: Double = 3, _ condition: @MainActor () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .seconds(timeout))
    while ContinuousClock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return condition()
}

/// Lets a test decide when each artwork download finishes. A `finish` that arrives before the matching `load` is
/// remembered, so the order in which the two happen cannot make a test hang.
private actor LoaderProbe {
    private(set) var requested: [String] = []
    private var waiting: [String: CheckedContinuation<Data?, Never>] = [:]
    private var early: [String: Data] = [:]

    func load(_ ref: ImageRef) async -> Data? {
        requested.append(ref.itemID)
        if let data = early.removeValue(forKey: ref.itemID) { return data }
        return await withCheckedContinuation { waiting[ref.itemID] = $0 }
    }

    func finish(_ itemID: String, with data: Data) {
        if let continuation = waiting.removeValue(forKey: itemID) {
            continuation.resume(returning: data)
        } else {
            early[itemID] = data
        }
    }
}

@MainActor @Suite struct NowPlayingServiceTests {
    /// The service stops observing when it is released, so tests that drop it (`let (_, publisher, ...)`) would stop
    /// seeing updates. Keep every service alive for the whole test run.
    private static var keepAlive: [NowPlayingService] = []

    private func make(
        tracks: [Track] = [albumTrack("a"), albumTrack("b"), albumTrack("c")],
        loadArtwork: @escaping @Sendable (ImageRef) async -> Data? = { _ in nil }
    ) async -> (NowPlayingService, FakePublisher, PlayerEngine, FakeBackend) {
        let backend = FakeBackend()
        let engine = PlayerEngine(backend: backend) { URL(string: "https://music.test/\($0.id)") }
        let publisher = FakePublisher()
        let service = NowPlayingService(engine: engine, publisher: publisher, loadArtwork: loadArtwork, makeArtwork: testArtwork)
        Self.keepAlive.append(service)
        engine.play(tracks)
        await settle()
        return (service, publisher, engine, backend)
    }

    private func value<T>(_ key: String, in entry: FakePublisher.Entry?) -> T? { entry?.info?[key] as? T }

    @Test func nothingIsPublishedAsPlayingBeforeAnythingPlays() {
        let engine = PlayerEngine(backend: FakeBackend()) { _ in nil }
        let publisher = FakePublisher()
        _ = NowPlayingService(engine: engine, publisher: publisher, loadArtwork: { _ in nil }, makeArtwork: testArtwork)
        #expect(publisher.last?.info == nil)
        #expect(publisher.last?.state == .stopped)
    }

    @Test func publishesTheTrackDetailsWhenPlaybackStarts() async {
        let (_, publisher, _, _) = await make()
        let entry = publisher.last
        #expect(entry?.state == .playing)
        #expect(value(MPMediaItemPropertyTitle, in: entry) == "Song a")
        #expect(value(MPMediaItemPropertyArtist, in: entry) == "Nova Reyes")
        #expect(value(MPMediaItemPropertyAlbumTitle, in: entry) == "Glass Tides")
        #expect(value(MPMediaItemPropertyAlbumArtist, in: entry) == "Nova Reyes")
        #expect(value(MPMediaItemPropertyAlbumTrackNumber, in: entry) == 2)
        #expect(value(MPMediaItemPropertyPlaybackDuration, in: entry) == 200.0)
        #expect(value(MPNowPlayingInfoPropertyElapsedPlaybackTime, in: entry) == 0.0)
        #expect(value(MPNowPlayingInfoPropertyPlaybackRate, in: entry) == 1.0)
        #expect(value(MPNowPlayingInfoPropertyDefaultPlaybackRate, in: entry) == 1.0)
        #expect(value(MPNowPlayingInfoPropertyPlaybackQueueIndex, in: entry) == 0)
        #expect(value(MPNowPlayingInfoPropertyPlaybackQueueCount, in: entry) == 3)
        #expect(value(MPNowPlayingInfoPropertyMediaType, in: entry) == MPNowPlayingInfoMediaType.audio.rawValue)
    }

    @Test func leavesOutWhatTheTrackDoesNotHave() async {
        let (_, publisher, _, _) = await make(tracks: [albumTrack("a", album: nil, number: nil)])
        #expect(publisher.last?.info?[MPMediaItemPropertyAlbumTitle] == nil)
        #expect(publisher.last?.info?[MPMediaItemPropertyAlbumTrackNumber] == nil)
        #expect(publisher.last?.info?[MPMediaItemPropertyArtwork] == nil)
    }

    @Test func pausingStopsTheClockRateAndResumingRestartsIt() async {
        let (_, publisher, engine, _) = await make()
        engine.pause()
        await settle()
        #expect(publisher.last?.state == .paused)
        #expect(value(MPNowPlayingInfoPropertyPlaybackRate, in: publisher.last) == 0.0)

        engine.play()
        await settle()
        #expect(publisher.last?.state == .playing)
        #expect(value(MPNowPlayingInfoPropertyPlaybackRate, in: publisher.last) == 1.0)
    }

    @Test func skippingUpdatesTitleAndQueuePosition() async {
        let (_, publisher, engine, _) = await make()
        engine.next()
        await settle()
        #expect(value(MPMediaItemPropertyTitle, in: publisher.last) == "Song b")
        #expect(value(MPNowPlayingInfoPropertyPlaybackQueueIndex, in: publisher.last) == 1)
    }

    @Test func aSeekRepublishesTheClock() async {
        let (_, publisher, engine, _) = await make()
        await engine.seek(to: 60)
        await settle()
        #expect(value(MPNowPlayingInfoPropertyElapsedPlaybackTime, in: publisher.last) == 60.0)
    }

    @Test func ordinaryProgressDoesNotFloodTheSystem() async {
        let (_, publisher, _, backend) = await make()
        let before = publisher.count
        for second in 1...10 { backend.emit(.timeChanged(elapsed: Double(second) / 2, duration: nil)) }
        await settle()
        #expect(publisher.count == before, "the system extrapolates the clock by itself")
    }

    @Test func theRealDurationReportedByTheAudioIsPublishedWithTheCurrentPosition() async {
        let (_, publisher, _, backend) = await make()
        backend.emit(.timeChanged(elapsed: 5, duration: 205))   // longer than the tagged 200 s: it is adopted
        await settle()
        #expect(value(MPMediaItemPropertyPlaybackDuration, in: publisher.last) == 205.0)
        #expect(value(MPNowPlayingInfoPropertyElapsedPlaybackTime, in: publisher.last) == 5.0)
    }

    @Test func aRepeatedTrackResyncsTheClockEvenThoughNothingElseChanged() async {
        let (_, publisher, engine, backend) = await make()
        engine.setRepeat(.one)
        backend.emit(.timeChanged(elapsed: 190, duration: 200))
        await settle()
        let before = publisher.count
        backend.emit(.advancedToNext)             // same track starts over
        await settle()
        #expect(publisher.count > before)
        #expect(value(MPNowPlayingInfoPropertyElapsedPlaybackTime, in: publisher.last) == 0.0)
    }

    @Test func stoppingTheEngineClearsTheEntry() async {
        let (_, publisher, engine, _) = await make()
        engine.stop()
        await settle()
        #expect(publisher.last?.info == nil)
        #expect(publisher.last?.state == .stopped)
    }

    @Test func aStoppedServiceClearsAndThenIgnoresTheEngine() async {
        let (service, publisher, engine, _) = await make()
        service.stop()
        let count = publisher.count
        #expect(publisher.last?.info == nil)
        engine.next()
        await settle()
        #expect(publisher.count == count)
    }

    // MARK: Artwork

    @Test func publishesTheCoverOnceItHasLoaded() async {
        let ref = ImageRef(itemID: "alb-1", tag: "t", blurHash: nil)
        let (_, publisher, _, _) = await make(tracks: [albumTrack("a", image: ref)], loadArtwork: { _ in Data([1]) })
        #expect(await eventually { publisher.last?.info?[MPMediaItemPropertyArtwork] is MPMediaItemArtwork })
    }

    @Test func tracksOfTheSameAlbumShareOneDownload() async {
        let ref = ImageRef(itemID: "alb-1", tag: "t", blurHash: nil)
        let probe = LoaderProbe()
        let (_, publisher, engine, _) = await make(
            tracks: [albumTrack("a", image: ref), albumTrack("b", image: ref)], loadArtwork: { await probe.load($0) })
        await probe.finish("alb-1", with: Data([1]))
        #expect(await eventually { publisher.last?.info?[MPMediaItemPropertyArtwork] is MPMediaItemArtwork }, "the first cover never arrived")

        engine.next()

        #expect(await eventually { value(MPMediaItemPropertyTitle, in: publisher.last) == "Song b" })
        #expect(await probe.requested == ["alb-1"], "the cover is kept across tracks of the same album")
        #expect(await eventually { publisher.last?.info?[MPMediaItemPropertyArtwork] is MPMediaItemArtwork }, "the cover must stay for track b")
    }

    @Test func aSlowCoverForAnEarlierTrackIsNeverShownOnTheNextOne() async {
        let first = ImageRef(itemID: "alb-1", tag: "t", blurHash: nil)
        let second = ImageRef(itemID: "alb-2", tag: "t", blurHash: nil)
        let probe = LoaderProbe()
        let (_, publisher, engine, _) = await make(
            tracks: [albumTrack("a", image: first), albumTrack("b", image: second)], loadArtwork: { await probe.load($0) })

        engine.next()                                    // the first cover is still downloading
        await settle()
        await probe.finish("alb-1", with: Data([1]))     // ...and arrives late
        await settle()

        #expect(value(MPMediaItemPropertyTitle, in: publisher.last) == "Song b")
        #expect(publisher.last?.info?[MPMediaItemPropertyArtwork] == nil, "the old cover must not be shown on the new track")

        await probe.finish("alb-2", with: Data([2]))
        #expect(await eventually { publisher.last?.info?[MPMediaItemPropertyArtwork] is MPMediaItemArtwork })
    }

    @Test func aFailedDownloadJustLeavesTheCoverOut() async {
        let ref = ImageRef(itemID: "alb-1", tag: "t", blurHash: nil)
        let (_, publisher, _, _) = await make(tracks: [albumTrack("a", image: ref)], loadArtwork: { _ in nil })
        await settle()
        #expect(publisher.last?.info?[MPMediaItemPropertyArtwork] == nil)
        #expect(value(MPMediaItemPropertyTitle, in: publisher.last) == "Song a")
    }
}

/// The command center is process-wide, so these tests must not overlap.
@MainActor @Suite(.serialized) struct RemoteCommandServiceTests {
    private let center = MPRemoteCommandCenter.shared()

    private func make(favorites: Bool = true) -> (RemoteCommandService, PlayerEngine) {
        let engine = PlayerEngine(backend: FakeBackend()) { URL(string: "https://music.test/\($0.id)") }
        var handler: (@MainActor (Track, Bool) async -> Void)?
        if favorites { handler = { _, _ in } }
        let service = RemoteCommandService(engine: engine, center: center, setFavorite: handler)
        return (service, engine)
    }

    @Test func everythingIsGreyedOutWithNothingToPlay() {
        let (service, _) = make()
        defer { service.stop() }
        #expect(!center.playCommand.isEnabled)
        #expect(!center.pauseCommand.isEnabled)
        #expect(!center.nextTrackCommand.isEnabled)
        #expect(!center.previousTrackCommand.isEnabled)
        #expect(!center.changePlaybackPositionCommand.isEnabled)
        #expect(!center.likeCommand.isEnabled)
    }

    @Test func commandsComeAliveWhenATrackIsLoaded() async {
        let (service, engine) = make()
        defer { service.stop() }
        engine.play([testTrack("a"), testTrack("b")])
        await settle()
        #expect(center.playCommand.isEnabled)
        #expect(center.pauseCommand.isEnabled)
        #expect(center.togglePlayPauseCommand.isEnabled)
        #expect(center.previousTrackCommand.isEnabled)
        #expect(center.nextTrackCommand.isEnabled)
        #expect(center.changePlaybackPositionCommand.isEnabled)
        #expect(center.likeCommand.isEnabled)
    }

    @Test func nextIsDisabledOnTheLastTrackUnlessTheQueueRepeats() async {
        let (service, engine) = make()
        defer { service.stop() }
        engine.play([testTrack("a"), testTrack("b")], startingAt: 1)
        await settle()
        #expect(!center.nextTrackCommand.isEnabled)

        engine.setRepeat(.all)
        await settle()
        #expect(center.nextTrackCommand.isEnabled)
    }

    @Test func likeFollowsTheFavoriteFlagOfTheCurrentTrack() async {
        let (service, engine) = make()
        defer { service.stop() }
        engine.play([testTrack("a")])
        await settle()
        #expect(!center.likeCommand.isActive)

        engine.setFavorite(true, forTrackID: "a")
        await settle()
        #expect(center.likeCommand.isActive)
    }

    @Test func likeStaysDisabledWhenNoFavoriteHandlerIsGiven() async {
        let (service, engine) = make(favorites: false)
        defer { service.stop() }
        engine.play([testTrack("a")])
        await settle()
        #expect(!center.likeCommand.isEnabled)
    }

    @Test func fixedIntervalSkipsAreNeverOffered() {
        let (service, _) = make()
        defer { service.stop() }
        #expect(!center.skipForwardCommand.isEnabled)
        #expect(!center.skipBackwardCommand.isEnabled)
        #expect(!center.seekForwardCommand.isEnabled)
        #expect(!center.seekBackwardCommand.isEnabled)
    }

    @Test func aStoppedServiceStopsFollowingTheEngine() async {
        let (service, engine) = make()
        service.stop()
        engine.play([testTrack("a"), testTrack("b")])
        await settle()
        #expect(!center.playCommand.isEnabled, "no longer in step after stop()")
    }
}
