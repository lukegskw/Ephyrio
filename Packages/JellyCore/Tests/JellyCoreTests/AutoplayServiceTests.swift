import Foundation
import Testing
@testable import JellyCore

@MainActor
private func autoplayEventually(_ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    while !condition(), ContinuousClock.now < deadline {
        await Task.yield()
    }
    return condition()
}

private func autoplayTrack(_ id: String, duration: TimeInterval = 200) -> Track {
    Track(id: id, title: "Song \(id)", artistName: "Artist", duration: duration)
}

private func autoplayURL(_ id: String) -> URL {
    URL(string: "https://music.test/\(id)")!
}

@MainActor @Observable
private final class ObservableFlag {
    var value: Bool
    init(_ value: Bool) { self.value = value }
}

@MainActor @Suite struct AutoplayServiceTests {
    private func makeEngine() -> (PlayerEngine, FakeBackend) {
        let backend = FakeBackend()
        let engine = PlayerEngine(backend: backend) { autoplayURL($0.id) }
        return (engine, backend)
    }

    @Test func singleTrackStartsAutoplayAndPreloadsNextTrack() async {
        let (engine, backend) = makeEngine()
        var seededWith: [String] = []
        let service = AutoplayService(engine: engine, isEnabled: { true }) { seed in
            seededWith.append(seed.id)
            return [seed, autoplayTrack("rec-1"), autoplayTrack("rec-2")]
        }
        defer { service.stop() }

        engine.play([autoplayTrack("seed")])
        #expect(await autoplayEventually { engine.queue.map(\.id) == ["seed", "rec-1", "rec-2"] })
        #expect(seededWith == ["seed"])
        #expect(backend.nextSets.last == autoplayURL("rec-1"))
    }

    @Test func multiTrackQueueTriggersOnlyWhenReachingTheLastTrack() async {
        let (engine, _) = makeEngine()
        var fetchCount = 0
        let service = AutoplayService(engine: engine, isEnabled: { true }) { _ in
            fetchCount += 1
            return [autoplayTrack("rec-1")]
        }
        defer { service.stop() }

        engine.play([autoplayTrack("first"), autoplayTrack("last")])
        for _ in 0..<20 { await Task.yield() }
        #expect(fetchCount == 0 && engine.queue.map(\.id) == ["first", "last"])

        engine.next()
        #expect(await autoplayEventually { engine.queue.map(\.id) == ["first", "last", "rec-1"] })
        #expect(fetchCount == 1)
    }

    @Test func disabledAutoplaySuppressesFetchAndTurningItOnPopulatesCurrentLastTrack() async {
        let (engine, _) = makeEngine()
        let model = StreamingSettingsModel(store: InMemoryStreamingSettings())
        model.setAutoplay(false)
        var fetchCount = 0
        let service = AutoplayService(engine: engine, isEnabled: { model.autoplay }) { _ in
            fetchCount += 1
            return [autoplayTrack("rec-1")]
        }
        defer { service.stop() }

        engine.play([autoplayTrack("seed")])
        for _ in 0..<20 { await Task.yield() }
        #expect(fetchCount == 0 && engine.queue.map(\.id) == ["seed"])

        model.setAutoplay(true)
        #expect(await autoplayEventually { engine.queue.map(\.id) == ["seed", "rec-1"] })
        #expect(fetchCount == 1)
    }

    @Test func repeatModesPreventAutoplayUntilReturnedToOff() async {
        let (engine, _) = makeEngine()
        var fetchCount = 0
        let service = AutoplayService(engine: engine, isEnabled: { true }) { _ in
            fetchCount += 1
            return [autoplayTrack("rec-1")]
        }
        defer { service.stop() }

        engine.setRepeat(.one)
        engine.play([autoplayTrack("seed")])
        for _ in 0..<20 { await Task.yield() }
        #expect(fetchCount == 0)

        engine.setRepeat(.all)
        for _ in 0..<20 { await Task.yield() }
        #expect(fetchCount == 0)

        engine.setRepeat(.off)
        #expect(await autoplayEventually { engine.queue.map(\.id) == ["seed", "rec-1"] })
        #expect(fetchCount == 1)
    }

    @Test func restoredPausedQueueNeverFetchesUntilPlayed() async {
        let (engine, _) = makeEngine()
        var fetchCount = 0
        let service = AutoplayService(engine: engine, isEnabled: { true }) { _ in
            fetchCount += 1
            return [autoplayTrack("rec-1")]
        }
        defer { service.stop() }

        var savedQueue = PlaybackQueue()
        savedQueue.replace(with: [autoplayTrack("restored")])
        await engine.restore(SavedPlayback(userID: "user", queue: savedQueue, position: 40))
        for _ in 0..<20 { await Task.yield() }
        #expect(fetchCount == 0 && !engine.isPlaying)

        engine.play()
        #expect(await autoplayEventually { engine.queue.map(\.id) == ["restored", "rec-1"] })
        #expect(fetchCount == 1)
    }

    @Test func naturalEndDuringInFlightFetchAdvancesIntoRecommendationsWhileUserPauseCancelsIt() async throws {
        let (engine, backend) = makeEngine()
        var pending: CheckedContinuation<[Track], Error>?
        let service = AutoplayService(engine: engine, isEnabled: { true }) { _ in
            try await withCheckedThrowingContinuation { pending = $0 }
        }
        defer { service.stop() }

        engine.play([autoplayTrack("seed")])
        #expect(await autoplayEventually { pending != nil })

        backend.emit(.finishedQueue)
        #expect(!engine.isPlaying && engine.endedNaturallyAtLastTrack)

        let cont = try #require(pending)
        pending = nil
        cont.resume(returning: [autoplayTrack("rec-1"), autoplayTrack("rec-2")])
        #expect(await autoplayEventually { engine.currentTrack?.id == "rec-1" && engine.isPlaying })
        #expect(engine.queue.map(\.id) == ["seed", "rec-1", "rec-2"])

        // Advance to rec-2, pause before fetch completes: result must not append or resume.
        engine.next()
        #expect(await autoplayEventually { pending != nil })
        engine.pause()
        let pausedCont = try #require(pending)
        pending = nil
        pausedCont.resume(returning: [autoplayTrack("rec-3")])
        for _ in 0..<20 { await Task.yield() }
        #expect(!engine.isPlaying && engine.queue.map(\.id) == ["seed", "rec-1", "rec-2"])
    }

    @Test func deletingAppendedTracksDoesNotReSeedSameItemButAdvancingDoes() async {
        let (engine, _) = makeEngine()
        var seeds: [String] = []
        let service = AutoplayService(engine: engine, isEnabled: { true }) { seed in
            seeds.append(seed.id)
            return seed.id == "seed" ? [autoplayTrack("rec-1"), autoplayTrack("rec-2")] : [autoplayTrack("rec-3")]
        }
        defer { service.stop() }

        engine.play([autoplayTrack("seed")])
        #expect(await autoplayEventually { engine.queue.map(\.id) == ["seed", "rec-1", "rec-2"] })

        engine.removeFromQueue(at: 2)
        engine.removeFromQueue(at: 1)
        for _ in 0..<20 { await Task.yield() }
        #expect(engine.queue.map(\.id) == ["seed"] && seeds == ["seed"])

        engine.play([autoplayTrack("other")])
        #expect(await autoplayEventually { engine.queue.map(\.id) == ["other", "rec-3"] })
        #expect(seeds == ["seed", "other"])
    }

    @Test func offlineSkipsWithoutBurningSeedAndFetchesOnceOnline() async {
        let (engine, _) = makeEngine()
        let online = ObservableFlag(false)
        var fetchCount = 0
        let service = AutoplayService(engine: engine, isEnabled: { true }, canFetch: { online.value }) { _ in
            fetchCount += 1
            return [autoplayTrack("rec-1")]
        }
        defer { service.stop() }

        engine.play([autoplayTrack("seed")])
        for _ in 0..<20 { await Task.yield() }
        #expect(fetchCount == 0)

        online.value = true
        #expect(await autoplayEventually { engine.queue.map(\.id) == ["seed", "rec-1"] })
        #expect(fetchCount == 1)
    }

    @Test func deduplicatesRecentQueueTracksAndFallsBackForTinyLibraries() {
        let seed = autoplayTrack("seed")
        let recent = [autoplayTrack("old-1"), autoplayTrack("old-2"), seed]
        let fetched = [seed, autoplayTrack("old-1"), autoplayTrack("fresh-1"), autoplayTrack("fresh-1"), autoplayTrack("fresh-2")]
        let filtered = AutoplayService.filterRecommendations(fetched, existingQueue: recent, seed: seed)
        #expect(filtered.map(\.id) == ["fresh-1", "fresh-2"])

        let tinyFetched = [seed, autoplayTrack("old-1"), autoplayTrack("old-1")]
        let fallback = AutoplayService.filterRecommendations(tinyFetched, existingQueue: recent, seed: seed)
        #expect(fallback.map(\.id) == ["old-1"])
    }

    @Test func serverErrorAndEmptyMixFailSilentlyWithoutRetryingInALoop() async {
        let (engine, _) = makeEngine()
        var fetchCount = 0
        let service = AutoplayService(engine: engine, isEnabled: { true }) { _ in
            fetchCount += 1
            throw URLError(.badServerResponse)
        }
        defer { service.stop() }

        engine.play([autoplayTrack("seed")])
        #expect(await autoplayEventually { fetchCount == 1 })
        for _ in 0..<20 { await Task.yield() }
        #expect(fetchCount == 1 && engine.queue.map(\.id) == ["seed"] && engine.error == nil)

        var emptyCount = 0
        let (engine2, _) = makeEngine()
        let service2 = AutoplayService(engine: engine2, isEnabled: { true }) { _ in
            emptyCount += 1
            return [autoplayTrack("seed-2")]
        }
        defer { service2.stop() }

        engine2.play([autoplayTrack("seed-2")])
        #expect(await autoplayEventually { emptyCount == 1 })
        for _ in 0..<20 { await Task.yield() }
        #expect(emptyCount == 1 && engine2.queue.map(\.id) == ["seed-2"])
    }
}
