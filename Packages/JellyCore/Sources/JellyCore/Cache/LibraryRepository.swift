import Foundation
import CryptoKit

/// Domain metadata only. The raw client used by this actor never calls back into this repository.
public actor LibraryRepository {
    public typealias SyncLoader = @Sendable (LibraryKind, Int, Int, Date?) async throws -> LibrarySyncPage
    private let scope: String
    private let store: Task<LibraryCacheStore, any Error>
    private let connected: @Sendable () async -> Bool
    private let changed: @Sendable () async -> Void
    private let issue: @Sendable () async -> Void
    private var active = true
    private var generation = 0
    private var catalogRevision = 0
    private var refreshing = Set<String>()
    private var sortedCatalogs: [LibraryContent: [LibrarySyncEntry]] = [:]
    private var syncTask: Task<Void, any Error>?
    private let now: @Sendable () -> Date

    public init(scope: String, store: Task<LibraryCacheStore, any Error>? = nil,
                connected: @escaping @Sendable () async -> Bool = { true },
                now: @escaping @Sendable () -> Date = { Date() },
                changed: @escaping @Sendable () async -> Void = {}, issue: @escaping @Sendable () async -> Void = {}) {
        self.scope = scope
        self.store = store ?? Task.detached(priority: .utility) { try LibraryCacheStore.open() }
        self.connected = connected; self.changed = changed; self.issue = issue; self.now = now
    }
    public func deactivate() { active = false; syncTask?.cancel(); syncTask = nil }
    private func check() throws { try Task.checkCancellation(); guard active else { throw CancellationError() } }
    static func key<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        return SHA256.hash(data: try encoder.encode(value)).map { String(format: "%02x", $0) }.joined()
    }
    public func value<T: Codable & Sendable>(key: String, fetch: @escaping @Sendable () async throws -> T) async throws -> T {
        try check()
        let revision = generation
        let cache: LibraryCacheStore?
        do { cache = try await store.value } catch { cache = nil; await issue() }
        try check()
        if let saved = try? await cache?.read(scope: scope, key: key), let value = try? JSONDecoder().decode(T.self, from: saved.data) {
            if LibraryCachePolicy.refresh, await connected() {
                do {
                    let fresh = try await fetch(); try check()
                    guard generation == revision else { throw CancellationError() }
                    await save(fresh, key: key, cache: cache)
                    return fresh
                } catch {
                    try check()
                    guard generation == revision else { throw CancellationError() }
                    guard RetryPolicy.isTransient(error) else { throw error }
                    // Keep cached content usable after an unreachable server, but never hide rejected credentials.
                    return value
                }
            }
            if now().timeIntervalSince(saved.saved) > 300, await connected(), refreshing.insert(key).inserted {
                Task { await self.refresh(key: key, cache: cache, generation: revision, fetch: fetch) }
            }
            return value
        }
        guard await connected() else { throw LibraryError.unreachable(.notConnectedToInternet) }
        let value = try await fetch(); try check()
        guard generation == revision else { throw CancellationError() }
        await save(value, key: key, cache: cache)
        return value
    }
    private func save<T: Encodable & Sendable>(_ value: T, key: String, cache: LibraryCacheStore?) async {
        guard active, let cache else { return }
        do { try await cache.write(scope: scope, key: key, category: key.hasPrefix("page.") ? "page" : "query", data: JSONEncoder().encode(value), date: now()) }
        catch { await issue() }
    }
    private func refresh<T: Codable & Sendable>(key: String, cache: LibraryCacheStore?, generation revision: Int, fetch: @Sendable () async throws -> T) async {
        defer { refreshing.remove(key) }
        do { let value = try await fetch(); try check(); guard generation == revision else { return }; await save(value, key: key, cache: cache); await changed() }
        catch is CancellationError {} catch { /* Keep useful stale metadata; foreground Retry remains available. */ }
    }
    public func page(_ content: LibraryContent, start: Int, limit: Int, fetch: @escaping @Sendable () async throws -> LibraryPage) async throws -> LibraryPage {
        try check()
        let key = "page." + (try Self.key(content)) + ".\(start).\(limit)"
        // Favorites are account state that can change on another device, independently of metadata scans.
        if content.favoritesOnly || LibraryCachePolicy.refresh {
            do {
                return try await LibraryCachePolicy.$refresh.withValue(true) { try await value(key: key, fetch: fetch) }
            } catch {
                guard RetryPolicy.isTransient(error), let cached = try await catalogPage(content, start: start, limit: limit) else { throw error }
                return cached
            }
        }
        // Complete catalogs avoid a request for every page and support offline sorting/filtering.
        if let cached = try? await catalogPage(content, start: start, limit: limit) { return cached }
        return try await value(key: key, fetch: fetch)
    }
    public func catalogPage(_ content: LibraryContent, start: Int, limit: Int) async throws -> LibraryPage? {
        try check()
        let revision = catalogRevision
        if let rows = sortedCatalogs[content] {
            return LibraryPage(items: rows.dropFirst(max(0, start)).prefix(min(500, max(1, limit))).map { $0.entry }, startIndex: max(0, start), totalCount: rows.count)
        }
        let cache = try await store.value; try check()
        guard try await cache.stamp(scope: scope, kind: content.kind) != nil else { return nil }
        var rows = try await cache.values(scope: scope, category: "catalog." + content.kind.rawValue).map { try JSONDecoder().decode(LibrarySyncEntry.self, from: $0) }
        try check()
        if content.favoritesOnly { rows = rows.filter { $0.entry.isFavorite } }
        if let genreID = content.genreID {
            let genres = try await cache.values(scope: scope, category: "catalog.genres").map { try JSONDecoder().decode(LibrarySyncEntry.self, from: $0) }
            guard let genre = genres.first(where: { $0.entry.rawID == genreID })?.entry.name else { return nil }
            rows = rows.filter { $0.entry.genres.contains { LibraryClient.titleKey($0) == LibraryClient.titleKey(genre) } }
        }
        // Normalizing inside the comparator repeats Foundation folding O(n log n) times. Do it once per row,
        // off the main actor, so the first page of a large cached catalog does not wait on repeated collation.
        rows = rows.map { (value: $0, name: LibraryClient.titleKey($0.sortName), id: $0.entry.id) }.sorted { lhs, rhs in
            let left = lhs.value, right = rhs.value
            let nameOrder = lhs.name == rhs.name ? lhs.id < rhs.id : lhs.name < rhs.name
            let order: Bool
            switch content.sort.field {
            case .name: order = nameOrder
            case .dateAdded: order = left.created == right.created ? nameOrder : (left.created ?? .distantPast) < (right.created ?? .distantPast)
            case .year: order = left.entry.year == right.entry.year ? nameOrder : left.entry.year < right.entry.year
            case .playCount: order = left.entry.playCount == right.entry.playCount ? nameOrder : left.entry.playCount < right.entry.playCount
            case .duration: order = left.entry.seconds == right.entry.seconds ? nameOrder : left.entry.seconds < right.entry.seconds
            case .favorite: order = left.entry.isFavorite == right.entry.isFavorite ? nameOrder : !left.entry.isFavorite
            case .artist: order = left.entry.artistKey == right.entry.artistKey ? nameOrder : left.entry.artistKey < right.entry.artistKey
            case .album: order = left.entry.albumKey == right.entry.albumKey ? nameOrder : left.entry.albumKey < right.entry.albumKey
            }
            return content.sort.descending ? !order && lhs.id != rhs.id : order
        }.map(\.value)
        guard catalogRevision == revision else { throw CancellationError() }
        if sortedCatalogs.count >= 8 { sortedCatalogs.removeAll() }
        sortedCatalogs[content] = rows
        let start = max(0, start), count = min(500, max(1, limit))
        return LibraryPage(items: rows.dropFirst(start).prefix(count).map { $0.entry }, startIndex: start, totalCount: rows.count)
    }
    public func offset(_ content: LibraryContent, letter: Character) async throws -> Int? {
        guard content.supportsLetterIndex else { return nil }
        if letter == "#" { return 0 }
        guard let first = try await catalogPage(content, start: 0, limit: 1) else { return nil }
        var low = 0, high = first.totalCount
        while low < high {
            let middle = (low + high) / 2
            let page = try await catalogPage(content, start: middle, limit: 1)
            if let entry = page?.items.first ?? nil, LibraryClient.titleKey(entry.name) < String(letter).uppercased() { low = middle + 1 }
            else { high = middle }
        }
        return low
    }
    public func synchronize(full: Bool = false, load: @escaping SyncLoader) async throws {
        try check()
        if let syncTask { try await syncTask.value; return }
        let task = Task { try await self.runSync(full: full, load: load) }
        syncTask = task
        defer { syncTask = nil }
        try await task.value
    }
    private func runSync(full: Bool, load: SyncLoader) async throws {
        guard await connected() else { throw LibraryError.unreachable(.notConnectedToInternet) }
        let cache = try await store.value
        for kind in LibraryKind.allCases {
            try check()
            let previous = try await cache.stamp(scope: scope, kind: kind)
            let started = now()
            // Only /Items supports MinDateLastSaved; album artists and genres need complete scans.
            var complete = full || previous == nil || started.timeIntervalSince(previous!.fullDate) >= 86_400
                || previous!.incrementalUnsupported || kind == .artists || kind == .genres || kind == .playlists
            var unsupported = previous?.incrementalUnsupported ?? false
            var entries: [LibrarySyncEntry] = []
            var offset = 0
            var seen = Set<String>()
            while true {
                try check()
                let page: LibrarySyncPage
                do { page = try await load(kind, offset, 250, complete ? nil : previous!.date.addingTimeInterval(-5)) }
                catch LibraryError.httpStatus(let status) where !complete && [400, 404, 422].contains(status) {
                    complete = true; unsupported = true; offset = 0; entries = []; seen = []; continue
                }
                try check()
                let added = page.items.filter { seen.insert($0.entry.id).inserted }
                entries.append(contentsOf: added); offset += page.rawCount
                if page.rawCount == 0 || offset >= page.total { break }
                guard !added.isEmpty, offset < 2_000_000 else { throw LibraryError.invalidResponse }
            }
            try check()
            invalidateCatalogs(kind: kind)
            try await cache.apply(scope: scope, kind: kind, entries: entries, full: complete,
                                  stamp: LibrarySyncStamp(date: started, fullDate: complete ? started : previous!.fullDate, incrementalUnsupported: unsupported))
            invalidateCatalogs(kind: kind)
        }
        try check(); invalidateCatalogs(); await changed()
    }
    private func invalidateCatalogs(kind: LibraryKind? = nil) {
        catalogRevision &+= 1
        if let kind { sortedCatalogs = sortedCatalogs.filter { $0.key.kind != kind } }
        else { sortedCatalogs.removeAll() }
    }
    public func clear() async throws {
        generation += 1; invalidateCatalogs(); syncTask?.cancel()
        if let syncTask { _ = try? await syncTask.value }
        try await store.value.clear(scope: scope)
        invalidateCatalogs(); await changed()
    }
    public func invalidateQueries() async {
        generation += 1; invalidateCatalogs(kind: .playlists)
        do { let cache = try await store.value; try await cache.invalidateQueries(scope: scope); try await cache.invalidateCatalog(scope: scope, kind: .playlists); invalidateCatalogs(kind: .playlists); await changed() }
        catch { await issue() }
    }
    public func recordFavorite(id: String, wanted: Bool) async {
        generation += 1; invalidateCatalogs()
        do { try await store.value.recordFavorite(scope: scope, id: id, wanted: wanted); invalidateCatalogs(); await changed() }
        catch { await issue() }
    }
}
