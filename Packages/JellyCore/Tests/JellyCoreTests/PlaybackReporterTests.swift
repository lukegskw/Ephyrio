import Foundation
import Testing
@testable import JellyCore

/// Records every report in the order the reporter sends them.
private actor RecordingSender: PlaybackReportSending {
    private(set) var reports: [PlaybackReport] = []
    private let delay: Duration
    init(delay: Duration = .zero) { self.delay = delay }
    func send(_ report: PlaybackReport) async throws {
        if delay > .zero { try? await Task.sleep(for: delay) }      // a slow server
        reports.append(report)
    }
    var count: Int { reports.count }
}

@MainActor private final class TestClock {
    var date = Date(timeIntervalSince1970: 1_000_000)
    func advance(_ seconds: TimeInterval) { date.addTimeInterval(seconds) }
}

private func ticks(_ seconds: Double) -> Int { Int(seconds * 10_000_000) }

private func info(of report: PlaybackReport) -> PlaybackReportInfo {
    switch report {
    case .started(let info), .progress(let info), .stopped(let info): info
    }
}

/// Waits until the sender holds at least `count` reports (they are delivered asynchronously).
private func waitForReports(_ sender: RecordingSender, count: Int, timeout: Double = 3) async -> [PlaybackReport] {
    let deadline = ContinuousClock.now.advanced(by: .seconds(timeout))
    while ContinuousClock.now < deadline {
        if await sender.count >= count { break }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return await sender.reports
}

/// Gives unexpected extra reports time to show up, so "nothing else was sent" assertions mean something.
private func quiet() async { try? await Task.sleep(for: .milliseconds(120)) }

/// Per-test "is anyone signed in?" switch (never shared between tests, which run in parallel).
@MainActor private final class SignInSwitch {
    var isSignedIn: Bool
    init(_ isSignedIn: Bool) { self.isSignedIn = isSignedIn }
}

@MainActor
private final class Rig {
    let engine: PlayerEngine
    let backend = FakeBackend()
    let sender: RecordingSender
    let clock = TestClock()
    let signIn: SignInSwitch
    let reporter: PlaybackReporter
    let tracks = [testTrack("a", duration: 200), testTrack("b", duration: 180), testTrack("c", duration: 60)]

    init(progressInterval: Duration = .seconds(60), signedIn: Bool = true, serverDelay: Duration = .zero,
         playMethod: @escaping @MainActor (Track) -> ReportedPlayMethod = { _ in .directPlay }) {
        sender = RecordingSender(delay: serverDelay)
        let backend = self.backend
        engine = PlayerEngine(backend: backend) { URL(string: "https://music.test/\($0.id)") }
        let sender = self.sender
        let clock = self.clock
        let signIn = SignInSwitch(signedIn)
        self.signIn = signIn
        reporter = PlaybackReporter(engine: engine, progressInterval: progressInterval, now: { clock.date },
                                    playMethod: playMethod, sender: { signIn.isSignedIn ? sender : nil })
    }
}

@MainActor @Suite struct PlaybackReporterTests {
    @Test func reportsAStartWhenATrackBegins() async {
        let rig = Rig()
        rig.engine.play(rig.tracks)

        let reports = await waitForReports(rig.sender, count: 1)

        #expect(reports.count == 1)
        guard case .started(let started) = reports.first else { Issue.record("expected a start report"); return }
        #expect(started.itemID == "a")
        #expect(started.positionTicks == 0)
        #expect(!started.isPaused)
        #expect(started.playMethod == .directPlay)
        #expect(started.repeatMode == .off)
        #expect(!started.isShuffled)
        #expect(started.playSessionID == rig.engine.playSessionID)
    }

    @Test func pausingAndResumingReportProgress() async {
        let rig = Rig()
        rig.engine.play(rig.tracks)
        _ = await waitForReports(rig.sender, count: 1)

        rig.backend.emit(.timeChanged(elapsed: 12.5, duration: 200))
        rig.engine.pause()
        var reports = await waitForReports(rig.sender, count: 2)
        guard case .progress(let paused) = reports.last else { Issue.record("expected progress on pause"); return }
        #expect(paused.isPaused)
        #expect(paused.positionTicks == ticks(12.5))

        rig.engine.play()
        reports = await waitForReports(rig.sender, count: 3)
        guard case .progress(let resumed) = reports.last else { Issue.record("expected progress on resume"); return }
        #expect(!resumed.isPaused)
        #expect(resumed.playSessionID == paused.playSessionID, "pause and resume stay in the same session")
    }

    @Test func aSeekReportsTheNewPosition() async {
        let rig = Rig()
        rig.engine.play(rig.tracks)
        _ = await waitForReports(rig.sender, count: 1)

        await rig.engine.seek(to: 90)

        let reports = await waitForReports(rig.sender, count: 2)
        guard case .progress(let moved) = reports.last else { Issue.record("expected progress on seek"); return }
        #expect(moved.positionTicks == ticks(90))
        #expect(!moved.isPaused)
    }

    @Test func skippingStopsTheOldTrackAtItsPositionAndStartsTheNext() async {
        let rig = Rig()
        rig.engine.play(rig.tracks)
        _ = await waitForReports(rig.sender, count: 1)
        let firstSession = rig.engine.playSessionID

        rig.clock.advance(30)                       // 30 s of listening
        rig.engine.next()

        let reports = await waitForReports(rig.sender, count: 3)
        #expect(reports.count == 3)
        guard case .started = reports[0], case .stopped(let stopped) = reports[1], case .started(let started) = reports[2] else {
            Issue.record("expected start, stop, start; got \(reports)"); return
        }
        #expect(stopped.itemID == "a")
        #expect(stopped.playSessionID == firstSession)
        #expect(stopped.positionTicks == ticks(30))
        #expect(started.itemID == "b")
        #expect(started.playSessionID != firstSession, "every track is its own session")
    }

    @Test func aTrackThatPlayedToTheEndIsStoppedAtItsFullLength() async {
        let rig = Rig()
        rig.engine.play(rig.tracks)
        _ = await waitForReports(rig.sender, count: 1)

        rig.clock.advance(198.6)                    // the estimate falls just short of the 200 s track
        rig.backend.emit(.advancedToNext)

        let reports = await waitForReports(rig.sender, count: 3)
        guard case .stopped(let stopped) = reports[1] else { Issue.record("expected a stop"); return }
        #expect(stopped.positionTicks == ticks(200), "close to the end counts as the end, so the server counts the play")
    }

    @Test func theEstimateNeverExceedsTheTrackLength() async {
        let rig = Rig()
        rig.engine.play(rig.tracks)
        _ = await waitForReports(rig.sender, count: 1)

        rig.clock.advance(900)
        rig.engine.next()

        let reports = await waitForReports(rig.sender, count: 3)
        guard case .stopped(let stopped) = reports[1] else { Issue.record("expected a stop"); return }
        #expect(stopped.positionTicks == ticks(200))
    }

    @Test func stoppingTheEngineReportsAStop() async {
        let rig = Rig()
        rig.engine.play(rig.tracks)
        _ = await waitForReports(rig.sender, count: 1)
        rig.clock.advance(10)

        rig.engine.stop()

        let reports = await waitForReports(rig.sender, count: 2)
        guard case .stopped(let stopped) = reports.last else { Issue.record("expected a stop"); return }
        #expect(stopped.positionTicks == ticks(10))
        #expect(stopped.itemID == "a")
    }

    @Test func theEndOfTheQueueReportsAStop() async {
        let rig = Rig()
        rig.engine.play(rig.tracks, startingAt: 2)         // "c", 60 s
        _ = await waitForReports(rig.sender, count: 1)
        rig.clock.advance(60)

        rig.backend.emit(.finishedQueue)

        let reports = await waitForReports(rig.sender, count: 2)
        guard case .stopped(let stopped) = reports.last else { Issue.record("expected a stop"); return }
        #expect(stopped.itemID == "c")
        #expect(stopped.positionTicks == ticks(60))
    }

    @Test func aPausedTrackIsStoppedWhereItWasPaused() async {
        let rig = Rig()
        rig.engine.play(rig.tracks)
        _ = await waitForReports(rig.sender, count: 1)
        rig.backend.emit(.timeChanged(elapsed: 20, duration: 200))
        rig.engine.pause()
        _ = await waitForReports(rig.sender, count: 2)

        rig.clock.advance(600)                          // paused for ten minutes: the position must not move
        rig.engine.next()

        let reports = await waitForReports(rig.sender, count: 4)
        guard case .stopped(let stopped) = reports[2] else { Issue.record("expected a stop; got \(reports)"); return }
        #expect(stopped.positionTicks == ticks(20))
    }

    @Test func repeatingTheSameTrackStartsANewSession() async {
        let rig = Rig()
        rig.engine.play(rig.tracks)
        rig.engine.setRepeat(.one)
        _ = await waitForReports(rig.sender, count: 1)
        let first = rig.engine.playSessionID

        rig.clock.advance(199)
        rig.backend.emit(.advancedToNext)               // the same track starts over

        let reports = await waitForReports(rig.sender, count: 3)
        guard case .stopped(let stopped) = reports[1], case .started(let started) = reports[2] else {
            Issue.record("expected a stop then a start; got \(reports)"); return
        }
        #expect(stopped.itemID == "a" && started.itemID == "a")
        #expect(stopped.playSessionID == first)
        #expect(started.playSessionID != first)
    }

    @Test func reportsCarryTheRepeatAndShuffleState() async {
        let rig = Rig()
        rig.engine.play(rig.tracks)
        _ = await waitForReports(rig.sender, count: 1)
        rig.engine.setRepeat(.all)
        rig.engine.setShuffle(true)

        rig.engine.pause()

        let reports = await waitForReports(rig.sender, count: 2)
        let paused = info(of: reports.last!)
        #expect(paused.repeatMode == .all)
        #expect(paused.isShuffled)
    }

    @Test func thePlayMethodComesFromTheProvider() async {
        let rig = Rig(playMethod: { $0.id == "a" ? .transcode : .directPlay })
        rig.engine.play(rig.tracks)
        let reports = await waitForReports(rig.sender, count: 1)
        #expect(info(of: reports[0]).playMethod == .transcode)
    }

    // MARK: Periodic progress

    @Test func reportsProgressPeriodicallyWhilePlayingAndNotWhilePaused() async {
        let rig = Rig(progressInterval: .milliseconds(40))
        rig.engine.play(rig.tracks)
        rig.backend.emit(.timeChanged(elapsed: 7, duration: 200))

        let reports = await waitForReports(rig.sender, count: 4)
        #expect(reports.count >= 4)
        #expect(reports.dropFirst().allSatisfy { if case .progress = $0 { true } else { false } })
        #expect(info(of: reports[1]).positionTicks == ticks(7))

        rig.engine.pause()
        _ = await waitForReports(rig.sender, count: reports.count + 1)
        await quiet()
        let afterPause = await rig.sender.count
        await quiet()
        #expect(await rig.sender.count == afterPause, "no periodic progress while paused")
    }

    // MARK: Signed out and teardown

    @Test func nothingIsSentWhileSignedOut() async {
        let rig = Rig(signedIn: false)
        rig.engine.play(rig.tracks)
        rig.engine.pause()
        rig.engine.next()
        await quiet()
        #expect(await rig.sender.count == 0)
    }

    @Test func aStopStillGoesOutWhenTheUserSignsOutDuringTheTrack() async {
        let rig = Rig()
        rig.engine.play(rig.tracks)
        _ = await waitForReports(rig.sender, count: 1)
        rig.clock.advance(15)

        rig.signIn.isSignedIn = false              // the session is gone before the engine reports its stop
        rig.engine.stop()

        let reports = await waitForReports(rig.sender, count: 2)
        guard case .stopped(let stopped) = reports.last else { Issue.record("the stop was lost; got \(reports)"); return }
        #expect(stopped.positionTicks == ticks(15))
    }

    @Test func aTrackStartedWhileSignedOutIsNeverReportedEvenAfterSigningIn() async {
        let rig = Rig(signedIn: false)
        rig.engine.play(rig.tracks)
        await quiet()                              // the reporter notices the track while nobody is signed in
        rig.signIn.isSignedIn = true
        rig.engine.pause()
        await quiet()
        #expect(await rig.sender.count == 0, "a session that started anonymously stays unreported")
    }

    @Test func aRestoredTrackIsNotReportedUntilTheUserPlaysIt() async {
        let rig = Rig()
        await rig.engine.restore(savedState(ids: ["a", "b", "c"], current: 0, position: 42))
        await quiet()
        #expect(await rig.sender.count == 0, "restoring the queue at launch must not tell the server something is playing")

        rig.engine.play()

        let reports = await waitForReports(rig.sender, count: 1)
        guard case .started(let started) = reports.first else { Issue.record("expected a start; got \(reports)"); return }
        #expect(started.itemID == "a")
        #expect(started.positionTicks == ticks(42), "the listening session starts where the user resumes")
        #expect(!started.isPaused)
    }

    @Test func flushWaitsUntilEveryReportReachedTheServer() async {
        let rig = Rig(serverDelay: .milliseconds(80))               // each report takes 80 ms to be accepted
        rig.engine.play(rig.tracks)
        try? await Task.sleep(for: .milliseconds(30))               // the reporter sees the track start (its report is in flight)
        rig.clock.advance(5)
        rig.engine.stop()

        await rig.reporter.flush()

        // No waiting here: after `flush` both the start and the stop must already be on the server.
        let reports = await rig.sender.reports
        #expect(reports.count == 2)
        guard case .started = reports.first, case .stopped = reports.last else { Issue.record("expected start then stop; got \(reports)"); return }
    }

    @Test func flushWithNothingPendingReturnsAtOnceAndAfterStopDoesNotHang() async {
        let rig = Rig()
        await rig.reporter.flush()                                  // idle: nothing to wait for
        rig.reporter.stop()
        await rig.reporter.flush()                                  // the queue is closed: must still return
        #expect(await rig.sender.count == 0)
    }

    @Test func stoppingTheReporterReportsAStopAndThenIgnoresTheEngine() async {
        let rig = Rig()
        rig.engine.play(rig.tracks)
        _ = await waitForReports(rig.sender, count: 1)

        rig.reporter.stop()
        let reports = await waitForReports(rig.sender, count: 2)
        guard case .stopped = reports.last else { Issue.record("expected a stop"); return }

        rig.engine.next()
        await quiet()
        #expect(await rig.sender.count == 2)
    }

    @Test func ordinaryProgressTicksDoNotCauseReports() async {
        let rig = Rig()
        rig.engine.play(rig.tracks)
        _ = await waitForReports(rig.sender, count: 1)
        for second in 1...20 { rig.backend.emit(.timeChanged(elapsed: Double(second) / 2, duration: 200)) }
        await quiet()
        #expect(await rig.sender.count == 1)
    }
}

@MainActor @Suite struct PlayerEngineSessionIDTests {
    private func make() -> (PlayerEngine, FakeBackend) {
        let backend = FakeBackend()
        return (PlayerEngine(backend: backend) { URL(string: "https://music.test/\($0.id)") }, backend)
    }
    private let abc = [testTrack("a"), testTrack("b"), testTrack("c")]

    @Test func eachStartedTrackGetsItsOwnSessionAndPauseSeekResumeKeepIt() async {
        let (engine, backend) = make()
        #expect(engine.playSessionID == nil)
        engine.play(abc)
        let first = engine.playSessionID
        #expect(first != nil)

        engine.pause()
        await engine.seek(to: 30)
        engine.play()
        #expect(engine.playSessionID == first)

        engine.next()
        #expect(engine.playSessionID != first)
        let second = engine.playSessionID
        backend.emit(.advancedToNext)
        #expect(engine.playSessionID != second)
    }

    @Test func theSessionEndsWhenNothingPlaysAndReplayStartsANewOne() {
        let (engine, backend) = make()
        engine.play(abc, startingAt: 2)
        let first = engine.playSessionID
        backend.emit(.finishedQueue)
        #expect(engine.playSessionID == nil)

        engine.play()
        #expect(engine.playSessionID != nil)
        #expect(engine.playSessionID != first)

        engine.stop()
        #expect(engine.playSessionID == nil)
    }
}

@Suite struct PlayMethodTests {
    private func track(container: String?) -> Track {
        Track(id: "x", title: "x", artistName: "a", artists: [], albumArtistName: nil, album: nil, trackNumber: nil, discNumber: nil,
              duration: 1, year: nil, genres: [], container: container, isFavorite: false, playCount: 0, image: nil)
    }

    @Test func anUntouchedFileInASupportedFormatIsDirectPlay() {
        #expect(StreamURLBuilder.playMethod(for: track(container: "flac"), quality: .original) == .directPlay)
        #expect(StreamURLBuilder.playMethod(for: track(container: "MP3"), quality: .original) == .directPlay)
    }

    @Test func aCappedBitrateAnUnsupportedOrUnknownFormatIsATranscode() {
        #expect(StreamURLBuilder.playMethod(for: track(container: "flac"), quality: .kbps128) == .transcode)
        #expect(StreamURLBuilder.playMethod(for: track(container: "opus"), quality: .original) == .transcode)
        #expect(StreamURLBuilder.playMethod(for: track(container: nil), quality: .original) == .transcode)
    }

    @Test func ticksAreHundredNanosecondUnits() {
        #expect(PlaybackReportInfo.ticks(fromSeconds: 1) == 10_000_000)
        #expect(PlaybackReportInfo.ticks(fromSeconds: 12.5) == 125_000_000)
        #expect(PlaybackReportInfo.ticks(fromSeconds: -3) == 0)
        #expect(PlaybackReportInfo.ticks(fromSeconds: .nan) == 0)
    }
}

@Suite struct PlaybackReportClientTests {
    private let session = UserSession(serverURL: URL(string: "https://rep-ok.test/jellyfin")!, serverID: "s", userID: "u1", userName: "lucas", accessToken: "tok")
    private let client = ClientInfo(deviceName: "Test", deviceId: "dev-1", version: "1")
    private let sample = PlaybackReportInfo(itemID: "item-1", playSessionID: "sess-1", positionTicks: 123_000_000, isPaused: true,
                                            playMethod: .transcode, repeatMode: .all, isShuffled: true)

    private func clientFor(_ host: String) -> PlaybackReportClient {
        let session = UserSession(serverURL: URL(string: "https://\(host)/jellyfin")!, serverID: "s", userID: "u1", userName: "lucas", accessToken: "tok")
        return PlaybackReportClient(session: session, client: client, urlSession: MockURLProtocol.makeSession())
    }
    private func json(_ entry: FullRequestRecorder.Entry) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: entry.body) as? [String: Any])
    }

    @Test func aStartPostsTheSessionBodyTheServerExpects() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "rep-start.test") { request in recorder.record(request); return (httpResponse(request.url, status: 204), Data()) }

        try await clientFor("rep-start.test").send(.started(sample))

        let sent = try #require(recorder.recorded.first)
        #expect(sent.method == "POST")
        #expect(sent.url?.absoluteString == "https://rep-start.test/jellyfin/Sessions/Playing")
        #expect(sent.headers["Authorization"] == client.authorizationHeader(token: "tok"))
        #expect(sent.headers["Content-Type"] == "application/json")
        let body = try json(sent)
        #expect(body["ItemId"] as? String == "item-1")
        #expect(body["MediaSourceId"] as? String == "item-1")
        #expect(body["PlaySessionId"] as? String == "sess-1")
        #expect(body["PositionTicks"] as? Int == 123_000_000)
        #expect(body["IsPaused"] as? Bool == true)
        #expect(body["CanSeek"] as? Bool == true)
        #expect(body["PlayMethod"] as? String == "Transcode")
        #expect(body["RepeatMode"] as? String == "RepeatAll")
        #expect(body["PlaybackOrder"] as? String == "Shuffle")
    }

    @Test func progressAndStopGoToTheirOwnEndpoints() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "rep-more.test") { request in recorder.record(request); return (httpResponse(request.url, status: 204), Data()) }
        let client = clientFor("rep-more.test")

        try await client.send(.progress(sample))
        try await client.send(.stopped(sample))

        let sent = recorder.recorded
        #expect(sent.map { $0.url?.path } == ["/jellyfin/Sessions/Playing/Progress", "/jellyfin/Sessions/Playing/Stopped"])
        let stop = try json(sent[1])
        #expect(stop["ItemId"] as? String == "item-1")
        #expect(stop["PlaySessionId"] as? String == "sess-1")
        #expect(stop["PositionTicks"] as? Int == 123_000_000)
        #expect(stop["IsPaused"] == nil, "a stop report has no paused flag")
    }

    @Test func defaultOrderAndRepeatOffUseTheNeutralValues() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "rep-neutral.test") { request in recorder.record(request); return (httpResponse(request.url, status: 204), Data()) }
        let plain = PlaybackReportInfo(itemID: "i", playSessionID: "s", positionTicks: 0, isPaused: false, playMethod: .directPlay,
                                       repeatMode: .off, isShuffled: false)

        try await clientFor("rep-neutral.test").send(.started(plain))

        let body = try json(try #require(recorder.recorded.first))
        #expect(body["PlayMethod"] as? String == "DirectPlay")
        #expect(body["RepeatMode"] as? String == "RepeatNone")
        #expect(body["PlaybackOrder"] as? String == "Default")
        #expect(body["IsPaused"] as? Bool == false)
    }

    @Test func serverFailuresAreThrown() async {
        MockURLProtocol.register(host: "rep-401.test") { request in (httpResponse(request.url, status: 401), Data()) }
        MockURLProtocol.register(host: "rep-500.test") { request in (httpResponse(request.url, status: 500), Data()) }
        MockURLProtocol.register(host: "rep-down.test") { _ in throw URLError(.notConnectedToInternet) }

        await #expect(throws: LibraryError.unauthorized) { try await clientFor("rep-401.test").send(.started(sample)) }
        await #expect(throws: LibraryError.httpStatus(500)) { try await clientFor("rep-500.test").send(.progress(sample)) }
        await #expect(throws: LibraryError.unreachable(.notConnectedToInternet)) { try await clientFor("rep-down.test").send(.stopped(sample)) }
    }
}
