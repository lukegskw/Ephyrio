import Foundation
import Observation

/// Watches `PlayerEngine` and keeps music playing after the last queued track ends (Spotify-style Autoplay),
/// fetching similar tracks once per last-track queue item when Autoplay is enabled and repeat is off.
@MainActor
public final class AutoplayService {
    private let engine: PlayerEngine
    private let isEnabled: @MainActor () -> Bool
    private let canFetch: @MainActor () -> Bool
    private let fetchMix: @MainActor (Track) async throws -> [Track]
    private var isObserving = true
    private var inFlight: Task<Void, Never>?
    private var inFlightItemID: UUID?
    private var lastSeededItemID: UUID?
    private var wasEnabled: Bool

    public init(
        engine: PlayerEngine,
        isEnabled: @escaping @MainActor () -> Bool,
        canFetch: @escaping @MainActor () -> Bool = { true },
        fetchMix: @escaping @MainActor (Track) async throws -> [Track]
    ) {
        self.engine = engine
        self.isEnabled = isEnabled
        self.canFetch = canFetch
        self.fetchMix = fetchMix
        self.wasEnabled = isEnabled()
        sync()
        observe()
    }

    /// Stops watching the engine and cancels any in-flight recommendation request.
    public func stop() {
        isObserving = false
        cancelInFlight()
    }

    private func cancelInFlight() {
        inFlight?.cancel()
        inFlight = nil
        inFlightItemID = nil
    }

    private func observe() {
        guard isObserving else { return }
        withObservationTracking {
            _ = engine.queueState
            _ = engine.isPlaying
            _ = engine.playSessionID
            _ = engine.naturalEndRevision
            _ = engine.endedNaturallyAtLastTrack
            _ = isEnabled()
            _ = canFetch()
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.isObserving else { return }
                self.sync()
                self.observe()
            }
        }
    }

    private func sync() {
        guard isObserving else { return }
        let enabled = isEnabled()
        if enabled && !wasEnabled {
            lastSeededItemID = nil
        }
        wasEnabled = enabled

        guard enabled else {
            cancelInFlight()
            return
        }
        guard !engine.queueState.isEmpty else {
            lastSeededItemID = nil
            cancelInFlight()
            return
        }
        guard canFetch() else {
            cancelInFlight()
            return
        }
        guard engine.isPlaying else {
            // Keep an in-flight request alive only if the track just finished naturally while waiting for the mix.
            if !(engine.queueState.current?.id == inFlightItemID && engine.endedNaturallyAtLastTrack) {
                cancelInFlight()
            }
            return
        }
        guard let currentItem = engine.queueState.current,
              engine.queueState.indexAfterCurrent(automatic: true) == nil else {
            cancelInFlight()
            return
        }
        guard lastSeededItemID != currentItem.id, inFlightItemID != currentItem.id else { return }

        cancelInFlight()
        let seedItemID = currentItem.id
        let seedTrack = currentItem.track
        let seedEndRevision = engine.naturalEndRevision
        inFlightItemID = seedItemID

        inFlight = Task { @MainActor [weak self] in
            defer {
                if self?.inFlightItemID == seedItemID {
                    self?.inFlightItemID = nil
                    self?.inFlight = nil
                }
            }
            let fetched: [Track]
            do {
                fetched = try await self?.fetchMix(seedTrack) ?? []
            } catch is CancellationError {
                return
            } catch {
                // Silent failure; mark this queue entry seeded so transient server errors do not loop.
                if let self, self.isObserving, self.canFetch(), self.engine.queueState.current?.id == seedItemID {
                    self.lastSeededItemID = seedItemID
                }
                return
            }
            guard !Task.isCancelled, let self, self.isObserving, self.isEnabled(), self.canFetch() else { return }
            guard self.engine.queueState.current?.id == seedItemID,
                  self.engine.queueState.indexAfterCurrent(automatic: true) == nil else { return }

            let stillPlaying = self.engine.isPlaying
            let finishedNaturallyJustNow = !stillPlaying && self.engine.endedNaturallyAtLastTrack
                && self.engine.naturalEndRevision != seedEndRevision
            guard stillPlaying || finishedNaturallyJustNow else { return }

            self.lastSeededItemID = seedItemID
            let candidates = Self.filterRecommendations(fetched, existingQueue: self.engine.queue, seed: seedTrack)
            guard !candidates.isEmpty else { return }

            self.engine.addToQueue(candidates)
            if finishedNaturallyJustNow {
                self.engine.next()
            }
        }
    }

    static func filterRecommendations(_ fetched: [Track], existingQueue: [Track], seed: Track) -> [Track] {
        var seen = Set<String>()
        var uniqueFetched: [Track] = []
        for track in fetched where seen.insert(track.id).inserted {
            uniqueFetched.append(track)
        }
        let recentIDs = Set(existingQueue.suffix(50).map(\.id)).union([seed.id])
        let fresh = uniqueFetched.filter { !recentIDs.contains($0.id) }
        return fresh.isEmpty ? uniqueFetched.filter { $0.id != seed.id } : fresh
    }
}
