import Foundation
import Testing
@testable import JellyCore

/// A server with `total` albums: records every request and can be slow or fail on chosen pages.
private final class FakeSource: @unchecked Sendable {
    private let lock = NSLock()
    private var starts: [Int] = []
    private var failing: Set<Int> = []
    private var total: Int
    let delay: Duration
    let unavailableRows: Set<Int>
    let ignoresStartIndex: Bool
    /// A request that finishes even though its task was cancelled, like one already past the point of no return.
    let ignoresCancellation: Bool

    init(total: Int, delay: Duration = .zero, unavailableRows: Set<Int> = [], ignoresStartIndex: Bool = false,
         ignoresCancellation: Bool = false) {
        self.total = total
        self.delay = delay
        self.unavailableRows = unavailableRows
        self.ignoresStartIndex = ignoresStartIndex
        self.ignoresCancellation = ignoresCancellation
    }

    var requestedStarts: [Int] { lock.lock(); defer { lock.unlock() }; return starts }
    func setFailing(_ starts: Set<Int>) { lock.lock(); failing = starts; lock.unlock() }
    func setTotal(_ value: Int) { lock.lock(); total = value; lock.unlock() }

    /// Records the request; the lock is taken here, in a synchronous method, because async code may not lock directly.
    private func begin(start: Int) -> (shouldFail: Bool, count: Int) {
        lock.withLock { starts.append(start); return (failing.contains(start), total) }
    }

    func page(start: Int, limit: Int) async throws -> LibraryPage {
        let (shouldFail, count) = begin(start: start)
        if delay > .zero {
            if ignoresCancellation {
                let wait = delay
                await Task.detached { try? await Task.sleep(for: wait) }.value     // not cancelled with its parent
            } else {
                try await Task.sleep(for: delay)
            }
        }
        if shouldFail { throw LibraryError.unreachable(.notConnectedToInternet) }
        let end = min(start + limit, count)
        let rows: [LibraryEntry?] = (start..<max(start, end)).map { index in
            unavailableRows.contains(index) ? nil : .album(Album(id: "a\(index)", title: "Album \(index)", artistName: "Artist"))
        }
        return LibraryPage(items: rows, startIndex: ignoresStartIndex ? 0 : start, totalCount: count)
    }
}

@MainActor
private func eventually(_ timeout: Double = 3, _ condition: @MainActor () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .seconds(timeout))
    while ContinuousClock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

private func title(_ item: LibraryEntry?) -> String? {
    if case .album(let album)? = item { album.title } else { nil }
}

@MainActor @Suite struct PagedListTests {
    private func make(_ source: FakeSource, pageSize: Int = 100) -> PagedList {
        PagedList(pageSize: pageSize) { start, limit in try await source.page(start: start, limit: limit) }
    }

    @Test func startsEmptyAndLearnsItsSizeFromTheFirstPage() async {
        let source = FakeSource(total: 250)
        let list = make(source)
        #expect(list.phase == .idle)
        #expect(list.totalCount == 0)
        #expect(list.slot(at: 0) == .loading)

        list.loadIfNeeded()
        #expect(list.phase == .loading)

        #expect(await eventually { list.phase == .loaded })
        #expect(list.totalCount == 250)
        #expect(title(list.item(at: 0)) == "Album 0")
        #expect(title(list.item(at: 99)) == "Album 99")
        #expect(list.item(at: 150) == nil, "page 1 is not loaded yet")
        #expect(list.slot(at: 150) == .loading)
        #expect(source.requestedStarts == [0])
    }

    @Test func aRowOnAnotherPageLoadsThatPage() async {
        let source = FakeSource(total: 1000)
        let list = make(source)
        list.loadIfNeeded()
        _ = await eventually { list.phase == .loaded }

        list.willDisplay(index: 450)                     // far from the first page, as after a jump to a letter

        #expect(await eventually { list.item(at: 450) != nil })
        #expect(title(list.item(at: 450)) == "Album 450")
        #expect(Set(source.requestedStarts) == [0, 400], "only the pages that were needed, not everything in between")
    }

    @Test func nearAPageEdgeTheNeighbourIsPrefetched() async {
        let source = FakeSource(total: 1000)
        let list = make(source)
        list.loadIfNeeded()
        _ = await eventually { list.phase == .loaded }

        list.willDisplay(index: 595)                      // close to the end of page 5: page 6 is prefetched
        #expect(await eventually { list.item(at: 595) != nil && list.item(at: 600) != nil })
        list.willDisplay(index: 705)                      // close to the start of page 7: page 6 would be prefetched again
        #expect(await eventually { list.item(at: 705) != nil }, "page 7 itself must load")

        #expect(Set(source.requestedStarts).isSuperset(of: [500, 600, 700, 600]))
        #expect(Set(source.requestedStarts).contains(400) == false)
    }

    @Test func neverAsksForPagesPastTheEndOrBeforeTheTotalIsKnown() async {
        let source = FakeSource(total: 150)
        let list = make(source)
        list.willDisplay(index: 120)                      // nothing is known yet: ignored
        list.loadIfNeeded()
        _ = await eventually { list.phase == .loaded }

        list.willDisplay(index: 149)                      // would prefetch page 2, which does not exist
        _ = await eventually { list.item(at: 149) != nil }
        try? await Task.sleep(for: .milliseconds(80))

        #expect(Set(source.requestedStarts) == [0, 100])
    }

    @Test func aPageIsNeverRequestedTwiceAtTheSameTime() async {
        let source = FakeSource(total: 1000, delay: .milliseconds(60))
        let list = make(source)
        list.loadIfNeeded()
        _ = await eventually { list.phase == .loaded }

        for _ in 0..<20 { list.willDisplay(index: 300) }   // twenty rows of one page appear in the same frame
        #expect(await eventually { list.item(at: 300) != nil })

        #expect(source.requestedStarts.filter { $0 == 300 }.count == 1)
    }

    @Test func aRowThatCouldNotBecomeAnItemIsEmptyAndTheOthersKeepTheirPlace() async {
        let source = FakeSource(total: 10, unavailableRows: [3])
        let list = make(source)
        list.loadIfNeeded()
        _ = await eventually { list.phase == .loaded }
        #expect(list.slot(at: 3) == .empty)
        #expect(title(list.item(at: 2)) == "Album 2")
        #expect(title(list.item(at: 4)) == "Album 4")
    }

    @Test func anEmptyListIsReportedAsEmpty() async {
        let list = make(FakeSource(total: 0))
        list.loadIfNeeded()
        #expect(await eventually { list.phase == .loaded })
        #expect(list.isEmpty)
    }

    // MARK: Failures

    @Test func aFailedFirstPageCanBeRetried() async {
        let source = FakeSource(total: 50)
        source.setFailing([0])
        let list = make(source)
        list.loadIfNeeded()
        #expect(await eventually { list.phase == .failed })

        source.setFailing([])
        list.retry()

        #expect(await eventually { list.phase == .loaded })
        #expect(title(list.item(at: 0)) == "Album 0")
    }

    @Test func aFailedLaterPageOnlyAffectsItsOwnRows() async {
        let source = FakeSource(total: 1000)
        let list = make(source)
        list.loadIfNeeded()
        _ = await eventually { list.phase == .loaded }
        source.setFailing([300])

        list.willDisplay(index: 350)
        #expect(await eventually { list.slot(at: 350) == .failed })
        #expect(list.phase == .loaded, "the rest of the list keeps working")
        #expect(title(list.item(at: 5)) == "Album 5")

        source.setFailing([])
        list.retry()
        #expect(await eventually { list.item(at: 350) != nil })
        #expect(list.failedPages.isEmpty)
    }

    @Test func aServerThatIgnoresStartIndexIsRejectedInsteadOfPlacingRowsWrong() async {
        let list = make(FakeSource(total: 1000, ignoresStartIndex: true))
        list.loadIfNeeded()
        _ = await eventually { list.phase == .loaded }

        list.willDisplay(index: 250)                      // page 2 would arrive claiming to start at 0

        #expect(await eventually { list.slot(at: 250) == .failed })
        #expect(list.item(at: 250) == nil)
    }

    @Test func aShorterListDropsThePagesThatNoLongerExist() async {
        let source = FakeSource(total: 1000)
        let list = make(source)
        list.loadIfNeeded()
        _ = await eventually { list.phase == .loaded }
        list.willDisplay(index: 650)
        _ = await eventually { list.item(at: 650) != nil }

        source.setTotal(300)                              // the library shrank
        list.willDisplay(index: 150)
        #expect(await eventually { list.totalCount == 300 })

        #expect(list.item(at: 650) == nil)
    }

    // MARK: Reading a range

    @Test func aRangeLoadsOnlyTheNeededPagesAndReturnsTheRowsInOrder() async throws {
        let source = FakeSource(total: 1000)
        let list = make(source)

        let items = try await list.items(from: 190, count: 30)               // crosses from page 1 into page 2

        #expect(items.compactMap(title) == (190..<220).map { "Album \($0)" })
        #expect(Set(source.requestedStarts) == [0, 100, 200])
    }

    @Test func aRangeIsClippedAtTheEndAndEmptyPastIt() async throws {
        let list = make(FakeSource(total: 130))
        #expect(try await list.items(from: 120, count: 50).count == 10)
        #expect(try await list.items(from: 500, count: 5).isEmpty)
        #expect(try await list.items(from: 0, count: 0).isEmpty)
    }

    @Test func aRangeSkipsRowsThatCouldNotBecomeItems() async throws {
        let list = make(FakeSource(total: 10, unavailableRows: [2, 3]))
        #expect(try await list.items(from: 0, count: 10).count == 8)
    }

    @Test func aRangeThrowsWhenAPageCannotBeLoaded() async {
        let source = FakeSource(total: 1000)
        source.setFailing([100])
        let list = make(source)
        await #expect(throws: PagedListError.pageUnavailable) { try await list.items(from: 90, count: 30) }
    }

    // MARK: Ending a list

    @Test func aResponseThatArrivesAfterInvalidationIsThrownAway() async {
        let source = FakeSource(total: 500, delay: .milliseconds(120))
        let list = make(source)
        list.loadIfNeeded()

        list.invalidate()
        try? await Task.sleep(for: .milliseconds(250))

        #expect(list.phase == .idle)
        #expect(list.totalCount == 0)
        #expect(list.item(at: 0) == nil, "late rows must not reappear after sign-out")
    }

    @Test func aResponseThatIgnoresCancellationIsStillThrownAway() async {
        // Cancelling is a request, not a guarantee: the generation check is what really keeps late rows out.
        let source = FakeSource(total: 500, delay: .milliseconds(120), ignoresCancellation: true)
        let list = make(source)
        list.loadIfNeeded()
        try? await Task.sleep(for: .milliseconds(30))           // the request is in flight

        list.invalidate()
        try? await Task.sleep(for: .milliseconds(300))           // it completes anyway

        #expect(source.requestedStarts == [0], "the request really did run to completion")
        #expect(list.phase == .idle)
        #expect(list.totalCount == 0)
        #expect(list.item(at: 0) == nil, "late rows must not reappear after sign-out")
    }

    @Test func aInvalidatedListStaysDead() async {
        let source = FakeSource(total: 50)
        let list = make(source)
        list.invalidate()
        list.loadIfNeeded()
        list.willDisplay(index: 3)
        try? await Task.sleep(for: .milliseconds(80))
        #expect(source.requestedStarts.isEmpty)
        #expect(list.phase == .idle)
    }
}

@MainActor @Suite struct LibraryModelTests {
    private func make(capacity: Int = 8, offsets: [Character: Int] = ["M": 1234]) -> (LibraryModel, FakeCounter) {
        let counter = FakeCounter()
        let model = LibraryModel(capacity: capacity, loadPage: { content, start, limit in
            counter.recordPage(content)
            return LibraryPage(items: (start..<min(start + limit, 300)).map { .album(Album(id: "a\($0)", title: "Album \($0)", artistName: "A")) },
                               startIndex: start, totalCount: 300)
        }, loadOffset: { content, letter in
            counter.recordOffset()
            guard let value = offsets[letter] else { throw LibraryError.invalidResponse }
            return value
        })
        return (model, counter)
    }

    @Test func startsOnAlbumsSortedByName() {
        let (model, _) = make()
        #expect(model.segment == .albums)
        #expect(model.content == LibraryContent(kind: .albums, sort: .name))
    }

    @Test func eachSegmentMapsToItsKind() {
        let (model, _) = make()
        for (segment, kind) in [(LibraryModel.Segment.playlists, LibraryKind.playlists), (.artists, .artists), (.albums, .albums), (.tracks, .tracks), (.genres, .genres)] {
            model.segment = segment
            #expect(model.content.kind == kind)
            #expect(!model.content.favoritesOnly)
        }
    }

    @Test func favoritesShowOneKindAtATimeAndKeepThatKindsSort() {
        let (model, _) = make()
        model.setSort(.natural(.playCount), for: .tracks)
        model.segment = .favorites

        #expect(model.content == LibraryContent(kind: .tracks, sort: .natural(.playCount), favoritesOnly: true))
        model.favoriteKind = .albums
        #expect(model.content == LibraryContent(kind: .albums, sort: .name, favoritesOnly: true))
        model.favoriteKind = .artists
        #expect(model.content.kind == .artists)
    }

    @Test func sortsAreRememberedPerKindAndUnsupportedOnesRefused() {
        let (model, _) = make()
        model.setSort(.natural(.year), for: .albums)
        model.setSort(.natural(.dateAdded), for: .tracks)
        #expect(model.sort(for: .albums) == .natural(.year))
        #expect(model.sort(for: .tracks) == .natural(.dateAdded))
        #expect(model.sort(for: .artists) == .name, "untouched kinds stay A to Z")

        model.setSort(.natural(.year), for: .artists)             // artists have no year
        #expect(model.sort(for: .artists) == .name)
        model.setSort(.natural(.playCount), for: .genres)
        #expect(model.sort(for: .genres) == .name)
    }

    @Test func aGenreShowsItsAlbumsInTheAlbumOrder() {
        let (model, _) = make()
        model.setSort(.natural(.year), for: .albums)
        let genre = Genre(id: "g1", name: "Rock", image: nil)
        #expect(model.albums(in: genre) == LibraryContent(kind: .albums, sort: .natural(.year), genreID: "g1"))
    }

    @Test func theSameContentGivesTheSameListSoLoadedRowsAreKept() async {
        let (model, counter) = make()
        let first = model.list(for: model.content)
        first.loadIfNeeded()
        _ = await eventually { first.phase == .loaded }

        model.segment = .tracks
        model.segment = .albums                                       // back again
        let again = model.list(for: model.content)

        #expect(again === first)
        #expect(again.phase == .loaded)
        #expect(counter.pages == 1, "nothing was loaded again")
        #expect(model.list(for: LibraryContent(kind: .tracks)) !== first)
    }

    @Test func theListUsedLeastRecentlyIsDroppedToBoundMemory() async {
        let (model, _) = make(capacity: 2)
        let a = model.list(for: LibraryContent(kind: .albums))
        let b = model.list(for: LibraryContent(kind: .tracks))
        _ = model.list(for: LibraryContent(kind: .albums))             // a is recent again
        let c = model.list(for: LibraryContent(kind: .artists))        // evicts b, the least recently used

        c.loadIfNeeded()
        b.loadIfNeeded()                                              // evicted lists are ended
        try? await Task.sleep(for: .milliseconds(80))
        #expect(b.phase == .idle)
        #expect(a.phase == .idle, "never loaded, but still alive")
        a.loadIfNeeded()
        #expect(await eventually { a.phase == .loaded })
        #expect(model.list(for: LibraryContent(kind: .tracks)) !== b, "an evicted list is rebuilt from scratch")
    }

    @Test func aLetterIsLookedUpOnceAndThenRemembered() async throws {
        let (model, counter) = make()
        let content = LibraryContent(kind: .albums)
        #expect(try await model.letterOffset(for: content, letter: "M") == 1234)
        #expect(try await model.letterOffset(for: content, letter: "M") == 1234)
        #expect(counter.offsets == 1)
        #expect(try await model.letterOffset(for: LibraryContent(kind: .albums, favoritesOnly: true), letter: "M") == 1234)
        #expect(counter.offsets == 2, "another list has other offsets")
    }

    @Test func aFailedLookupIsNotRemembered() async throws {
        let (model, counter) = make()
        let content = LibraryContent(kind: .albums)
        await #expect(throws: LibraryError.invalidResponse) { try await model.letterOffset(for: content, letter: "Q") }
        await #expect(throws: LibraryError.invalidResponse) { try await model.letterOffset(for: content, letter: "Q") }
        #expect(counter.offsets == 2)
    }

    @Test func endingTheSessionStopsEveryListAndForgetsEverything() async {
        let (model, counter) = make()
        let list = model.list(for: model.content)
        list.loadIfNeeded()
        _ = await eventually { list.phase == .loaded }

        model.invalidate()

        #expect(list.phase == .idle)
        #expect(list.totalCount == 0)
        let afterwards = model.list(for: model.content)
        afterwards.loadIfNeeded()
        try? await Task.sleep(for: .milliseconds(80))
        #expect(afterwards.phase == .idle, "a list made after sign-out must not load")
        #expect(counter.pages == 1)
        await #expect(throws: CancellationError.self) { try await model.letterOffset(for: LibraryContent(kind: .albums), letter: "M") }
    }
}

private final class FakeCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var pageCalls = 0
    private var offsetCalls = 0
    func recordPage(_ content: LibraryContent) { lock.lock(); pageCalls += 1; lock.unlock() }
    func recordOffset() { lock.lock(); offsetCalls += 1; lock.unlock() }
    var pages: Int { lock.lock(); defer { lock.unlock() }; return pageCalls }
    var offsets: Int { lock.lock(); defer { lock.unlock() }; return offsetCalls }
}
