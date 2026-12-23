import Foundation
import Testing
@testable import JellyCore

@MainActor
private final class SleepGate {
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private(set) var durations: [Duration] = []
    private(set) var finished = 0

    var pending: Int { waiters.count }

    func sleep(_ duration: Duration) async throws {
        durations.append(duration)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            waiters.append(continuation)
        }
        finished += 1
    }

    func resumeNext() {
        guard !waiters.isEmpty else { return }
        waiters.removeFirst().resume()
    }

    func resumeAll() {
        let current = waiters
        waiters.removeAll()
        current.forEach { $0.resume() }
    }
}

@MainActor
private func sleepEventually(_ condition: @MainActor () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    while !condition(), ContinuousClock.now < deadline {
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}

private func sleepURL(_ id: String) -> URL {
    URL(string: "https://audio.test/\(id)")!
}

@MainActor @Suite struct SleepTimerTests {
    @Test func countdownPausesPlaybackWhenItExpiresAndResetsMode() async {
        let backend = FakeBackend()
        let engine = PlayerEngine(backend: backend) { sleepURL($0.id) }
        engine.play([testTrack("a"), testTrack("b")])
        let gate = SleepGate()
        let start = Date(timeIntervalSince1970: 10_000)
        let timer = SleepTimer(engine: engine, now: { start }, sleep: { try await gate.sleep($0) })

        timer.start(.minutes5)
        #expect(timer.isActive)
        #expect(timer.mode == .countdown(endDate: start.addingTimeInterval(300)))
        #expect(await sleepEventually { gate.pending == 1 })
        #expect(gate.durations == [.seconds(300)])

        gate.resumeNext()
        #expect(await sleepEventually { !timer.isActive })
        #expect(timer.mode == .off)
        #expect(backend.pauses == 1)
        #expect(!engine.isPlaying)
    }

    @Test func cancelPreventsPendingCountdownFromPausing() async {
        let backend = FakeBackend()
        let engine = PlayerEngine(backend: backend) { sleepURL($0.id) }
        engine.play([testTrack("a")])
        let gate = SleepGate()
        let timer = SleepTimer(engine: engine, sleep: { try await gate.sleep($0) })

        timer.start(.minutes15)
        #expect(await sleepEventually { gate.pending == 1 })
        timer.cancel()
        #expect(timer.mode == .off)
        #expect(!timer.isActive)

        gate.resumeAll()
        #expect(await sleepEventually { gate.finished == 1 })
        for _ in 0..<20 { await Task.yield() }
        #expect(backend.pauses == 0)
        #expect(engine.isPlaying)
    }

    @Test func startingAnotherPresetCancelsThePreviousTimer() async {
        let backend = FakeBackend()
        let engine = PlayerEngine(backend: backend) { sleepURL($0.id) }
        engine.play([testTrack("a")])
        let gate = SleepGate()
        let start = Date(timeIntervalSince1970: 20_000)
        let timer = SleepTimer(engine: engine, now: { start }, sleep: { try await gate.sleep($0) })

        timer.start(.minutes5)
        #expect(await sleepEventually { gate.pending == 1 })
        timer.start(.minutes15)
        #expect(timer.mode == .countdown(endDate: start.addingTimeInterval(900)))
        #expect(await sleepEventually { gate.pending == 2 })
        #expect(gate.durations == [.seconds(300), .seconds(900)])

        gate.resumeNext()
        #expect(await sleepEventually { gate.finished == 1 })
        for _ in 0..<20 { await Task.yield() }
        #expect(backend.pauses == 0)
        #expect(timer.mode == .countdown(endDate: start.addingTimeInterval(900)))

        gate.resumeNext()
        #expect(await sleepEventually { !timer.isActive })
        #expect(backend.pauses == 1)
    }

    @Test func endOfTrackPausesWhenTheCurrentTrackAdvances() async {
        let backend = FakeBackend()
        let engine = PlayerEngine(backend: backend) { sleepURL($0.id) }
        engine.play([testTrack("a"), testTrack("b")])
        let timer = SleepTimer(engine: engine)

        timer.start(.endOfTrack)
        #expect(timer.mode == .endOfTrack)
        #expect(timer.isActive)

        backend.emit(.advancedToNext)
        #expect(await sleepEventually { !timer.isActive })
        #expect(timer.mode == .off)
        #expect(engine.currentTrack?.id == "b")
        #expect(backend.pauses == 1)
        #expect(!engine.isPlaying)
    }

    @Test func endOfTrackClearsWhenTheQueueFinishes() async {
        let backend = FakeBackend()
        let engine = PlayerEngine(backend: backend) { sleepURL($0.id) }
        engine.play([testTrack("a")])
        let timer = SleepTimer(engine: engine)

        timer.start(.endOfTrack)
        backend.emit(.finishedQueue)
        #expect(await sleepEventually { !timer.isActive })
        #expect(timer.mode == .off)
        #expect(backend.pauses == 0)
    }

    @Test func endOfTrackClearsWhenPlaybackStops() async {
        let backend = FakeBackend()
        let engine = PlayerEngine(backend: backend) { sleepURL($0.id) }
        engine.play([testTrack("a")])
        let timer = SleepTimer(engine: engine)

        timer.start(.endOfTrack)
        engine.stop()
        #expect(await sleepEventually { !timer.isActive })
        #expect(timer.mode == .off)
        #expect(backend.pauses == 0)
    }

    @Test func remainingSecondsReflectsCountdownAndIsNilOtherwise() async {
        let backend = FakeBackend()
        let engine = PlayerEngine(backend: backend) { sleepURL($0.id) }
        let gate = SleepGate()
        let start = Date(timeIntervalSince1970: 30_000)
        let timer = SleepTimer(engine: engine, now: { start }, sleep: { try await gate.sleep($0) })

        #expect(timer.remainingSeconds(at: start) == nil)
        timer.start(.minutes30)
        #expect(timer.remainingSeconds(at: start) == 1800)
        #expect(timer.remainingSeconds(at: start.addingTimeInterval(600)) == 1200)
        #expect(timer.remainingSeconds(at: start.addingTimeInterval(1800)) == 0)
        #expect(timer.remainingSeconds(at: start.addingTimeInterval(2000)) == 0)

        #expect(await sleepEventually { gate.pending == 1 })
        timer.cancel()
        gate.resumeAll()
        #expect(await sleepEventually { gate.finished == 1 })
        timer.start(.endOfTrack)
        #expect(timer.remainingSeconds(at: start) == nil)
        timer.cancel()
    }
}
