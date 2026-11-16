import Foundation
import Testing
@testable import JellyCore

private let homeNow = Date(timeIntervalSince1970: 1_800_000_000)
private func sampleHome(_ title: String = "Cached", date: Date = homeNow) -> HomeSnapshot {
    HomeSnapshot(recentlyPlayed: [Track(id: title, title: title, artistName: "Fictional Artist", duration: 200)],
                 recentlyAdded: [Album(id: title, title: title, artistName: "Fictional Artist")],
                 favorites: [.track(Track(id: "favorite", title: "Favorite", artistName: "Fictional Artist"))],
                 mixes: [Artist(id: title, name: title)],
                 randomAlbums: [Album(id: title, title: title, artistName: "Fictional Artist")], fetchedAt: date)
}

private final class MemoryHomeStore: HomeSnapshotStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: HomeSnapshot?
    private var writes = 0
    init(_ value: HomeSnapshot? = nil) { self.value = value }
    func load() -> HomeSnapshot? { lock.withLock { value } }
    func save(_ snapshot: HomeSnapshot) { lock.withLock { value = snapshot; writes += 1 } }
    func clear() { lock.withLock { value = nil } }
    var saveCount: Int { lock.withLock { writes } }
}

@MainActor private final class HomeGate {
    var calls = 0
    var pending: [CheckedContinuation<HomeLoadResult, Never>] = []
    func load() async -> HomeLoadResult {
        calls += 1
        // Unexpected duplicate refreshes must fail assertions, not strand a test forever.
        if calls > 2 { return HomeLoadResult(snapshot: sampleHome("Unexpected")) }
        return await withCheckedContinuation { pending.append($0) }
    }
    func finish(_ index: Int, _ result: HomeLoadResult) { pending[index].resume(returning: result) }
}

@MainActor private func eventually(_ predicate: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    // A yield-only loop can immediately reacquire the main actor and starve the refresh/timer it awaits.
    while !predicate(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(15)) }
    return predicate()
}

@Suite @MainActor struct HomeModelTests {
    @Test func acceptedFavoritesUpdateTheWarmShelfAndPersistWithoutARequest() {
        let store = MemoryHomeStore(sampleHome())
        let model = HomeModel(store: store, now: { homeNow }) { Issue.record("Unexpected request"); return HomeLoadResult(snapshot: HomeSnapshot()) }
        #expect(model.recordFavorite(id: "favorite", isFavorite: false))
        #expect(model.snapshot?.favorites.isEmpty == true && store.load()?.favorites.isEmpty == true)
        let album = Album(id: "new", title: "New favorite", artistName: "Artist", image: ImageRef(itemID: "new"))
        model.recordFavorite(.album(album), isFavorite: true)
        #expect(model.snapshot?.favorites == [.album(Album(id: "new", title: "New favorite", artistName: "Artist", isFavorite: true, image: ImageRef(itemID: "new")))])
        #expect(store.load() == model.snapshot)
        model.invalidate(); model.recordFavorite(.album(album), isFavorite: true)
        #expect(model.snapshot == nil)
    }

    @Test func anOlderRefreshCannotUndoFavoritesButTheNextRefreshAcceptsExternalChanges() async throws {
        let gate = HomeGate(), store = MemoryHomeStore(sampleHome())
        let model = HomeModel(store: store, now: { homeNow }) { await gate.load() }
        let refresh = Task { await model.refresh() }
        try #require(await eventually { gate.pending.count == 1 })
        _ = model.recordFavorite(id: "favorite", isFavorite: false)
        let artist = Artist(id: "new", name: "New artist")
        model.recordFavorite(.artist(artist), isFavorite: true)
        gate.finish(0, HomeLoadResult(snapshot: sampleHome("Old response"))); await refresh.value
        #expect(model.snapshot?.favorites == [.artist(Artist(id: "new", name: "New artist", isFavorite: true))])
        let next = Task { await model.refresh() }
        try #require(await eventually { gate.pending.count == 2 })
        gate.finish(1, HomeLoadResult(snapshot: HomeSnapshot(favorites: []))); await next.value
        #expect(model.snapshot?.favorites.isEmpty == true)
    }

    @Test func aWarmFileCacheIsAvailableSynchronouslyInUnderOneSecondWithoutANetworkRequest() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FileHomeSnapshotStore(fileURL: directory.appendingPathComponent("home.json"))
        let snapshot = sampleHome()
        store.save(snapshot)
        var calls = 0
        let start = ContinuousClock.now
        let model = HomeModel(store: store, now: { homeNow }) {
            calls += 1
            return HomeLoadResult(snapshot: sampleHome("Network"))
        }
        #expect(model.snapshot == snapshot, "the first frame must not await networking")
        await model.loadIfNeeded()
        #expect(calls == 0)
        #expect(ContinuousClock.now - start < .seconds(1))
    }

    @Test func aColdLoadIsSavedAndANewModelCanUseIt() async {
        let store = MemoryHomeStore()
        let model = HomeModel(store: store, now: { homeNow }) { HomeLoadResult(snapshot: sampleHome("Fresh")) }
        #expect(model.snapshot == nil)
        await model.loadIfNeeded()
        #expect(model.snapshot?.recentlyPlayed.first?.title == "Fresh")
        #expect(store.saveCount == 1 && !model.isRefreshing)
        var requests = 0
        let relaunched = HomeModel(store: store, now: { homeNow }) {
            requests += 1; return HomeLoadResult(snapshot: HomeSnapshot())
        }
        await relaunched.loadIfNeeded()
        #expect(relaunched.snapshot == model.snapshot && requests == 0)
    }

    @Test func clearingTheCacheLoadsAFreshFeedInsteadOfLeavingHomeEmpty() async {
        let store = MemoryHomeStore()
        var calls = 0
        let model = HomeModel(store: store, now: { homeNow }) {
            calls += 1
            return HomeLoadResult(snapshot: sampleHome("Load \(calls)"))
        }
        await model.loadIfNeeded()
        #expect(model.snapshot?.recentlyPlayed.first?.title == "Load 1")

        await model.clearAndReload()

        // Plain clear() would have left `snapshot` nil and nothing asking for data again: a spinner for ever.
        #expect(model.snapshot?.recentlyPlayed.first?.title == "Load 2", "a fresh feed replaces the cleared one")
        #expect(calls == 2 && !model.isRefreshing)
        #expect(store.saveCount >= 2, "the fresh feed is saved again")
    }

    @Test func freshnessExpiresAfterFiveMinutesAndManualRefreshBypassesIt() async {
        var now = homeNow
        var calls = 0
        let model = HomeModel(store: MemoryHomeStore(sampleHome()), now: { now }) {
            calls += 1; return HomeLoadResult(snapshot: sampleHome("Refreshed"))
        }
        now = homeNow.addingTimeInterval(299)
        await model.loadIfNeeded()
        #expect(calls == 0)
        now = homeNow.addingTimeInterval(300)
        await model.loadIfNeeded()
        #expect(calls == 1 && model.snapshot?.fetchedAt == now)
        await model.refresh()
        #expect(calls == 2)
    }

    @Test func aFutureTimestampDoesNotSuppressRefreshAfterAClockChange() async {
        var calls = 0
        let model = HomeModel(store: MemoryHomeStore(sampleHome(date: homeNow.addingTimeInterval(60))), now: { homeNow }) {
            calls += 1; return HomeLoadResult(snapshot: sampleHome())
        }
        await model.loadIfNeeded()
        #expect(calls == 1)
    }

    @Test func staleDataRemainsVisibleWhileTwoCallersShareOneRefresh() async throws {
        let cached = sampleHome(date: homeNow.addingTimeInterval(-600))
        let gate = HomeGate()
        let model = HomeModel(store: MemoryHomeStore(cached), now: { homeNow }, load: gate.load)
        let first = Task { await model.loadIfNeeded() }
        try #require(await eventually { gate.pending.count == 1 })
        #expect(model.snapshot == cached && model.isRefreshing)
        var joined = false
        let second = Task { joined = true; await model.refresh() }
        try #require(await eventually { joined })
        #expect(gate.calls == 1)
        for index in gate.pending.indices { gate.finish(index, HomeLoadResult(snapshot: sampleHome("Fresh"))) }
        await first.value
        await second.value
        #expect(model.snapshot?.recentlyPlayed.first?.title == "Fresh" && !model.isRefreshing)
    }

    @Test func aPartialRefreshKeepsFailedShelvesButAcceptsAnActuallyEmptyShelf() async {
        let old = sampleHome(date: homeNow.addingTimeInterval(-600))
        let store = MemoryHomeStore(old)
        let model = HomeModel(store: store, now: { homeNow }) {
            var fresh = sampleHome("Fresh")
            fresh.favorites = []
            return HomeLoadResult(snapshot: fresh, failedSections: [.recentlyAdded, .mixes])
        }
        await model.refresh()
        #expect(model.snapshot?.recentlyAdded == old.recentlyAdded)
        #expect(model.snapshot?.mixes == old.mixes)
        #expect(model.snapshot?.favorites.isEmpty == true, "successfully empty is not a fetch failure")
        #expect(model.snapshot?.recentlyPlayed.first?.title == "Fresh")
        #expect(model.snapshot?.fetchedAt == old.fetchedAt, "failed old shelves must remain stale")
        #expect(model.failedSections == [.recentlyAdded, .mixes])
        #expect(store.load() == model.snapshot)
    }

    @Test func completeFailureDoesNotOverwriteSavedMusicWithEmptyData() async {
        let original = sampleHome()
        let store = MemoryHomeStore(original)
        let model = HomeModel(store: store, now: { homeNow }) {
            HomeLoadResult(snapshot: HomeSnapshot(), failedSections: Set(HomeSection.allCases))
        }
        await model.refresh()
        #expect(model.snapshot == original && store.load() == original && store.saveCount == 0)
        #expect(model.failedSections == Set(HomeSection.allCases))
    }

    @Test func aColdFailureIsAnErrorRatherThanAnEmptyLibrary() async {
        let model = HomeModel(store: MemoryHomeStore()) { throw LibraryError.httpStatus(500) }
        await model.loadIfNeeded()
        #expect(model.snapshot == nil)
        #expect(model.failedSections == Set(HomeSection.allCases) && !model.isRefreshing)
    }

    @Test func anEndedSessionCannotStartAnotherRequestFromAnOldView() async {
        let store = MemoryHomeStore(sampleHome())
        var calls = 0
        let model = HomeModel(store: store) {
            calls += 1; return HomeLoadResult(snapshot: sampleHome())
        }
        model.invalidate()
        await model.loadIfNeeded()
        await model.refresh()
        #expect(calls == 0 && model.snapshot == nil && store.load() == nil)
    }

    @Test func logoutRejectsALateResultAndCannotClearTheNextRequestsLoadingState() async throws {
        let gate = HomeGate()
        let store = MemoryHomeStore(sampleHome())
        let model = HomeModel(store: store, now: { homeNow }, load: gate.load)
        let old = Task { await model.refresh() }
        try #require(await eventually { gate.pending.count == 1 })
        model.clear()
        #expect(model.snapshot == nil && store.load() == nil)
        let fresh = Task { await model.refresh() }
        try #require(await eventually { gate.pending.count == 2 })
        gate.finish(0, HomeLoadResult(snapshot: sampleHome("Old account")))
        await old.value
        #expect(model.snapshot == nil && store.load() == nil, "logout wins even if the transport ignores cancellation")
        #expect(model.isRefreshing, "the old completion must not mark the newer request finished")
        gate.finish(1, HomeLoadResult(snapshot: sampleHome("New account")))
        await fresh.value
        #expect(model.snapshot?.recentlyPlayed.first?.title == "New account" && !model.isRefreshing)
    }
}

@Suite struct HomeSnapshotStoreTests {
    @Test func serverAndAccountPartitionsAreStableAndDifferent() {
        let directory = URL(fileURLWithPath: "/private/fixture-cache")
        let a = FileHomeSnapshotStore.fileURL(serverURL: URL(string: "https://a.test/music")!, userID: "user", directory: directory)
        #expect(a == FileHomeSnapshotStore.fileURL(serverURL: URL(string: "https://a.test/music")!, userID: "user", directory: directory))
        #expect(a != FileHomeSnapshotStore.fileURL(serverURL: URL(string: "https://b.test/music")!, userID: "user", directory: directory))
        #expect(a != FileHomeSnapshotStore.fileURL(serverURL: URL(string: "https://a.test/music")!, userID: "other", directory: directory))
        #expect(!a.lastPathComponent.contains("user") && !a.lastPathComponent.contains("a.test"))
    }

    @Test func corruptedAndOtherVersionFilesAreIgnoredAndDeleted() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("home.json")
        let store = FileHomeSnapshotStore(fileURL: url)
        store.save(sampleHome())
        #expect(store.load() == sampleHome())
        var object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        object["version"] = 99
        try JSONSerialization.data(withJSONObject: object).write(to: url)
        #expect(store.load() == nil && !FileManager.default.fileExists(atPath: url.path))
        try Data("broken json".utf8).write(to: url)
        #expect(store.load() == nil && !FileManager.default.fileExists(atPath: url.path))
    }
}
