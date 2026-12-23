import Foundation
import Observation

public enum SleepTimerPreset: String, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case minutes5
    case minutes15
    case minutes30
    case minutes45
    case minutes60
    case endOfTrack

    public var id: String { rawValue }

    public var duration: TimeInterval? {
        switch self {
        case .minutes5: 300
        case .minutes15: 900
        case .minutes30: 1800
        case .minutes45: 2700
        case .minutes60: 3600
        case .endOfTrack: nil
        }
    }
}

public enum SleepTimerMode: Equatable, Sendable {
    case off
    case countdown(endDate: Date)
    case endOfTrack
}

@MainActor @Observable
public final class SleepTimer {
    public private(set) var mode: SleepTimerMode = .off
    public var isActive: Bool { mode != .off }

    @ObservationIgnored private let engine: PlayerEngine
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    public init(engine: PlayerEngine,
                now: @escaping @MainActor () -> Date = Date.init,
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.engine = engine
        self.now = now
        self.sleep = sleep
    }

    deinit {
        task?.cancel()
    }

    public func remainingSeconds(at date: Date = Date()) -> TimeInterval? {
        guard case .countdown(let endDate) = mode else { return nil }
        return max(endDate.timeIntervalSince(date), 0)
    }

    public func start(_ preset: SleepTimerPreset) {
        resetTask()
        generation += 1
        let expectedGeneration = generation
        if let duration = preset.duration {
            startCountdown(seconds: duration, generation: expectedGeneration)
        } else {
            startEndOfTrack(generation: expectedGeneration)
        }
    }

    public func cancel() {
        resetTask()
        generation += 1
        mode = .off
    }

    private func resetTask() {
        task?.cancel()
        task = nil
    }

    private func startCountdown(seconds: TimeInterval, generation expectedGeneration: Int) {
        mode = .countdown(endDate: now().addingTimeInterval(seconds))
        task = Task { @MainActor [weak self] in
            guard let sleep = self?.sleep else { return }
            do {
                try await sleep(.seconds(seconds))
            } catch {
                return
            }
            guard let self, !Task.isCancelled, self.generation == expectedGeneration else { return }
            self.engine.pause()
            self.mode = .off
        }
    }

    private func startEndOfTrack(generation expectedGeneration: Int) {
        mode = .endOfTrack
        let targetSession = engine.playSessionID
        let targetEndRevision = engine.naturalEndRevision
        observeEndOfTrack(generation: expectedGeneration, targetSession: targetSession, targetEndRevision: targetEndRevision)
    }

    private func observeEndOfTrack(generation expectedGeneration: Int, targetSession: String?, targetEndRevision: Int) {
        guard generation == expectedGeneration, mode == .endOfTrack else { return }
        withObservationTracking {
            _ = engine.playSessionID
            _ = engine.naturalEndRevision
            _ = engine.currentTrack
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.handleEndOfTrackChange(generation: expectedGeneration, targetSession: targetSession, targetEndRevision: targetEndRevision)
            }
        }
    }

    private func handleEndOfTrackChange(generation expectedGeneration: Int, targetSession: String?, targetEndRevision: Int) {
        guard generation == expectedGeneration, mode == .endOfTrack else { return }
        if engine.currentTrack == nil || engine.naturalEndRevision != targetEndRevision {
            mode = .off
        } else if engine.playSessionID != targetSession {
            if targetSession != nil {
                engine.pause()
                mode = .off
            } else {
                observeEndOfTrack(generation: expectedGeneration, targetSession: engine.playSessionID, targetEndRevision: targetEndRevision)
            }
        } else {
            observeEndOfTrack(generation: expectedGeneration, targetSession: targetSession, targetEndRevision: targetEndRevision)
        }
    }
}
