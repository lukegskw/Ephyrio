import Foundation
import Observation

/// Tells the Jellyfin server what is playing, so the dashboard shows the session and the server counts plays:
/// a *start* report when a track begins, *progress* reports every 10 s and on pause, resume and seek, and a *stop*
/// report when the track ends or is left.
///
/// It only watches `PlayerEngine`; it never changes playback. Reports leave through one queue so a start can never
/// be overtaken by a later progress. Transient failures have bounded retries with backoff; after exhaustion the report is dropped. While no
/// one is signed in (`sender` returns nil) nothing is sent.
@MainActor
public final class PlaybackReporter {
    private enum Job: Sendable {
        case send(PlaybackReportSending, PlaybackReport)
        /// Resumed once every job queued before it has been delivered (see `flush()`).
        case barrier(FlushWaiter)
    }

    @MainActor private final class FlushWaiter {
        var continuation: CheckedContinuation<Void, Never>?
        var deadline: Task<Void, Never>?
        init(_ continuation: CheckedContinuation<Void, Never>) { self.continuation = continuation }
        func finish() { deadline?.cancel(); deadline = nil; let value = continuation; continuation = nil; value?.resume() }
    }

    private struct Active {
        let sessionID: String
        let track: Track
        /// The connection this track started on. Its later reports use it even if the user signs out meanwhile, so the
        /// server still hears that playback stopped.
        let sender: PlaybackReportSending?
        var epoch: Int
        var isPlaying: Bool
        /// The last position we reported, and when: the stop report extrapolates from here, because by the time the
        /// engine has moved to the next track its own `elapsed` is already reset.
        var position: TimeInterval
        var positionDate: Date
    }

    private let engine: PlayerEngine
    private let progressInterval: Duration
    private let deadlineSleep: @Sendable (Duration) async throws -> Void
    private let now: @MainActor () -> Date
    private let playMethod: @MainActor (Track) -> ReportedPlayMethod
    private let sender: @MainActor () -> PlaybackReportSending?
    private let queue: AsyncStream<Job>.Continuation
    private var delivery: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var active: Active?
    private var isObserving = true

    /// - Parameters:
    ///   - sender: the current server connection, or nil when signed out.
    ///   - playMethod: how the dashboard should label this track (see `StreamURLBuilder.playMethod`).
    ///   - now: the clock; replaceable in tests.
    public init(
        engine: PlayerEngine,
        progressInterval: Duration = .seconds(10),
        now: @escaping @MainActor () -> Date = { Date() },
        playMethod: @escaping @MainActor (Track) -> ReportedPlayMethod = { _ in .directPlay },
        retry: RetryPolicy = .standard,
        deadlineSleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        deliveryFailed: @escaping @MainActor (any PlaybackReportSending) -> Void = { _ in },
        sender: @escaping @MainActor () -> PlaybackReportSending?
    ) {
        self.engine = engine
        self.progressInterval = progressInterval
        self.deadlineSleep = deadlineSleep
        self.now = now
        self.playMethod = playMethod
        self.sender = sender

        let (stream, continuation) = AsyncStream.makeStream(of: Job.self)
        queue = continuation
        delivery = Task {
            for await job in stream {
                switch job {
                case .send(let sender, let report):
                    do { try await retry.run { try await sender.send(report) } }
                    catch is CancellationError {} catch { deliveryFailed(sender) }
                case .barrier(let waiter): waiter.finish()
                }
            }
        }
        sync()
        observe()
    }

    /// Waits until every report so far has been delivered (or has failed). Call it before something that would make
    /// the server reject them, such as signing out: the logout invalidates the token, so a "stopped" report still on
    /// its way would come back 401 and the play would not be counted.
    public func flush(timeout: Duration? = nil) async {
        sync()   // pick up what the engine just did (for example a stop) that the observer has not seen yet
        await withCheckedContinuation { continuation in
            let waiter = FlushWaiter(continuation)
            if let timeout {
                let sleep = deadlineSleep
                waiter.deadline = Task { try? await sleep(timeout); if !Task.isCancelled { waiter.finish() } }
            }
            if case .terminated = queue.yield(.barrier(waiter)) { waiter.finish() }
        }
    }

    /// Reports a stop for whatever is active and stops watching the engine.
    public func stop() {
        isObserving = false
        closeActive()
        queue.finish()
    }

    // MARK: Observing

    private func observe() {
        guard isObserving else { return }
        withObservationTracking {
            _ = engine.playSessionID
            _ = engine.isPlaying
            _ = engine.positionEpoch
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.isObserving else { return }
                self.sync()
                self.observe()
            }
        }
    }

    // MARK: Deciding what to report

    private func sync() {
        let sessionID = engine.playSessionID
        if sessionID != active?.sessionID {
            closeActive()
            if let sessionID, let track = engine.currentTrack { open(sessionID, track) }
            return
        }
        guard var current = active else { return }

        let playing = engine.isPlaying
        if engine.positionEpoch != current.epoch || playing != current.isPlaying {
            // A seek or restart within the track, or a pause or resume.
            current.epoch = engine.positionEpoch
            current.isPlaying = playing
            report(.progress, for: current, position: engine.elapsed, paused: !playing)
            remember(&current, position: engine.elapsed)
            active = current
        }
        updateTimer()
    }

    private func open(_ sessionID: String, _ track: Track) {
        var current = Active(sessionID: sessionID, track: track, sender: sender(), epoch: engine.positionEpoch,
                             isPlaying: engine.isPlaying, position: engine.elapsed, positionDate: now())
        report(.started, for: current, position: engine.elapsed, paused: !engine.isPlaying)
        remember(&current, position: engine.elapsed)
        active = current
        updateTimer()
    }

    private func closeActive() {
        timer?.cancel()
        timer = nil
        guard let current = active else { return }
        active = nil

        var position = current.position
        if current.isPlaying { position += now().timeIntervalSince(current.positionDate) }
        let length = current.track.duration
        if length > 0 {
            position = min(position, length)
            if length - position <= 3 { position = length }     // it played to the end, give or take the estimate
        }
        report(.stopped, for: current, position: position, paused: false)
    }

    private func remember(_ current: inout Active, position: TimeInterval) {
        current.position = position
        current.positionDate = now()
    }

    // MARK: Periodic progress

    private func updateTimer() {
        guard let current = active, current.isPlaying else {
            timer?.cancel()
            timer = nil
            return
        }
        guard timer == nil else { return }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: self?.progressInterval ?? .seconds(10))
                guard !Task.isCancelled, let self else { return }
                self.tick()
            }
        }
    }

    private func tick() {
        guard var current = active, current.isPlaying else { return }
        report(.progress, for: current, position: engine.elapsed, paused: false)
        remember(&current, position: engine.elapsed)
        active = current
    }

    // MARK: Sending

    private enum Kind { case started, progress, stopped }

    private func report(_ kind: Kind, for current: Active, position: TimeInterval, paused: Bool) {
        guard let sender = current.sender else { return }
        let track = current.track
        let info = PlaybackReportInfo(
            itemID: track.id,
            playSessionID: current.sessionID,
            positionTicks: PlaybackReportInfo.ticks(fromSeconds: position),
            isPaused: paused,
            playMethod: playMethod(track),
            repeatMode: engine.repeatMode,
            isShuffled: engine.isShuffled)
        let report: PlaybackReport = switch kind {
        case .started: .started(info)
        case .progress: .progress(info)
        case .stopped: .stopped(info)
        }
        queue.yield(.send(sender, report))
    }
}
