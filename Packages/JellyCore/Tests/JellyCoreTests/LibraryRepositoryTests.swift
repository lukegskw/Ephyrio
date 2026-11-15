import Foundation
import Testing
@testable import JellyCore

private actor SyncFixture {
    var since: [Date?] = []
    var rows = [LibrarySyncEntry(entry: .track(Track(id: "a", title: "Alpha", artistName: "Artist"))),
                LibrarySyncEntry(entry: .track(Track(id: "b", title: "Beta", artistName: "Artist")))]
    var failure = false
    func configure(_ rows: [LibrarySyncEntry], failure: Bool = false) { self.rows = rows; self.failure = failure }
    func load(_ kind: LibraryKind, _ start: Int, _ limit: Int, _ date: Date?) throws -> LibrarySyncPage {
        if kind == .tracks {
            since.append(date)
            if failure { throw LibraryError.httpStatus(503) }
            return LibrarySyncPage(items: start == 0 ? rows : [], rawCount: start == 0 ? rows.count : 0, total: rows.count)
        }
        return LibrarySyncPage(items: [], rawCount: 0, total: 0)
    }
}
private actor RepositoryClock {
    var value = Date(timeIntervalSince1970: 1_800_000_000)
    func advance() { value = value.addingTimeInterval(600) }
}
private actor DetailRefreshSource {
    var name = "Before"
    func rename() { name = "After" }
    func rows() -> [String] { [name] }
}
private actor CacheFetchGate {
    var continuation: CheckedContinuation<[Track], Never>?
    var pending: Bool { continuation != nil }
    func fetch() async -> [Track] { await withCheckedContinuation { continuation = $0 } }
    func finish() { continuation?.resume(returning: [Track(id: "late", title: "Late", artistName: "Artist")]); continuation = nil }
}
private actor FavoriteConnection {
    var online = true
    func set(_ value: Bool) { online = value }
}
private actor FavoritePageSource {
    var rows: [LibraryEntry]
    var calls = 0
    init(_ rows: [LibraryEntry]) { self.rows = rows }
    func clear() { rows = [] }
    func page() -> LibraryPage { calls += 1; return LibraryPage(items: rows, startIndex: 0, totalCount: rows.count) }
}
private actor PageRefreshPolicies {
    var values: [Bool] = []
    func record(_ value: Bool) { values.append(value) }
}
@Suite struct LibraryRepositoryTests {
    @MainActor @Test func explicitListRefreshReplacesASuccessfulEmptyPageAndPropagatesTheRefreshPolicy() async {
        let policies = PageRefreshPolicies()
        let model = LibraryModel(loadPage: { _, start, _ in
            let force = LibraryCachePolicy.refresh
            await policies.record(force)
            return LibraryPage(items: force ? [.track(Track(id: "new", title: "New", artistName: "Artist"))] : [],
                               startIndex: start, totalCount: force ? 1 : 0)
        }, loadOffset: { _, _ in 0 })
        let content = LibraryContent(kind: .tracks), old = model.list(for: LibraryContent(kind: .tracks))
        old.loadIfNeeded()
        let deadline = ContinuousClock.now + .seconds(3)
        while old.phase != .loaded, ContinuousClock.now < deadline { await Task.yield() }
        #expect(old.isEmpty)
        model.refresh(content)
        let fresh = model.list(for: content); fresh.loadIfNeeded()
        while fresh.phase != .loaded, ContinuousClock.now < deadline { await Task.yield() }
        #expect(fresh !== old && fresh.totalCount == 1 && fresh.item(at: 0)?.track?.id == "new")
        #expect(await policies.values == [false, true])
    }
    @Test func favoritePagesUseTheServerInsteadOfAnOlderCatalogAndStillWorkOffline() async throws {
        let old: [(LibraryKind, LibraryEntry)] = [
            (.tracks, .track(Track(id: "song", title: "Song", artistName: "Artist"))),
            (.albums, .album(Album(id: "album", title: "Album", artistName: "Artist"))),
            (.artists, .artist(Artist(id: "artist", name: "Artist")))
        ]
        for (kind, entry) in old {
            let connection = FavoriteConnection(), store = Task { try LibraryCacheStore.open(inMemory: true) }
            let repository = LibraryRepository(scope: "favorites", store: store, connected: { await connection.online })
            try await store.value.apply(scope: "favorites", kind: kind, entries: [LibrarySyncEntry(entry: entry)], full: true,
                                        stamp: LibrarySyncStamp(date: .now, fullDate: .now, incrementalUnsupported: false))
            let source = FavoritePageSource([entry.settingFavorite(true)])
            let content = LibraryContent(kind: kind, favoritesOnly: true)
            let first = try await repository.page(content, start: 0, limit: 100) { await source.page() }
            #expect(first.totalCount == 1 && first.items.first??.rawID == entry.rawID)
            #expect(await source.calls == 1)
            await connection.set(false)
            let offline = try await repository.page(content, start: 0, limit: 100) { Issue.record("Offline must use the saved favorite page"); return await source.page() }
            #expect(offline.totalCount == 1)
            await connection.set(true); await source.clear()
            let changed = try await repository.page(content, start: 0, limit: 100) { await source.page() }
            #expect(changed.totalCount == 0)
            #expect(await source.calls == 2)
        }
    }
    @Test func cachedSortsPreserveAccentedNamesTiesDirectionsAndFavoriteFiltering() async throws {
        let store = Task { try LibraryCacheStore.open(inMemory: true) }
        let repo = LibraryRepository(scope: "sorts", store: store, connected: { false })
        let rows = [
            LibrarySyncEntry(entry: .track(Track(id: "b", title: "echo", artistName: "B", album: EntityRef(id: "2", name: "B"), duration: 2, year: 2002, isFavorite: true, playCount: 2)), created: Date(timeIntervalSince1970: 2)),
            LibrarySyncEntry(entry: .track(Track(id: "a", title: "Écho", artistName: "B", album: EntityRef(id: "2", name: "B"), duration: 2, year: 2002, isFavorite: true, playCount: 2)), created: Date(timeIntervalSince1970: 2)),
            LibrarySyncEntry(entry: .track(Track(id: "c", title: "Zulu", artistName: "A", album: EntityRef(id: "1", name: "A"), duration: 1, year: 2001, playCount: 1)), created: Date(timeIntervalSince1970: 1))
        ]
        try await store.value.apply(scope: "sorts", kind: .tracks, entries: rows, full: true,
                                    stamp: LibrarySyncStamp(date: .now, fullDate: .now, incrementalUnsupported: false))
        for field in LibrarySort.Field.allCases {
            let ascending = field == .name ? ["a", "b", "c"] : ["c", "a", "b"]
            for descending in [false, true] {
                let content = LibraryContent(kind: .tracks, sort: LibrarySort(field: field, descending: descending))
                let page = try #require(try await repo.catalogPage(content, start: 0, limit: 100))
                #expect(page.items.compactMap { $0?.track?.id } == (descending ? Array(ascending.reversed()) : ascending), "Sort: \(field), descending: \(descending)")
            }
        }
        let favorites = try #require(try await repo.catalogPage(LibraryContent(kind: .tracks, favoritesOnly: true), start: 0, limit: 100))
        #expect(favorites.totalCount == 2 && favorites.items.compactMap { $0?.track?.id } == ["a", "b"])
    }

    @Test func anOverlappingCatalogReadCannotRepopulateMemoryAfterClearing() async throws {
        for _ in 0..<12 {
            let repo = LibraryRepository(scope: "account", store: Task { try LibraryCacheStore.open(inMemory: true) })
            let fixture = SyncFixture()
            try await repo.synchronize(load: { try await fixture.load($0, $1, $2, $3) })
            async let read = try? repo.catalogPage(LibraryContent(kind: .tracks), start: 0, limit: 100)
            async let cleared: Void = try await repo.clear()
            _ = await read; try await cleared
            let after = try await repo.catalogPage(LibraryContent(kind: .tracks), start: 0, limit: 100)
            #expect(after == nil, "an older actor read must not resurrect a cleared catalog")
        }
    }
    @Test func clearingCacheRejectsAnOlderFetchThatIgnoresCancellation() async throws {
        let store = Task { try LibraryCacheStore.open(inMemory: true) }
        let repo = LibraryRepository(scope: "account", store: store)
        let gate = CacheFetchGate()
        let pending = Task { let rows: [Track] = try await repo.value(key: "late") { await gate.fetch() }; return rows }
        let deadline = ContinuousClock.now + .seconds(3)
        while !(await gate.pending), ContinuousClock.now < deadline { await Task.yield() }
        #expect(await gate.pending)
        try await repo.clear(); await gate.finish()
        await #expect(throws: CancellationError.self) { try await pending.value }
        #expect(try await store.value.read(scope: "account", key: "late") == nil)
    }
    @Test func anInterruptedSecondPageNeverChangesTheCatalogOrItsWatermark() async throws {
        let store = Task { try LibraryCacheStore.open(inMemory: true) }
        let repo = LibraryRepository(scope: "account", store: store)
        let fixture = SyncFixture(); try await repo.synchronize(load: { try await fixture.load($0, $1, $2, $3) })
        let cache = try await store.value
        let previous = try await cache.stamp(scope: "account", kind: .tracks)
        await #expect(throws: LibraryError.self) {
            try await repo.synchronize(full: true) { kind, start, _, _ in
                guard kind == .tracks else { return LibrarySyncPage(items: [], rawCount: 0, total: 0) }
                guard start == 0 else { throw LibraryError.httpStatus(503) }
                return LibrarySyncPage(items: [LibrarySyncEntry(entry: .track(Track(id: "new", title: "New", artistName: "Artist")))], rawCount: 1, total: 2)
            }
        }
        #expect(try await cache.stamp(scope: "account", kind: .tracks)?.date == previous?.date)
        let page = try await repo.catalogPage(LibraryContent(kind: .tracks), start: 0, limit: 100)
        #expect(page?.items.compactMap { $0?.track?.id } == ["a", "b"])
    }
    @Test func syncRequestsUseSeparateMetadataAndUserWatermarks() async throws {
        let urls = RequestRecorder()
        MockURLProtocol.register(host: "sync-watermarks.invalid") { request in
            urls.record(request.url)
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data("{\"Items\":[],\"TotalRecordCount\":0}".utf8))
        }
        let session = UserSession(serverURL: URL(string: "https://sync-watermarks.invalid/jellyfin")!, serverID: "s", userID: "u", userName: "Test", accessToken: "fixture")
        let client = LibraryClient(session: session, client: ClientInfo(deviceName: "Test", deviceId: "test", version: "1"), urlSession: MockURLProtocol.makeSession())
        _ = try await client.syncPage(kind: .tracks, start: 0, limit: 250, since: Date(timeIntervalSince1970: 1_800_000_000))
        let queries = urls.recorded.compactMap { $0 }.map { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems ?? [] }
        #expect(queries.count == 2)
        #expect(queries.filter { $0.contains { $0.name == "MinDateLastSaved" } }.count == 1)
        #expect(queries.filter { $0.contains { $0.name == "MinDateLastSavedForUser" } }.count == 1)
        #expect(queries.allSatisfy { $0.contains { $0.name == "UserId" && $0.value == "u" } })
    }

    @Test func queryEvictionKeepsTheNewest256SavedValues() async throws {
        let store = try LibraryCacheStore.open(inMemory: true)
        for index in 0..<257 { try await store.write(scope: "account", key: "query.\(index)", data: Data([1]), date: Date(timeIntervalSince1970: Double(index))) }
        #expect(try await store.read(scope: "account", key: "query.0") == nil)
        #expect(try await store.read(scope: "account", key: "query.256")?.data == Data([1]))
        #expect(try await store.values(scope: "account", category: "query").count == 256)
    }
    @MainActor @Test func pullToRefreshPropagatesThroughLoadableIntoTheCachedRepository() async {
        let repo = LibraryRepository(scope: "account", store: Task { try LibraryCacheStore.open(inMemory: true) })
        let source = DetailRefreshSource()
        let content = Loadable<[String]> { try await repo.value(key: "detail") { await source.rows() } }
        await content.loadIfNeeded(); #expect(content.value == ["Before"])
        await source.rename(); await content.loadIfNeeded(); #expect(content.value == ["Before"])
        await content.reload(); #expect(content.value == ["After"])
    }
    @Test func explicitRefreshReplacesFreshCachedDetailsButNeverMasksUnauthorized() async throws {
        let repo = LibraryRepository(scope: "account", store: Task { try LibraryCacheStore.open(inMemory: true) })
        let initial: [String] = try await repo.value(key: "detail") { ["Before"] }
        #expect(initial == ["Before"])
        let cached: [String] = try await repo.value(key: "detail") { ["After"] }
        #expect(cached == ["Before"])
        let refreshed: [String] = try await LibraryCachePolicy.$refresh.withValue(true) { try await repo.value(key: "detail") { ["After"] } }
        #expect(refreshed == ["After"])
        let fallback: [String] = try await LibraryCachePolicy.$refresh.withValue(true) { try await repo.value(key: "detail") { throw LibraryError.httpStatus(503) } }
        #expect(fallback == ["After"])
        await #expect(throws: LibraryError.unauthorized) {
            let _: [String] = try await LibraryCachePolicy.$refresh.withValue(true) { try await repo.value(key: "detail") { throw LibraryError.unauthorized } }
        }
    }
    @Test func aSyncPageWithoutATotalContinuesWhenThePageIsFull() async throws {
        MockURLProtocol.register(host: "sync-total.invalid") { request in
            (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data("{\"Items\":[{\"Id\":\"a\",\"Name\":\"A\",\"Type\":\"Audio\"},{\"Id\":\"b\",\"Name\":\"B\",\"Type\":\"Audio\"}]}".utf8))
        }
        let session = UserSession(serverURL: URL(string: "https://sync-total.invalid")!, serverID: "s", userID: "u", userName: "Test", accessToken: "fixture")
        let client = LibraryClient(session: session, client: ClientInfo(deviceName: "Test", deviceId: "test", version: "1"), urlSession: MockURLProtocol.makeSession())
        let page = try await client.syncPage(kind: .tracks, start: 0, limit: 2, since: nil)
        #expect(page.rawCount == 2 && page.total > page.rawCount)
    }
    @Test func recentSearchesPartitionClonedServerIdentifiersByAddress() {
        let name = "RecentSearchFixture." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!; defer { defaults.removePersistentDomain(forName: name) }
        let one = UserSession(serverURL: URL(string: "https://one.invalid")!, serverID: "cloned", userID: "same", userName: "Test", accessToken: "fixture")
        let two = UserSession(serverURL: URL(string: "https://two.invalid")!, serverID: "cloned", userID: "same", userName: "Test", accessToken: "fixture")
        let first = UserDefaultsRecentSearches(session: one, defaults: defaults), second = UserDefaultsRecentSearches(session: two, defaults: defaults)
        first.save(["Anthrax"])
        #expect(first.load() == ["Anthrax"] && second.load().isEmpty)
    }
    @Test func persistentSwiftDataSurvivesReopenAndPartitionsAccounts() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("cache.store")
        let store = try LibraryCacheStore.open(url: url)
        let data = try JSONEncoder().encode([Track(id: "a", title: "Song", artistName: "Artist")])
        try await store.write(scope: "one", key: "album.test", data: data, date: Date())
        let reopened = try LibraryCacheStore.open(url: url)
        let saved = try await reopened.read(scope: "one", key: "album.test")
        #expect(saved?.data == data)
        #expect(try await reopened.read(scope: "other", key: "album.test") == nil)
        try await reopened.clear(scope: "one")
        #expect(try await reopened.read(scope: "one", key: "album.test") == nil)
    }
    @Test func incrementalUpdatesKeepUnchangedRowsAndFullScansPruneDeletedRows() async throws {
        let store = Task { try LibraryCacheStore.open(inMemory: true) }
        let repository = LibraryRepository(scope: "account", store: store)
        let fixture = SyncFixture()
        try await repository.synchronize(load: { try await fixture.load($0, $1, $2, $3) })
        let first = try #require(try await repository.catalogPage(LibraryContent(kind: .tracks), start: 0, limit: 100))
        #expect(first.items.compactMap { $0?.track?.id } == ["a", "b"])
        let updated = LibrarySyncEntry(entry: .track(Track(id: "b", title: "Bravo", artistName: "Artist", isFavorite: true)))
        await fixture.configure([updated])
        try await repository.synchronize(load: { try await fixture.load($0, $1, $2, $3) })
        let delta = try #require(try await repository.catalogPage(LibraryContent(kind: .tracks), start: 0, limit: 100))
        #expect(delta.items.compactMap { $0?.name } == ["Alpha", "Bravo"])
        let dates = await fixture.since
        #expect(dates[0] == nil && dates[1] != nil)
        let favorite = try #require(try await repository.catalogPage(LibraryContent(kind: .tracks, favoritesOnly: true), start: 0, limit: 100))
        #expect(favorite.totalCount == 1)
        await fixture.configure([updated], failure: true)
        await #expect(throws: LibraryError.self) { try await repository.synchronize(full: true, load: { try await fixture.load($0, $1, $2, $3) }) }
        #expect(try await repository.catalogPage(LibraryContent(kind: .tracks), start: 0, limit: 100)?.totalCount == 2)
        await fixture.configure([updated])
        try await repository.synchronize(full: true, load: { try await fixture.load($0, $1, $2, $3) })
        #expect(try await repository.catalogPage(LibraryContent(kind: .tracks), start: 0, limit: 100)?.totalCount == 1)
        await repository.recordFavorite(id: "b", wanted: false)
        #expect(try await repository.catalogPage(LibraryContent(kind: .tracks, favoritesOnly: true), start: 0, limit: 100)?.totalCount == 0)
    }
    @Test func cacheReadsWorkOfflineAndDeactivatedAccountsCannotFetch() async throws {
        let store = Task { try LibraryCacheStore.open(inMemory: true) }
        let online = LibraryRepository(scope: "same", store: store)
        let tracks = [Track(id: "a", title: "Song", artistName: "Artist")]
        let first: [Track] = try await online.value(key: "album.a") { tracks }
        #expect(first == tracks)
        let offline = LibraryRepository(scope: "same", store: store, connected: { false })
        let cached: [Track] = try await offline.value(key: "album.a") { throw LibraryError.invalidResponse }
        #expect(cached == tracks)
        await #expect(throws: LibraryError.self) { let _: [Track] = try await offline.value(key: "missing") { tracks } }
        await offline.deactivate()
        await #expect(throws: CancellationError.self) { let _: [Track] = try await offline.value(key: "album.a") { tracks } }
    }
    @Test func aRejectedIncrementalFilterFallsBackToACompleteScan() async throws {
        let store = Task { try LibraryCacheStore.open(inMemory: true) }
        let repo = LibraryRepository(scope: "account", store: store)
        let fixture = SyncFixture()
        try await repo.synchronize(load: { try await fixture.load($0, $1, $2, $3) })
        try await repo.synchronize { kind, start, limit, since in
            if since != nil { throw LibraryError.httpStatus(400) }
            return try await fixture.load(kind, start, limit, since)
        }
        let cache = try await store.value
        #expect(try await cache.stamp(scope: "account", kind: .tracks)?.incrementalUnsupported == true)
    }
    @Test func tenThousandCachedTracksCanBePagedWithoutTheNetwork() async throws {
        let store = Task { try LibraryCacheStore.open(inMemory: true) }
        let repo = LibraryRepository(scope: "large", store: store, connected: { false })
        let cache = try await store.value
        let rows = (0..<10_000).map { LibrarySyncEntry(entry: .track(Track(id: String($0), title: String(format: "Song %05d", $0), artistName: "Artist"))) }
        try await cache.apply(scope: "large", kind: .tracks, entries: rows, full: true,
                              stamp: LibrarySyncStamp(date: Date(), fullDate: Date(), incrementalUnsupported: false))
        let clock = ContinuousClock(); let start = clock.now
        let page = try #require(try await repo.catalogPage(LibraryContent(kind: .tracks), start: 9_900, limit: 100))
        #expect(page.totalCount == 10_000 && page.items.first??.track?.id == "9900" && page.items.count == 100)
        print("10k SwiftData cached page: \(start.duration(to: clock.now))")
        let warmStart = clock.now
        let next = try await repo.catalogPage(LibraryContent(kind: .tracks), start: 100, limit: 100)
        #expect(next?.items.first??.track?.id == "100")
        print("10k warm catalog page: \(warmStart.duration(to: clock.now))")
    }
}
