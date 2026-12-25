import Foundation
import Testing
@testable import JellyCore

private func tracks(_ ids: String...) -> [Track] { ids.map { testTrack($0, duration: 200) } }
private func url(_ id: String) -> URL { URL(string: "https://music.test/\(id)")! }

/// A saved state built the way the persister builds it.
func savedState(ids: [String] = ["a", "b", "c"], current: Int = 1, position: TimeInterval = 42,
                        repeatMode: RepeatMode = .off, shuffled: Bool = false, userID: String = "user-1") -> SavedPlayback {
    var queue = PlaybackQueue()
    var generator = SeededGenerator(seed: 5)
    queue.replace(with: ids.map { testTrack($0, duration: 200) }, startAt: current, using: &generator)
    queue.repeatMode = repeatMode
    if shuffled { queue.setShuffled(true, using: &generator) }
    return SavedPlayback(userID: userID, queue: queue, position: position)
}

final class MemoryPlaybackStore: PlaybackStateStore, @unchecked Sendable {
    private let lock = NSLock()
    private var state: SavedPlayback?
    private var saveCount = 0
    private var clearCount = 0
    init(_ state: SavedPlayback? = nil) { self.state = state }
    func load() -> SavedPlayback? { lock.lock(); defer { lock.unlock() }; return state }
    func save(_ state: SavedPlayback) { lock.lock(); defer { lock.unlock() }; self.state = state; saveCount += 1 }
    func clear() { lock.lock(); defer { lock.unlock() }; state = nil; clearCount += 1 }
    var saves: Int { lock.lock(); defer { lock.unlock() }; return saveCount }
    var clears: Int { lock.lock(); defer { lock.unlock() }; return clearCount }
}

@MainActor
private func eventually(_ timeout: Double = 3, _ condition: @MainActor () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .seconds(timeout))
    while ContinuousClock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(15))
    }
    return condition()
}

// MARK: - The file

@Suite struct PlaybackStateStoreTests {
    private func makeStore() -> (FilePlaybackStateStore, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ephyrio-tests-\(UUID().uuidString)", isDirectory: true)
        return (FilePlaybackStateStore(fileURL: directory.appendingPathComponent("nested/playback-state.json")), directory)
    }

    @Test func aMissingFileIsNoState() {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(store.load() == nil)
    }

    @Test func theWholeQueueSurvivesTheFileIncludingShuffleAndRepeat() throws {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let saved = savedState(ids: ["a", "b", "c", "d", "e"], current: 2, position: 77.5, repeatMode: .all, shuffled: true)

        store.save(saved)                                      // also creates the missing folders
        let loaded = try #require(store.load())

        #expect(loaded == saved)
        #expect(loaded.queue.repeatMode == .all)
        #expect(loaded.queue.isShuffled)
        var unshuffled = loaded.queue
        unshuffled.setShuffled(false)                           // the original order must have been saved too
        #expect(unshuffled.tracks.map(\.id) == ["a", "b", "c", "d", "e"])
    }

    @Test func savingAgainReplacesTheOldState() throws {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        store.save(savedState(position: 10))
        store.save(savedState(position: 99))
        #expect(try #require(store.load()).position == 99)
    }

    @Test func aDamagedFileIsIgnoredAndRemoved() throws {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{ this is not json".utf8).write(to: store.fileURL)

        #expect(store.load() == nil)
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path), "no point keeping a file that can never be read")
    }

    @Test func aFileFromAnotherVersionIsIgnored() throws {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        store.save(savedState())
        var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: store.fileURL)) as? [String: Any])
        json["version"] = SavedPlayback.currentVersion + 1
        try JSONSerialization.data(withJSONObject: json).write(to: store.fileURL)

        #expect(store.load() == nil)
    }

    @Test func clearRemovesTheFileAndIsHarmlessTwice() {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        store.save(savedState())
        store.clear()
        store.clear()
        #expect(store.load() == nil)
    }
}

// MARK: - Restoring into the engine

@MainActor @Suite struct PlayerEngineRestoreTests {
    private func make(missing: Set<String> = []) -> (PlayerEngine, FakeBackend, FakeSession) {
        let backend = FakeBackend()
        let session = FakeSession()
        return (PlayerEngine(backend: backend, session: session) { missing.contains($0.id) ? nil : url($0.id) }, backend, session)
    }

    @Test func bringsBackTheQueueAndTheCurrentTrackPausedAtTheSavedPosition() async {
        let (engine, backend, _) = make()

        await engine.restore(savedState(ids: ["a", "b", "c"], current: 1, position: 42))

        #expect(engine.queue.map(\.id) == ["a", "b", "c"])
        #expect(engine.currentTrack?.id == "b")
        #expect(engine.currentIndex == 1)
        #expect(!engine.isPlaying)
        #expect(engine.elapsed == 42)
        #expect(engine.duration == 200)
        #expect(backend.loads == [.init(current: url("b"), next: url("c"), autoplay: false)])
        #expect(backend.seeks == [42])
        #expect(backend.plays == 0)
    }

    @Test func bringsBackShuffleAndRepeatAndPreloadsAccordingly() async {
        let (engine, backend, _) = make()
        await engine.restore(savedState(ids: ["a", "b", "c", "d"], current: 2, repeatMode: .all, shuffled: true))
        #expect(engine.repeatMode == .all)
        #expect(engine.isShuffled)
        #expect(engine.currentIndex == 0, "the current track is first in a shuffled queue")
        #expect(backend.loads.last?.next == engine.queue.dropFirst().first.flatMap { url($0.id) })
    }

    @Test func startsNothingByItself() async {
        let (engine, _, session) = make()
        await engine.restore(savedState())
        #expect(session.activations == 0, "the audio session is not claimed until the user plays")
        #expect(engine.playSessionID == nil, "no listening session has started yet")
        #expect(engine.error == nil)
    }

    @Test func playingAfterARestoreResumesTheSameTrackAndStartsAListeningSession() async {
        let (engine, backend, session) = make()
        await engine.restore(savedState(current: 1, position: 42))

        engine.play()

        #expect(engine.isPlaying)
        #expect(backend.plays == 1)
        #expect(backend.loads.count == 1, "it resumes what is loaded, no reload")
        #expect(session.activations == 1)
        #expect(engine.playSessionID != nil)
        #expect(engine.elapsed == 42)
    }

    @Test func aPositionTooCloseToTheEndStartsTheTrackOver() async {
        let (engine, backend, _) = make()
        await engine.restore(savedState(position: 198))          // 200 s track
        #expect(engine.elapsed == 0)
        #expect(backend.seeks.isEmpty)
    }

    @Test func aZeroPositionDoesNotSeek() async {
        let (engine, backend, _) = make()
        await engine.restore(savedState(position: 0))
        #expect(backend.seeks.isEmpty)
        #expect(engine.currentTrack?.id == "b")
    }

    @Test func theAudioLayersEarlyClockCannotWipeTheRestoredPosition() async {
        let (engine, backend, _) = make()
        await engine.restore(savedState(position: 42))

        backend.emit(.timeChanged(elapsed: 0, duration: 197.4))     // AVPlayer reports 0 before it applies the seek

        #expect(engine.elapsed == 42)
        #expect(engine.duration == 200, "an inaccurate remote estimate must not shrink the tagged duration")

        engine.play()
        backend.emit(.timeChanged(elapsed: 43, duration: 197.4))
        #expect(engine.elapsed == 43, "once the user plays, the clock is trusted again")
    }

    @Test func seekingAfterARestoreTakesBackControlOfTheClock() async {
        let (engine, backend, _) = make()
        await engine.restore(savedState(position: 42))
        await engine.seek(to: 100)
        backend.emit(.timeChanged(elapsed: 101, duration: nil))
        #expect(engine.elapsed == 101)
    }

    @Test func isIgnoredWhenTheUserAlreadyStartedSomething() async {
        let (engine, backend, _) = make()
        engine.play(tracks("x", "y"))

        await engine.restore(savedState())

        #expect(engine.queue.map(\.id) == ["x", "y"])
        #expect(backend.loads.count == 1)
    }

    @Test func aSavedQueueWithoutACurrentTrackRestoresNothing() async {
        let (engine, backend, _) = make()
        var queue = savedState(ids: ["a"], current: 0).queue
        queue.remove(at: 0)                                          // empty, nothing current
        await engine.restore(SavedPlayback(userID: "user-1", queue: queue, position: 0))
        #expect(engine.queue.isEmpty)
        #expect(backend.loads.isEmpty)
    }

    @Test func aTrackWithoutAStreamURLIsReportedAndNothingPlays() async {
        let (engine, backend, _) = make(missing: ["b", "c"])         // signed out, say
        await engine.restore(savedState(ids: ["a", "b", "c"], current: 1))
        #expect(engine.error == .noStreamURL(trackID: "c"))
        #expect(!engine.isPlaying)
        #expect(backend.loads.isEmpty)
    }

    @Test func aFailureWhileRestoredNeverStartsPlayingAnotherTrack() async {
        let (engine, backend, session) = make()
        await engine.restore(savedState(current: 1, position: 42))     // e.g. the server is unreachable at launch

        backend.emit(.itemFailed("could not connect"))

        #expect(engine.error == .playbackFailed("could not connect"))
        #expect(!engine.isPlaying, "the app must not start music by itself because a track failed to load")
        #expect(backend.loads.count == 1, "no skip to the next track")
        #expect(session.activations == 0)
        #expect(engine.currentTrack?.id == "b")

        engine.play()                                                  // the user retries
        #expect(engine.isPlaying)
        #expect(backend.loads.count == 2, "the track is loaded again")
        #expect(backend.loads.last == .init(current: url("b"), next: url("c"), autoplay: true))
    }

    @Test func aPausedLoadDoesNotOpenAListeningSessionUntilPlay() async {
        let (engine, _, _) = make()
        engine.play(tracks("a", "b"))
        engine.pause()
        engine.removeFromQueue(at: 0)                                  // loads "b", still paused
        #expect(engine.playSessionID == nil)
        engine.play()
        #expect(engine.playSessionID != nil)
    }
}

// MARK: - When the state is saved

@MainActor @Suite struct PlaybackStatePersisterTests {
    private struct Rig {
        let engine: PlayerEngine
        let backend: FakeBackend
        let store: MemoryPlaybackStore
        let persister: PlaybackStatePersister
    }

    private func make(userID: String? = "user-1", debounce: Duration = .milliseconds(40), interval: Duration = .seconds(60),
                      stored: SavedPlayback? = nil) -> Rig {
        let backend = FakeBackend()
        let engine = PlayerEngine(backend: backend) { url($0.id) }
        let store = MemoryPlaybackStore(stored)
        let persister = PlaybackStatePersister(engine: engine, store: store, progressInterval: interval, debounce: debounce, userID: { userID })
        return Rig(engine: engine, backend: backend, store: store, persister: persister)
    }

    @Test func savesNothingBeforeItIsStarted() async {
        let rig = make()
        rig.engine.play(tracks("a", "b"))
        try? await Task.sleep(for: .milliseconds(150))
        #expect(rig.store.load() == nil)
        #expect(rig.store.saves == 0 && rig.store.clears == 0)
    }

    @Test func savesTheQueueSoonAfterPlayingStarts() async {
        let rig = make()
        rig.persister.start()
        rig.engine.play(tracks("a", "b", "c"), startingAt: 1)

        #expect(await eventually { rig.store.load()?.queue.tracks.map(\.id) == ["a", "b", "c"] })
        #expect(rig.store.load()?.queue.currentTrack?.id == "b")
        #expect(rig.store.load()?.userID == "user-1")
    }

    @Test func savesThePositionWhenPaused() async {
        let rig = make()
        rig.persister.start()
        rig.engine.play(tracks("a", "b"))
        rig.backend.emit(.timeChanged(elapsed: 61.5, duration: 200))

        rig.engine.pause()

        #expect(await eventually { rig.store.load()?.position == 61.5 })
    }

    @Test func savesQueueEdits() async {
        let rig = make()
        rig.persister.start()
        rig.engine.play(tracks("a", "b"))
        _ = await eventually { rig.store.load() != nil }

        rig.engine.playNext(tracks("x"))
        rig.engine.setRepeat(.all)

        #expect(await eventually { rig.store.load()?.queue.tracks.map(\.id) == ["a", "x", "b"] })
        #expect(await eventually { rig.store.load()?.queue.repeatMode == .all })
    }

    @Test func savesTheMovingPositionWhileSomethingPlaysEvenWithoutAnyOtherChange() async {
        let rig = make(debounce: .seconds(30), interval: .milliseconds(40))   // the debounce never fires here
        rig.persister.start()
        rig.engine.play(tracks("a", "b"))
        rig.backend.emit(.timeChanged(elapsed: 33, duration: 200))

        #expect(await eventually { rig.store.load()?.position == 33 }, "the periodic save must pick up the position")
    }

    @Test func burstsOfChangesAreMergedIntoFewWrites() async {
        let rig = make(debounce: .milliseconds(150))
        rig.persister.start()
        let baseline = rig.store.saves
        rig.engine.play(tracks("a", "b", "c", "d"))
        for index in 0..<10 { rig.engine.addToQueue(tracks("n\(index)")) }

        #expect(await eventually { rig.store.load()?.queue.tracks.count == 14 })
        try? await Task.sleep(for: .milliseconds(300))
        #expect(rig.store.saves - baseline <= 2, "eleven edits should not mean eleven writes")
    }

    @Test func flushNowSavesAtOnceWithoutWaitingForTheDebounce() {
        let rig = make(debounce: .seconds(30))
        rig.persister.start()
        rig.engine.play(tracks("a", "b"))

        rig.persister.flushNow()

        #expect(rig.store.load()?.queue.tracks.map(\.id) == ["a", "b"], "this is what runs when the app goes to the background")
    }

    @Test func anEmptyQueueRemovesTheSavedState() async {
        let rig = make()
        rig.persister.start()
        rig.engine.play(tracks("a", "b"))
        _ = await eventually { rig.store.load() != nil }

        rig.engine.stop()                                          // also what signing out does

        #expect(await eventually { rig.store.load() == nil })
    }

    @Test func nothingIsSavedWhileNoOneIsSignedIn() async {
        let rig = make(userID: nil)
        rig.persister.start()
        rig.engine.play(tracks("a", "b"))
        rig.persister.flushNow()
        try? await Task.sleep(for: .milliseconds(150))
        #expect(rig.store.load() == nil)
    }

    @Test func startingAfterARestoreKeepsTheRestoredQueue() async {
        let stored = savedState(ids: ["a", "b", "c"], current: 1, position: 42)
        let rig = make(stored: stored)

        await rig.engine.restore(stored)                           // the order the app uses: restore first, then start
        rig.persister.start()

        #expect(rig.store.load()?.queue.tracks.map(\.id) == ["a", "b", "c"])
        #expect(rig.store.load()?.position == 42)
    }

    @Test func startingWithNothingQueuedClearsLeftoverState() {
        let rig = make(stored: savedState())
        rig.persister.start()                                      // a restore that was skipped or refused
        #expect(rig.store.load() == nil)
    }

    @Test func aStoppedPersisterWritesNothingMore() async {
        let rig = make()
        rig.persister.start()
        rig.engine.play(tracks("a", "b"))
        _ = await eventually { rig.store.load() != nil }

        rig.persister.stop()
        rig.engine.addToQueue(tracks("x"))
        rig.persister.flushNow()
        try? await Task.sleep(for: .milliseconds(150))

        #expect(rig.store.load()?.queue.tracks.map(\.id) == ["a", "b"])
    }
}
