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
    @ObservationIgnored private var pendingFavorites: [(item: HomeFavorite, wanted: Bool)] = []

    public init(store: HomeSnapshotStore, now: @escaping @MainActor () -> Date = Date.init, load: @escaping Load) {
        self.store = store
        self.now = now
        self.load = load
        if var loaded = store.load() {
            loaded.recentlyPlayed = LibraryClient.latestTrackPerAlbum(loaded.recentlyPlayed, limit: max(loaded.recentlyPlayed.count, 12))
            snapshot = loaded
        } else {
            snapshot = nil
        }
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
        pendingFavorites = []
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
        pendingFavorites = []
        store.clear()
    }

    /// Call only after the server accepts a mutation. A warm Home shelf must update without a manual refresh.
    public func recordFavorite(_ item: HomeFavorite, isFavorite: Bool) {
        guard isActive else { return }
        if task != nil {
            pendingFavorites.removeAll { $0.item.id == item.id }
            pendingFavorites.append((item, isFavorite))
        }
        guard var value = snapshot else { return }
        Self.updateFavorite(&value, item: item, wanted: isFavorite)
        snapshot = value; store.save(value)
    }

    @discardableResult public func recordFavorite(id: String, isFavorite: Bool) -> Bool {
        guard let value = snapshot else { return false }
        let candidates = value.favorites + value.recentlyPlayed.map(HomeFavorite.track)
            + (value.recentlyAdded + value.randomAlbums).map(HomeFavorite.album)
            + (value.artists + value.mixes).map(HomeFavorite.artist)
        guard let item = candidates.first(where: { $0.entry.rawID == id }) else { return false }
        recordFavorite(item, isFavorite: isFavorite)
        return true
    }

    private static func updateFavorite(_ snapshot: inout HomeSnapshot, item: HomeFavorite, wanted: Bool) {
        let index = snapshot.favorites.firstIndex { $0.id == item.id } ?? 0
        snapshot.favorites.removeAll { $0.id == item.id }
        if wanted { snapshot.favorites.insert(item.settingFavorite(true), at: min(index, snapshot.favorites.count)) }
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
        for change in pendingFavorites { Self.updateFavorite(&value, item: change.item, wanted: change.wanted) }
        pendingFavorites = []
        snapshot = value
        store.save(value)
    }
}
