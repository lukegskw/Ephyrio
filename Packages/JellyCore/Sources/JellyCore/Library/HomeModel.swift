import Foundation
import Observation

/// Shows cached metadata synchronously, then refreshes stale shelves without blocking the first frame.
/// One model per signed-in session. A tab disappearing does not cancel a refresh another view may need.
@MainActor @Observable
public final class HomeModel {
    public typealias Load = @MainActor () async throws -> HomeLoadResult
    public private(set) var snapshot: HomeSnapshot?
    public private(set) var isRefreshing = false
    public private(set) var failedSections: Set<HomeSection> = []

    @ObservationIgnored private let store: HomeSnapshotStore
    @ObservationIgnored private let load: Load
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var isActive = true

    public init(store: HomeSnapshotStore, now: @escaping @MainActor () -> Date = Date.init, load: @escaping Load) {
        self.store = store
        self.now = now
        self.load = load
        snapshot = store.load()
    }

    /// Five minutes of freshness avoids re-fetching every time Home is selected. Pull-to-refresh bypasses it.
    public func loadIfNeeded() async {
        if let snapshot {
            let age = now().timeIntervalSince(snapshot.fetchedAt)
            if age >= 0, age < 300 { return }
        }
        await refresh()
    }

    public func refresh() async {
        guard isActive else { return }
        if let task { await task.value; return }
        let currentGeneration = generation
        isRefreshing = true
        let request = Task { @MainActor [weak self, load] in
            do {
                let result = try await load()
                guard !Task.isCancelled, let self, generation == currentGeneration else { return }
                apply(result)
            } catch {
                guard !Task.isCancelled, let self, generation == currentGeneration else { return }
                failedSections = Set(HomeSection.allCases)
            }
        }
        task = request
        await request.value
        guard generation == currentGeneration else { return }
        task = nil
        isRefreshing = false
    }

    /// Logout/cache reset. An old completion cannot restore data after this or clear a newer refresh's state.
    public func clear() {
        generation += 1
        task?.cancel()
        task = nil
        snapshot = nil
        failedSections = []
        isRefreshing = false
        store.clear()
    }

    /// Settings > Clear cache: forget the saved feed and load a fresh one. Clearing alone left the Home screen on its
    /// loading spinner for good, because nothing asked for the data again.
    public func clearAndReload() async {
        clear()
        await refresh()
    }

    /// Ends a session permanently. A disappearing old view must not start another refresh during logout.
    public func invalidate() {
        isActive = false
        clear()
    }

    private func apply(_ result: HomeLoadResult) {
        failedSections = result.failedSections
        guard failedSections.count < HomeSection.allCases.count else { return }
        var value = result.snapshot
        if failedSections.contains(.recentlyPlayed) { value.recentlyPlayed = snapshot?.recentlyPlayed ?? [] }
        if failedSections.contains(.recentlyAdded) { value.recentlyAdded = snapshot?.recentlyAdded ?? [] }
        if failedSections.contains(.favorites) { value.favorites = snapshot?.favorites ?? [] }
        if failedSections.contains(.mixes) { value.mixes = snapshot?.mixes ?? [] }
        if failedSections.contains(.randomAlbums) { value.randomAlbums = snapshot?.randomAlbums ?? [] }
        // A partial response must not make an old failed shelf look fresh for another five minutes.
        value.fetchedAt = failedSections.isEmpty ? now() : (snapshot?.fetchedAt ?? .distantPast)
        snapshot = value
        store.save(value)
    }
}
