import Foundation
import Testing
@testable import JellyCore

private actor DownloadBackoffGate {
    var pending: CheckedContinuation<Void, Never>?
    var waiting: Bool { pending != nil }
    func wait() async { await withCheckedContinuation { pending = $0 } }
    func finish() { pending?.resume(); pending = nil }
}
private actor RetryDelays {
    var values: [Duration] = []
    func append(_ value: Duration) { values.append(value) }
}
private final class StatusScript: @unchecked Sendable {
    private let lock = NSLock()
    private var statuses: [Int]
    private var count = 0
    init(_ statuses: [Int]) { self.statuses = statuses }
    func next() -> Int { lock.withLock { let value = statuses[min(count, statuses.count - 1)]; count += 1; return value } }
    var calls: Int { lock.withLock { count } }
}
private actor RetryReportSender: PlaybackReportSending {
    var attempts: [PlaybackReport] = []
    var failures: Int
    init(failures: Int) { self.failures = failures }
    func send(_ report: PlaybackReport) throws {
        attempts.append(report)
        if failures > 0 { failures -= 1; throw LibraryError.httpStatus(503) }
    }
}
private actor HeldReportSender: PlaybackReportSending {
    var gate: CheckedContinuation<Void, Never>?
    private var released = false
    var waiting: Bool { gate != nil }
    func send(_ report: PlaybackReport) async {
        if !released { await withCheckedContinuation { gate = $0 } }
    }
    func finish() { released = true; gate?.resume(); gate = nil }
}
@MainActor @Suite struct ResilienceTests {
    private func requester(_ host: String, script: StatusScript, retry: RetryPolicy, retryAfter: String? = nil) -> AuthenticatedRequester {
        MockURLProtocol.register(host: host) { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: script.next(), httpVersion: nil,
                                           headerFields: retryAfter.map { ["Retry-After": $0] })!
            return (response, Data("{}".utf8))
        }
        return AuthenticatedRequester(session: UserSession(serverURL: URL(string: "https://\(host)")!, serverID: "s", userID: "u", userName: "Test", accessToken: "fixture"),
                                      client: ClientInfo(deviceName: "Test", deviceId: "test", version: "1"), urlSession: MockURLProtocol.makeSession(), retry: retry)
    }
    @Test func transientReadsBackOffButPlaylistWritesAndUnauthorizedReadsNeverRepeat() async throws {
        let delays = RetryDelays()
        let policy = RetryPolicy(delays: [.milliseconds(10), .milliseconds(40)], sleep: { await delays.append($0) })
        let script = StatusScript([503, 503, 200])
        let reader = requester("retry-read.invalid", script: script, retry: policy)
        _ = try await reader.send(reader.request(url: reader.session.serverURL, method: "GET"))
        #expect(script.calls == 3)
        #expect(await delays.values == [.milliseconds(10), .milliseconds(40)])
        let write = StatusScript([503, 200]); let writer = requester("retry-write.invalid", script: write, retry: policy)
        await #expect(throws: LibraryError.self) { try await writer.send(writer.request(url: writer.session.serverURL, method: "POST")) }
        #expect(write.calls == 1)
        let auth = StatusScript([401, 200]); let authorized = requester("retry-auth.invalid", script: auth, retry: policy)
        await #expect(throws: LibraryError.unauthorized) { try await authorized.send(authorized.request(url: authorized.session.serverURL, method: "GET")) }
        #expect(auth.calls == 1)
    }
    @Test func serverCooldownIsRespectedAndLongCooldownsDoNotRetryEarly() async throws {
        let delays = RetryDelays(); let policy = RetryPolicy(sleep: { await delays.append($0) })
        let script = StatusScript([429, 200]); let reader = requester("retry-cooldown.invalid", script: script, retry: policy, retryAfter: "2")
        _ = try await reader.send(reader.request(url: reader.session.serverURL, method: "GET"))
        #expect(await delays.values == [.seconds(2)])
        let long = StatusScript([429, 200]); let waiting = requester("retry-long.invalid", script: long, retry: policy, retryAfter: "120")
        await #expect(throws: LibraryError.self) { try await waiting.send(waiting.request(url: waiting.session.serverURL, method: "GET")) }
        #expect(long.calls == 1)
    }
    @Test func cancellationStopsBackoffBeforeAnotherRequest() async throws {
        let script = StatusScript([503, 200]); let reader = requester("retry-cancel.invalid", script: script, retry: RetryPolicy(sleep: { _ in throw CancellationError() }))
        await #expect(throws: CancellationError.self) { try await reader.send(reader.request(url: reader.session.serverURL, method: "GET")) }
        #expect(script.calls == 1)
        #expect(!RetryPolicy.isTransient(LibraryError.httpStatus(404)))
        #expect(!RetryPolicy.isTransient(URLError(.serverCertificateUntrusted)))
    }
    @Test func playbackReportRetriesPreserveStartBeforeProgress() async {
        let sender = RetryReportSender(failures: 2), backend = FakeBackend()
        let player = PlayerEngine(backend: backend) { _ in URL(string: "https://audio.invalid") }
        let reporter = PlaybackReporter(engine: player, retry: RetryPolicy(sleep: { _ in }), sender: { sender })
        player.play([Track(id: "a", title: "Song", artistName: "Artist")]); await reporter.flush()
        player.pause(); await reporter.flush()
        let attempts = await sender.attempts
        #expect(attempts.count == 4)
        if attempts.count == 4 {
            #expect(attempts[0] == attempts[1] && attempts[1] == attempts[2])
            guard case .started = attempts[0], case .progress = attempts[3] else { Issue.record("Reports reordered"); return }
        }
        reporter.stop()
    }
    @Test func aSlowReportCannotHoldSignOutIndefinitelyAndLateBarrierIsSafe() async {
        let sender = HeldReportSender(), timeoutGate = DownloadBackoffGate(), delays = RetryDelays()
        let backend = FakeBackend()
        let player = PlayerEngine(backend: backend) { _ in URL(string: "https://audio.invalid") }
        let reporter = PlaybackReporter(engine: player, deadlineSleep: { duration in
            await delays.append(duration); await timeoutGate.wait()
        }, sender: { sender })
        player.play([Track(id: "a", title: "Song", artistName: "Artist")])
        var completed = false
        let flush = Task { await reporter.flush(timeout: .milliseconds(10)); completed = true }
        let deadline = ContinuousClock.now + .seconds(3)
        while ContinuousClock.now < deadline {
            let sending = await sender.waiting, sleeping = await timeoutGate.waiting
            if sending && sleeping { break }
            await Task.yield()
        }
        #expect(await sender.waiting)
        #expect(await delays.values == [.milliseconds(10)])
        #expect(!completed)
        await timeoutGate.finish()
        while !completed, ContinuousClock.now < deadline { await Task.yield() }
        #expect(completed, "The timeout must release sign-out while the network report is still held")
        #expect(await sender.waiting)
        await sender.finish(); await flush.value; await reporter.flush(); reporter.stop()
    }
    @Test func noticesKeepCredentialsOutOfMessagesAndExposeOneExplicitRetry() async {
        let center = NoticeCenter(); var retries = 0
        center.report(PlayerError.playbackFailed("https://audio.invalid/?ApiKey=secret"), id: "player") { retries += 1 }
        #expect(center.notice?.message.contains("secret") == false && center.notice?.canRetry == true)
        center.report(CancellationError(), id: "cancelled")
        #expect(center.notice?.id == "player")
        await center.retry(); await center.retry()
        #expect(retries == 1 && center.notice == nil)
    }
    @Test func queuedReportsFromAnOldAccountDoNotMakeANetworkRequest() async throws {
        let script = StatusScript([200]); let reader = requester("old-report.invalid", script: script, retry: .none)
        let client = PlaybackReportClient(session: reader.session, client: reader.client, urlSession: reader.urlSession, isCurrent: { _ in false })
        let info = PlaybackReportInfo(itemID: "song", playSessionID: "session", positionTicks: 0, isPaused: false, playMethod: .directPlay, repeatMode: .off, isShuffled: false)
        await #expect(throws: CancellationError.self) { try await client.send(.started(info)) }
        #expect(script.calls == 0)
    }
    @Test func aSkippedBrokenTrackStillProducesAUserVisibleFailureEvent() {
        let backend = FakeBackend(); let player = PlayerEngine(backend: backend) { _ in URL(string: "https://audio.invalid") }
        player.play([Track(id: "broken", title: "Broken", artistName: "Artist"), Track(id: "good", title: "Good", artistName: "Artist")])
        backend.emit(.itemFailed("private error details"))
        #expect(player.currentTrack?.id == "good" && player.error == nil)
        #expect(player.failureRevision == 1 && player.lastFailure != nil)
    }
    @Test func backgroundCompletionWaitsUntilADeferredRetryHasBeenScheduledWithTheOS() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let transport = TestDownloadTransport(), gate = DownloadBackoffGate()
        let manager = DownloadManager(store: DownloadFileStore(root: root), transport: transport,
                                      retry: RetryPolicy(delays: [.seconds(1)], sleep: { _ in await gate.wait() }), validate: { _ in true })
        let session = UserSession(serverURL: URL(string: "https://audio.invalid")!, serverID: "s", userID: "u", userName: "Test", accessToken: "fixture")
        await manager.activate(session, client: ClientInfo(deviceName: "Test", deviceId: "test", version: "1"))
        manager.enqueue([Track(id: "a", title: "Song", artistName: "Artist")])
        var completions = 0
        manager.handleBackgroundEvents(identifier: BackgroundDownloadTransport.identifier) { completions += 1 }
        transport.emit(.failed(manager.records[0].attempt, unauthorized: false, retryable: true))
        transport.emit(.finishedBackgroundEvents)
        let deadline = ContinuousClock.now + .seconds(3)
        while !(await gate.waiting), ContinuousClock.now < deadline { await Task.yield() }
        #expect(await gate.waiting)
        // Drain already enqueued events without a fixed delay.
        await Task.yield()
        #expect(completions == 0)
        await gate.finish()
        while (transport.starts.count != 2 || completions != 1), ContinuousClock.now < deadline { await Task.yield() }
        #expect(transport.starts.count == 2 && completions == 1)
    }
    @Test func failedDownloadsRetryTwiceThenWaitForAnExplicitRetry() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let transport = TestDownloadTransport()
        let manager = DownloadManager(store: DownloadFileStore(root: root), transport: transport, retry: RetryPolicy(sleep: { _ in }), validate: { _ in true })
        let session = UserSession(serverURL: URL(string: "https://audio.invalid")!, serverID: "s", userID: "u", userName: "Test", accessToken: "fixture")
        await manager.activate(session, client: ClientInfo(deviceName: "Test", deviceId: "test", version: "1"))
        manager.enqueue([Track(id: "a", title: "Song", artistName: "Artist")])
        for count in 1...3 {
            transport.emit(.failed(manager.records[0].attempt, unauthorized: false, retryable: true))
            let deadline = ContinuousClock.now + .seconds(3)
            while (count < 3 ? transport.starts.count < count + 1 : manager.records[0].state != .failed), ContinuousClock.now < deadline { await Task.yield() }
            #expect(transport.starts.count == min(count + 1, 3))
        }
        #expect(manager.records[0].state == .failed)
        manager.retry(manager.records[0].id)
        #expect(transport.starts.count == 4)
    }
}
