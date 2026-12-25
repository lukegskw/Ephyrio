import Foundation
import Testing
@testable import JellyCore

/// Records what the engine asks of the audio layer, and lets a test play the part of the audio layer.
@MainActor
final class FakeBackend: PlaybackBackend {
    var volume: Float = 1
    struct Load: Equatable { let current: URL; let next: URL?; let autoplay: Bool }

    var onEvent: (@MainActor (PlaybackEvent) -> Void)?
    private(set) var loads: [Load] = []
    private(set) var nextSets: [URL?] = []
    private(set) var plays = 0
    private(set) var pauses = 0
    private(set) var stops = 0
    private(set) var seeks: [TimeInterval] = []

    func load(current: URL, next: URL?, autoplay: Bool) { loads.append(Load(current: current, next: next, autoplay: autoplay)) }
    func setNext(_ url: URL?) { nextSets.append(url) }
    func play() { plays += 1 }
    func pause() { pauses += 1 }
    func seek(to seconds: TimeInterval) async { seeks.append(seconds) }
    func stop() { stops += 1 }

    /// The audio layer says something happened.
    func emit(_ event: PlaybackEvent) { onEvent?(event) }
}

private func track(_ id: String, duration: TimeInterval = 200) -> Track {
    Track(id: id, title: "Song \(id)", artistName: "Artist", artists: [], albumArtistName: nil, album: nil,
          trackNumber: nil, discNumber: nil, duration: duration, year: nil, genres: [], container: nil,
          isFavorite: false, playCount: 0, image: nil)
}

private func url(_ id: String) -> URL { URL(string: "https://music.test/\(id)")! }

@MainActor @Suite struct PlayerEngineTests {
    private func makeEngine(missing: Set<String> = []) -> (PlayerEngine, FakeBackend) {
        let backend = FakeBackend()
        let engine = PlayerEngine(backend: backend) { track in missing.contains(track.id) ? nil : url(track.id) }
        return (engine, backend)
    }
    private let abc = [track("a", duration: 100), track("b", duration: 200), track("c", duration: 300)]

    // MARK: Starting

    @Test func playLoadsTheFirstTrackAndPreloadsTheNext() {
        let (engine, backend) = makeEngine()
        engine.play(abc)

        #expect(backend.loads == [.init(current: url("a"), next: url("b"), autoplay: true)])
        #expect(engine.currentTrack?.id == "a")
        #expect(engine.currentIndex == 0)
        #expect(engine.queue.map(\.id) == ["a", "b", "c"])
        #expect(engine.isPlaying)
        #expect(engine.elapsed == 0)
        #expect(engine.duration == 100, "starts from the tagged length")
    }

    @Test func playStartingAtAnIndexPreloadsTheFollowingTrack() {
        let (engine, backend) = makeEngine()
        engine.play(abc, startingAt: 1)
        #expect(backend.loads.last == .init(current: url("b"), next: url("c"), autoplay: true))
        #expect(engine.currentTrack?.id == "b")
    }

    @Test func theLastTrackHasNothingToPreload() {
        let (engine, backend) = makeEngine()
        engine.play(abc, startingAt: 2)
        #expect(backend.loads.last?.next == nil)
    }

    @Test(arguments: [-5, 99])
    func outOfRangeStartIndexIsClamped(index: Int) {
        let (engine, _) = makeEngine()
        engine.play(abc, startingAt: index)
        #expect(engine.currentIndex == (index < 0 ? 0 : 2))
    }

    @Test func playingNothingChangesNothing() {
        let (engine, backend) = makeEngine()
        engine.play([])
        #expect(engine.currentTrack == nil)
        #expect(backend.loads.isEmpty)
        #expect(!engine.isPlaying)
    }

    // MARK: Pause, resume, seek

    @Test func pauseAndPlayDriveTheBackend() {
        let (engine, backend) = makeEngine()
        engine.play(abc)

        engine.pause()
        #expect(!engine.isPlaying)
        #expect(backend.pauses == 1)

        engine.play()
        #expect(engine.isPlaying)
        #expect(backend.plays == 1)
        #expect(backend.loads.count == 1, "resuming must not reload the track")
    }

    @Test func toggleSwitchesBetweenPlayAndPause() {
        let (engine, _) = makeEngine()
        engine.play(abc)
        engine.togglePlayPause()
        #expect(!engine.isPlaying)
        engine.togglePlayPause()
        #expect(engine.isPlaying)
    }

    @Test func playWithoutAQueueDoesNothing() {
        let (engine, backend) = makeEngine()
        engine.play()
        #expect(!engine.isPlaying)
        #expect(backend.plays == 0)
    }

    @Test func seekUpdatesElapsedAtOnceAndClampsToTheTrack() async {
        let (engine, backend) = makeEngine()
        engine.play(abc)                       // duration 100

        await engine.seek(to: 42)
        #expect(engine.elapsed == 42)
        await engine.seek(to: 500)
        #expect(engine.elapsed == 100)
        await engine.seek(to: -3)
        #expect(engine.elapsed == 0)
        #expect(backend.seeks == [42, 100, 0])
    }

    // MARK: Next and previous

    @Test func nextLoadsTheFollowingTrackAndKeepsPlaying() {
        let (engine, backend) = makeEngine()
        engine.play(abc)
        engine.next()
        #expect(engine.currentTrack?.id == "b")
        #expect(backend.loads.last == .init(current: url("b"), next: url("c"), autoplay: true))
        #expect(engine.isPlaying)
    }

    @Test func nextOnTheLastTrackDoesNothing() {
        let (engine, backend) = makeEngine()
        engine.play(abc, startingAt: 2)
        engine.next()
        #expect(engine.currentTrack?.id == "c")
        #expect(backend.loads.count == 1)
    }

    @Test func previousEarlyInATrackGoesToThePreviousTrack() {
        let (engine, backend) = makeEngine()
        engine.play(abc, startingAt: 1)
        backend.emit(.timeChanged(elapsed: 2, duration: nil))
        engine.previous()
        #expect(engine.currentTrack?.id == "a")
        #expect(backend.loads.last?.current == url("a"))
    }

    @Test func previousLateInATrackRestartsIt() async {
        let (engine, backend) = makeEngine()
        engine.play(abc, startingAt: 1)
        backend.emit(.timeChanged(elapsed: 30, duration: nil))
        engine.previous()
        await Task.yield()
        #expect(engine.currentTrack?.id == "b")
        #expect(backend.seeks == [0])
        #expect(backend.loads.count == 1)
    }

    @Test func previousOnTheFirstTrackRestartsIt() async {
        let (engine, backend) = makeEngine()
        engine.play(abc)
        backend.emit(.timeChanged(elapsed: 1, duration: nil))
        engine.previous()
        await Task.yield()
        #expect(engine.currentTrack?.id == "a")
        #expect(backend.seeks == [0])
    }

    // MARK: Events from the audio layer

    @Test func advancingToThePreloadedTrackUpdatesStateAndPreloadsTheOneAfter() {
        let (engine, backend) = makeEngine()
        engine.play(abc)
        backend.emit(.timeChanged(elapsed: 99, duration: 100))

        backend.emit(.advancedToNext)

        #expect(engine.currentTrack?.id == "b")
        #expect(engine.elapsed == 0)
        #expect(engine.duration == 200)
        #expect(backend.nextSets == [url("c")])
        #expect(backend.loads.count == 1, "no reload: the audio layer already moved on")
    }

    @Test func advancingOntoTheLastTrackPreloadsNothing() {
        let (engine, backend) = makeEngine()
        engine.play(abc, startingAt: 1)
        backend.emit(.advancedToNext)
        #expect(engine.currentTrack?.id == "c")
        #expect(backend.nextSets == [nil])
    }

    @Test func timeUpdatesMoveElapsedButDoNotShrinkARemoteTaggedDuration() {
        let (engine, backend) = makeEngine()
        engine.play(abc)
        backend.emit(.timeChanged(elapsed: 12.5, duration: 97.2))
        #expect(engine.elapsed == 12.5)
        #expect(engine.duration == 100, "a remote VBR/progressive-MP3 estimate must not shrink the server-tagged length")

        backend.emit(.timeChanged(elapsed: 13, duration: nil))
        #expect(engine.duration == 100, "an unknown duration keeps the tagged value")
        backend.emit(.timeChanged(elapsed: 14, duration: .infinity))
        #expect(engine.duration == 100, "a live-stream style infinite duration is ignored")
    }

    @Test func aRemoteTaggedDurationGrowsWhenTheBackendReportsLongerAudio() {
        let (engine, backend) = makeEngine()
        engine.play(abc)
        backend.emit(.timeChanged(elapsed: 12.5, duration: 120))
        #expect(engine.duration == 120, "a longer reported duration replaces the shorter tagged length")
    }

    @Test func anUntaggedTrackAdoptsTheBackendsDuration() {
        let (engine, backend) = makeEngine()
        engine.play([track("u", duration: 0)])
        backend.emit(.timeChanged(elapsed: 5, duration: 120))
        #expect(engine.duration == 120, "an untagged track adopts the backend's duration")
    }

    @Test func elapsedBeyondTheTaggedEndExtendsTheDuration() {
        let (engine, backend) = makeEngine()
        engine.play(abc)
        backend.emit(.timeChanged(elapsed: 105, duration: nil))
        #expect(engine.duration == 105, "elapsed past the tagged end extends the duration")
    }

    @Test func bufferingIsReportedWithoutChangingTheUsersIntent() {
        let (engine, backend) = makeEngine()
        engine.play(abc)
        backend.emit(.activityChanged(.buffering))
        #expect(engine.isBuffering)
        #expect(engine.isPlaying)
        backend.emit(.activityChanged(.playing))
        #expect(!engine.isBuffering)
    }

    @Test func endOfTheQueueStopsAndPlayRestartsTheLastTrack() {
        let (engine, backend) = makeEngine()
        engine.play(abc, startingAt: 2)
        backend.emit(.finishedQueue)

        #expect(!engine.isPlaying)
        #expect(engine.currentTrack?.id == "c")
        #expect(engine.elapsed == 0)

        engine.play()
        #expect(engine.isPlaying)
        #expect(backend.loads.count == 2, "nothing is loaded in the audio layer any more, so it reloads")
        #expect(backend.loads.last?.current == url("c"))
    }

    @Test func aQueueThatEndedEarlyBecauseOfAMissingPreloadCarriesOn() {
        let (engine, backend) = makeEngine(missing: ["b"])
        engine.play(abc)                                  // next "b" has no URL: nothing preloaded
        #expect(backend.loads.last?.next == nil)

        backend.emit(.finishedQueue)                      // audio layer ran out after "a"

        #expect(engine.currentTrack?.id == "c", "skips the unplayable track and continues")
        #expect(engine.isPlaying)
    }

    // MARK: Failures

    @Test func tracksWithoutAURLAreSkippedWhenStarting() {
        let (engine, backend) = makeEngine(missing: ["a"])
        engine.play(abc)
        #expect(engine.currentTrack?.id == "b")
        #expect(backend.loads.last?.current == url("b"))
        #expect(engine.isPlaying)
    }

    @Test func ifNothingHasAURLItReportsAndStaysSilent() {
        let (engine, backend) = makeEngine(missing: ["a", "b", "c"])
        engine.play(abc)
        #expect(engine.error == .noStreamURL(trackID: "c"))
        #expect(!engine.isPlaying)
        #expect(backend.loads.isEmpty)
    }

    @Test func aFailingTrackReportsTheErrorAndMovesOn() {
        let (engine, backend) = makeEngine()
        engine.play(abc)

        backend.emit(.itemFailed("404"))

        #expect(engine.currentTrack?.id == "b")
        #expect(engine.isPlaying)
        // The new track clears the error; the failure was visible while it lasted.
        #expect(backend.loads.last?.current == url("b"))
    }

    @Test func aFailureOnTheLastTrackStopsAndKeepsTheError() {
        let (engine, backend) = makeEngine()
        engine.play(abc, startingAt: 2)

        backend.emit(.itemFailed("decode error"))

        #expect(engine.error == .playbackFailed("decode error"))
        #expect(!engine.isPlaying)
        #expect(backend.stops == 1)
        #expect(engine.currentTrack?.id == "c")
    }

    @Test func everyErrorHasAReadableMessage() {
        #expect(!PlayerError.noStreamURL(trackID: "x").message.isEmpty)
        #expect(PlayerError.playbackFailed("boom").message.contains("boom"))
    }

    // MARK: Stop

    @Test func stopEmptiesEverything() {
        let (engine, backend) = makeEngine()
        engine.play(abc)
        engine.stop()
        #expect(engine.queue.isEmpty)
        #expect(engine.currentTrack == nil)
        #expect(!engine.isPlaying)
        #expect(engine.elapsed == 0)
        #expect(backend.stops == 1)
    }
}

@MainActor @Suite struct PlayerEngineQueueTests {
    private func makeEngine() -> (PlayerEngine, FakeBackend) {
        let backend = FakeBackend()
        return (PlayerEngine(backend: backend) { url($0.id) }, backend)
    }
    private let abc = [track("a"), track("b"), track("c")]

    // MARK: Play next / add

    @Test func playNextInsertsAfterTheCurrentTrackAndPreloadsIt() {
        let (engine, backend) = makeEngine()
        engine.play(abc)
        engine.playNext([track("x")])
        #expect(engine.queue.map(\.id) == ["a", "x", "b", "c"])
        #expect(engine.currentTrack?.id == "a")
        #expect(backend.nextSets.last == url("x"))
        #expect(backend.loads.count == 1, "the playing track is not reloaded")
    }

    @Test func playNextWithNothingPlayingStartsThoseTracks() {
        let (engine, backend) = makeEngine()
        engine.playNext([track("x"), track("y")])
        #expect(engine.currentTrack?.id == "x")
        #expect(engine.isPlaying)
        #expect(backend.loads.last == .init(current: url("x"), next: url("y"), autoplay: true))
    }

    @Test func addingToTheEndOfTheLastTrackCreatesAPreload() {
        let (engine, backend) = makeEngine()
        engine.play(abc, startingAt: 2)
        #expect(backend.loads.last?.next == nil)
        engine.addToQueue([track("x")])
        #expect(engine.queue.map(\.id) == ["a", "b", "c", "x"])
        #expect(backend.nextSets.last == url("x"))
    }

    @Test func addingToAnEmptyQueueStartsPlaying() {
        let (engine, _) = makeEngine()
        engine.addToQueue(abc)
        #expect(engine.currentTrack?.id == "a")
        #expect(engine.isPlaying)
    }

    @Test func emptyAdditionsDoNothing() {
        let (engine, backend) = makeEngine()
        engine.play(abc)
        engine.playNext([])
        engine.addToQueue([])
        #expect(backend.nextSets.isEmpty)
        #expect(engine.queue.count == 3)
    }

    @Test func existingEntriesKeepTheirIdsWhenTheQueueIsEdited() {
        let (engine, _) = makeEngine()
        engine.play(abc)
        let before = engine.queueItems.map(\.id)
        engine.playNext([track("x")])
        let after = engine.queueItems.map(\.id)
        #expect(Set(before).isSubset(of: Set(after)))
        #expect(after.count == 4)
    }

    // MARK: Remove

    @Test func removingTheNextTrackUpdatesThePreload() {
        let (engine, backend) = makeEngine()
        engine.play(abc)
        engine.removeFromQueue(at: 1)
        #expect(engine.queue.map(\.id) == ["a", "c"])
        #expect(backend.nextSets.last == url("c"))
        #expect(backend.loads.count == 1)
    }

    @Test func removingATrackBeforeTheCurrentOneKeepsPlayingWithoutReloading() {
        let (engine, backend) = makeEngine()
        engine.play(abc, startingAt: 1)
        engine.removeFromQueue(at: 0)
        #expect(engine.currentTrack?.id == "b")
        #expect(engine.currentIndex == 0)
        #expect(backend.loads.count == 1)
        #expect(engine.isPlaying)
    }

    @Test func removingThePlayingTrackMovesOnToTheNextOne() {
        let (engine, backend) = makeEngine()
        engine.play(abc)
        engine.removeFromQueue(at: 0)
        #expect(engine.currentTrack?.id == "b")
        #expect(backend.loads.last == .init(current: url("b"), next: url("c"), autoplay: true))
        #expect(engine.isPlaying)
    }

    @Test func removingThePlayingTrackWhilePausedLoadsTheNextOneStillPaused() {
        let (engine, backend) = makeEngine()
        engine.play(abc)
        engine.pause()
        engine.removeFromQueue(at: 0)
        #expect(engine.currentTrack?.id == "b")
        #expect(backend.loads.last?.autoplay == false)
        #expect(!engine.isPlaying)
    }

    @Test func removingThePlayingLastTrackGoesSilentButKeepsTheRest() {
        let (engine, backend) = makeEngine()
        engine.play(abc, startingAt: 2)
        engine.removeFromQueue(at: 2)
        #expect(engine.currentTrack == nil)
        #expect(!engine.isPlaying)
        #expect(backend.stops == 1)
        #expect(engine.queue.map(\.id) == ["a", "b"])
    }

    @Test func removingAnInvalidIndexChangesNothing() {
        let (engine, backend) = makeEngine()
        engine.play(abc)
        engine.removeFromQueue(at: 9)
        #expect(engine.queue.count == 3)
        #expect(backend.nextSets.isEmpty)
    }

    // MARK: Move and jump

    @Test func movingTracksKeepsPlayingAndRefreshesThePreload() {
        let (engine, backend) = makeEngine()
        engine.play(abc)
        engine.moveInQueue(from: 2, to: 1)
        #expect(engine.queue.map(\.id) == ["a", "c", "b"])
        #expect(engine.currentTrack?.id == "a")
        #expect(backend.nextSets.last == url("c"))
        #expect(backend.loads.count == 1)
    }

    @Test(arguments: [
        (IndexSet(integer: 0), 3, ["b", "c", "a"]),    // dragged below the last row
        (IndexSet(integer: 0), 2, ["b", "a", "c"]),    // dragged between b and c
        (IndexSet(integer: 2), 0, ["c", "a", "b"]),    // dragged above the first row
        (IndexSet(integer: 1), 2, ["a", "b", "c"]),    // dropped where it already was
        (IndexSet(integer: 1), 1, ["a", "b", "c"]),
    ])
    func aListDragMovesTheEntryWhereItWasDropped(offsets: IndexSet, destination: Int, expected: [String]) {
        let (engine, _) = makeEngine()
        engine.play(abc)
        engine.moveInQueue(fromOffsets: offsets, toOffset: destination)
        #expect(engine.queue.map(\.id) == expected)
        #expect(engine.currentTrack?.id == "a", "the playing track stays the playing track")
    }

    @Test func draggingSeveralRowsAtOnceIsIgnored() {
        let (engine, _) = makeEngine()
        engine.play(abc)
        engine.moveInQueue(fromOffsets: IndexSet([0, 1]), toOffset: 3)
        #expect(engine.queue.map(\.id) == ["a", "b", "c"])
    }

    @Test func jumpStartsTheChosenEntry() {
        let (engine, backend) = makeEngine()
        engine.play(abc)
        engine.jump(to: 2)
        #expect(engine.currentTrack?.id == "c")
        #expect(backend.loads.last == .init(current: url("c"), next: nil, autoplay: true))
        engine.jump(to: 9)
        #expect(engine.currentTrack?.id == "c", "an invalid jump is ignored")
    }

    // MARK: Shuffle

    @Test func shuffleKeepsTheCurrentTrackPlayingAndRestoresTheOrderWhenTurnedOff() {
        let (engine, backend) = makeEngine()
        let many = ["a", "b", "c", "d", "e", "f"].map { track($0) }
        engine.play(many, startingAt: 2)                       // "c"

        engine.setShuffle(true)
        #expect(engine.isShuffled)
        #expect(engine.currentTrack?.id == "c")
        #expect(engine.currentIndex == 0)
        #expect(Set(engine.queue.map(\.id)) == ["a", "b", "c", "d", "e", "f"])
        #expect(backend.loads.count == 1, "turning shuffle on must not interrupt the music")
        #expect(backend.nextSets.last == engine.queue.dropFirst().first.flatMap { url($0.id) })

        engine.setShuffle(false)
        #expect(!engine.isShuffled)
        #expect(engine.queue.map(\.id) == ["a", "b", "c", "d", "e", "f"])
        #expect(engine.currentTrack?.id == "c")
        #expect(backend.nextSets.last == url("d"), "the preload follows the restored order")
    }

    @Test func playingShuffledStartsAtTheFirstEntryOfTheShuffledQueue() {
        let (engine, backend) = makeEngine()
        let many = ["a", "b", "c", "d", "e", "f"].map { track($0) }
        engine.play(many, shuffled: true)
        #expect(engine.isShuffled)
        #expect(engine.currentIndex == 0)
        #expect(Set(engine.queue.map(\.id)) == Set(many.map(\.id)))
        #expect(backend.loads.count == 1)
        #expect(backend.loads.last?.current == engine.currentTrack.flatMap { url($0.id) })
    }

    // MARK: Repeat

    @Test func repeatOnePreloadsTheSameTrackAndAdvancingStaysOnIt() {
        let (engine, backend) = makeEngine()
        engine.play(abc, startingAt: 1)
        engine.setRepeat(.one)
        #expect(engine.repeatMode == .one)
        #expect(backend.nextSets.last == url("b"))

        backend.emit(.timeChanged(elapsed: 150, duration: 200))
        backend.emit(.advancedToNext)

        #expect(engine.currentTrack?.id == "b")
        #expect(engine.currentIndex == 1)
        #expect(engine.elapsed == 0)
        #expect(backend.nextSets.last == url("b"), "keeps preloading itself")
    }

    @Test func repeatOneStillLetsTheUserSkipForward() {
        let (engine, _) = makeEngine()
        engine.play(abc)
        engine.setRepeat(.one)
        engine.next()
        #expect(engine.currentTrack?.id == "b")
    }

    @Test func repeatAllPreloadsTheFirstTrackAfterTheLastOne() {
        let (engine, backend) = makeEngine()
        engine.play(abc, startingAt: 2)
        engine.setRepeat(.all)
        #expect(backend.nextSets.last == url("a"))

        backend.emit(.advancedToNext)

        #expect(engine.currentTrack?.id == "a")
        #expect(engine.currentIndex == 0)
    }

    @Test func repeatAllMakesNextAndPreviousWrapAround() {
        let (engine, backend) = makeEngine()
        engine.play(abc, startingAt: 2)
        engine.setRepeat(.all)

        engine.next()
        #expect(engine.currentTrack?.id == "a")
        #expect(backend.loads.last?.current == url("a"))

        engine.previous()                                   // early in "a": wraps back to the last track
        #expect(engine.currentTrack?.id == "c")
    }

    @Test func withoutRepeatTheQueueEndsAtTheLastTrack() {
        let (engine, backend) = makeEngine()
        engine.play(abc, startingAt: 2)
        engine.next()
        #expect(engine.currentTrack?.id == "c")
        backend.emit(.finishedQueue)
        #expect(!engine.isPlaying)
    }

    @Test func aQueueOfBrokenTracksDoesNotLoopForeverEvenWithRepeatAll() {
        let (engine, backend) = makeEngine()
        engine.play(abc)
        engine.setRepeat(.all)

        backend.emit(.itemFailed("x"))
        backend.emit(.itemFailed("x"))
        backend.emit(.itemFailed("x"))

        #expect(backend.loads.count == 3, "a, b, c are each tried once")
        #expect(!engine.isPlaying)
        #expect(backend.stops == 1)
    }

    @Test func consecutiveFailuresStopInsteadOfSkippingThroughLargeQueue() {
        let (engine, backend) = makeEngine()
        let many = (1...10).map { track("t\($0)", duration: 100) }
        engine.play(many)

        backend.emit(.itemFailed("x"))
        backend.emit(.itemFailed("x"))
        backend.emit(.itemFailed("x"))

        #expect(backend.loads.count == PlayerEngine.maxConsecutiveFailures)
        #expect(engine.currentTrack?.id == "t3")
        #expect(!engine.isPlaying)
        #expect(engine.error == .playbackFailed("x"))
        #expect(backend.stops == 1)
    }

    @Test func playingResetsConsecutiveFailureCounter() {
        let (engine, backend) = makeEngine()
        let many = (1...10).map { track("t\($0)", duration: 100) }
        engine.play(many)

        backend.emit(.itemFailed("x"))
        backend.emit(.itemFailed("x"))
        backend.emit(.timeChanged(elapsed: 1.0, duration: 100))
        backend.emit(.itemFailed("x"))
        backend.emit(.itemFailed("x"))

        #expect(engine.isPlaying)
        #expect(engine.currentTrack?.id == "t5")

        backend.emit(.itemFailed("x"))

        #expect(!engine.isPlaying)
        #expect(engine.currentTrack?.id == "t5")
        #expect(backend.stops == 1)
    }

    @Test func stopKeepsTheRepeatPreference() {
        let (engine, _) = makeEngine()
        engine.play(abc)
        engine.setRepeat(.all)
        engine.setShuffle(true)
        engine.stop()
        #expect(engine.repeatMode == .all)
        #expect(!engine.isShuffled)
        #expect(engine.queue.isEmpty)
    }
}

/// Plays the part of the system audio session.
@MainActor
final class FakeSession: AudioSessionController {
    var onEvent: (@MainActor (AudioSessionEvent) -> Void)?
    private(set) var activations = 0
    private(set) var forceReclaims = 0
    private(set) var deactivations = 0
    func activate() { activations += 1 }
    func activate(forceReclaim: Bool) {
        activations += 1
        if forceReclaim { forceReclaims += 1 }
    }
    func deactivate() { deactivations += 1 }
    func emit(_ event: AudioSessionEvent) { onEvent?(event) }
}

@MainActor @Suite struct PlayerEngineAudioSessionTests {
    private func makeEngine() -> (PlayerEngine, FakeBackend, FakeSession) {
        let backend = FakeBackend()
        let session = FakeSession()
        return (PlayerEngine(backend: backend, session: session) { url($0.id) }, backend, session)
    }
    private let abc = [track("a"), track("b"), track("c")]

    // MARK: Claiming and releasing the session

    @Test func startingPlaybackClaimsTheSession() {
        let (engine, _, session) = makeEngine()
        engine.play(abc)
        #expect(session.activations == 1)
    }

    @Test func resumingAfterAPauseClaimsItAgain() {
        let (engine, _, session) = makeEngine()
        engine.play(abc)
        engine.pause()
        #expect(session.deactivations == 0, "a pause keeps the session so lock-screen controls keep working")
        engine.play()
        #expect(session.activations == 2)
        #expect(session.forceReclaims == 2, "starting and resuming after pause both reclaim audio focus for CarPlay")
    }

    @Test func skippingWhilePlayingDoesNotBounceAudioSession() {
        let (engine, _, session) = makeEngine()
        engine.play(abc)
        #expect(session.forceReclaims == 1)
        engine.next()
        #expect(session.activations == 2)
        #expect(session.forceReclaims == 1, "skipping while already playing should stay smooth without bouncing")
    }

    @Test func startingANewQueueReclaimsAudioFocusEvenIfEngineThoughtItWasPlaying() {
        let (engine, _, session) = makeEngine()
        engine.play(abc)
        engine.play([track("d")])
        #expect(session.forceReclaims == 2, "explicit new selection reclaims focus even if the car tuner silently took speakers")
    }

    @Test func mediaServicesResetReloadsWhenPlayingAndMarksReloadWhenPaused() {
        let (engine, backend, session) = makeEngine()
        engine.play(abc)
        session.emit(.mediaServicesReset)
        #expect(engine.isPlaying)
        #expect(backend.loads.count == 2)
        #expect(session.forceReclaims == 2)

        engine.pause()
        session.emit(.mediaServicesReset)
        #expect(!engine.isPlaying)
        #expect(backend.loads.count == 2, "stay paused after reset")
        engine.play()
        #expect(backend.loads.count == 3, "next play reloads into the fresh media pipeline")
    }

    @Test func aPausedLoadDoesNotClaimTheSession() {
        let (engine, _, session) = makeEngine()
        engine.play(abc)
        engine.pause()
        engine.removeFromQueue(at: 0)            // loads the next track, still paused
        #expect(session.activations == 1)
    }

    @Test func stoppingReleasesTheSession() {
        let (engine, _, session) = makeEngine()
        engine.play(abc)
        engine.stop()
        #expect(session.deactivations == 1)
    }

    @Test func theQueueEndingReleasesTheSession() {
        let (engine, backend, session) = makeEngine()
        engine.play(abc, startingAt: 2)
        backend.emit(.finishedQueue)
        #expect(session.deactivations == 1)
    }

    @Test func aFatalFailureReleasesTheSession() {
        let (engine, backend, session) = makeEngine()
        engine.play(abc, startingAt: 2)
        backend.emit(.itemFailed("boom"))
        #expect(session.deactivations == 1)
    }

    @Test func removingTheLastPlayingTrackReleasesTheSession() {
        let (engine, _, session) = makeEngine()
        engine.play(abc, startingAt: 2)
        engine.removeFromQueue(at: 2)
        #expect(session.deactivations == 1)
    }

    @Test func playingAfterTheQueueEndedClaimsTheSessionAgain() {
        let (engine, backend, session) = makeEngine()
        engine.play(abc, startingAt: 2)
        backend.emit(.finishedQueue)
        engine.play()
        #expect(session.activations == 2)
        #expect(engine.isPlaying)
    }

    // MARK: Interruptions

    @Test func anInterruptionPausesAndTheSystemsGoAheadResumes() {
        let (engine, backend, session) = makeEngine()
        engine.play(abc)

        session.emit(.interruptionBegan)
        #expect(!engine.isPlaying)
        #expect(backend.pauses == 1)

        session.emit(.interruptionEnded(shouldResume: true))
        #expect(engine.isPlaying)
        #expect(backend.plays == 1)
        #expect(session.activations == 2, "resuming reclaims the session")
        #expect(backend.loads.count == 1, "it resumes the same track, no reload")
    }

    @Test func withoutTheSystemsGoAheadItStaysPaused() {
        let (engine, backend, session) = makeEngine()
        engine.play(abc)
        session.emit(.interruptionBegan)
        session.emit(.interruptionEnded(shouldResume: false))
        #expect(!engine.isPlaying)
        #expect(backend.plays == 0)
    }

    @Test func anInterruptionWhilePausedNeverStartsPlayback() {
        let (engine, backend, session) = makeEngine()
        engine.play(abc)
        engine.pause()
        session.emit(.interruptionBegan)
        session.emit(.interruptionEnded(shouldResume: true))
        #expect(!engine.isPlaying)
        #expect(backend.plays == 0)
    }

    @Test func aDeliberatePauseDuringAnInterruptionCancelsTheAutomaticResume() {
        let (engine, backend, session) = makeEngine()
        engine.play(abc)
        session.emit(.interruptionBegan)
        engine.pause()                                       // the user pressed pause on the lock screen
        session.emit(.interruptionEnded(shouldResume: true))
        #expect(!engine.isPlaying)
        #expect(backend.plays == 0)
    }

    @Test func playingByHandDuringAnInterruptionIsNotStartedTwice() {
        let (engine, backend, session) = makeEngine()
        engine.play(abc)
        session.emit(.interruptionBegan)
        engine.play()
        session.emit(.interruptionEnded(shouldResume: true))
        #expect(engine.isPlaying)
        #expect(backend.plays == 1)
    }

    @Test func interruptionsWithoutAQueueAreIgnored() {
        let (engine, backend, session) = makeEngine()
        session.emit(.interruptionBegan)
        session.emit(.interruptionEnded(shouldResume: true))
        #expect(!engine.isPlaying)
        #expect(backend.pauses == 0)
        #expect(backend.plays == 0)
    }

    // MARK: Output device

    @Test func losingTheOutputDevicePausesAndDoesNotAutoResume() {
        let (engine, backend, session) = makeEngine()
        engine.play(abc)

        session.emit(.outputDeviceLost)
        #expect(!engine.isPlaying)
        #expect(backend.pauses == 1)

        session.emit(.interruptionEnded(shouldResume: true))
        #expect(!engine.isPlaying, "unplugged headphones must never restart the music by themselves")
    }

    @Test func losingTheOutputWhilePausedDoesNothing() {
        let (engine, backend, session) = makeEngine()
        engine.play(abc)
        engine.pause()
        session.emit(.outputDeviceLost)
        #expect(backend.pauses == 1, "only the user's own pause")
    }

    @Test func theEngineWorksWithoutASession() {
        let backend = FakeBackend()
        let engine = PlayerEngine(backend: backend) { url($0.id) }
        engine.play(abc)
        engine.pause()
        engine.stop()
        #expect(backend.loads.count == 1)
    }
}

@Suite struct NetworkKindTests {
    @Test(arguments: [
        (false, false, NetworkKind.wifi), (true, false, .cellular), (false, true, .cellular), (true, true, .cellular),
    ])
    func expensiveOrCellularLinksAreCellular(expensive: Bool, cellular: Bool, expected: NetworkKind) {
        #expect(NetworkMonitor.kind(isExpensive: expensive, usesCellular: cellular) == expected)
    }
}

@MainActor @Suite struct PlayerEngineFavoriteAndEpochTests {
    private func makeEngine() -> (PlayerEngine, FakeBackend) {
        let backend = FakeBackend()
        return (PlayerEngine(backend: backend) { url($0.id) }, backend)
    }
    private let abc = [track("a"), track("b"), track("c")]

    @Test func settingFavoriteUpdatesEveryQueuedCopyOfTheTrack() {
        let (engine, _) = makeEngine()
        engine.play(abc + [track("a")])
        #expect(engine.queue.map(\.isFavorite) == [false, false, false, false])

        engine.setFavorite(true, forTrackID: "a")

        #expect(engine.queue.map(\.isFavorite) == [true, false, false, true])
        #expect(engine.currentTrack?.isFavorite == true)
        engine.setFavorite(false, forTrackID: "a")
        #expect(engine.currentTrack?.isFavorite == false)
    }

    @Test func theFavoriteFlagSurvivesUnshuffling() {
        let (engine, _) = makeEngine()
        engine.play(abc)
        engine.setShuffle(true)
        engine.setFavorite(true, forTrackID: "c")
        engine.setShuffle(false)
        #expect(engine.queue.first { $0.id == "c" }?.isFavorite == true)
    }

    @Test func unknownTracksAreIgnored() {
        let (engine, _) = makeEngine()
        engine.play(abc)
        engine.setFavorite(true, forTrackID: "zzz")
        #expect(engine.queue.allSatisfy { !$0.isFavorite })
    }

    @Test func theEpochChangesOnJumpsButNotOnPlainProgress() async {
        let (engine, backend) = makeEngine()
        engine.play(abc)
        let afterPlay = engine.positionEpoch
        #expect(afterPlay > 0)

        backend.emit(.timeChanged(elapsed: 5, duration: 200))
        backend.emit(.timeChanged(elapsed: 5.5, duration: 200))
        #expect(engine.positionEpoch == afterPlay, "ordinary ticks must not look like jumps")

        await engine.seek(to: 60)
        #expect(engine.positionEpoch == afterPlay + 1)

        backend.emit(.advancedToNext)
        #expect(engine.positionEpoch == afterPlay + 2)
    }

    @Test func repeatOneRestartCountsAsAJump() {
        let (engine, backend) = makeEngine()
        engine.play(abc)
        engine.setRepeat(.one)
        let before = engine.positionEpoch
        backend.emit(.advancedToNext)                       // same track again
        #expect(engine.positionEpoch == before + 1)
        #expect(engine.currentTrack?.id == "a")
    }

    @Test func theEndOfTheQueueCountsAsAJump() {
        let (engine, backend) = makeEngine()
        engine.play(abc, startingAt: 2)
        let before = engine.positionEpoch
        backend.emit(.finishedQueue)
        #expect(engine.positionEpoch == before + 1)
    }
}
