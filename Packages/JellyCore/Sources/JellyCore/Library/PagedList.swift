import Foundation
import Observation

public enum PagedListError: Error, Equatable, Sendable {
    /// A page that was needed could not be loaded.
    case pageUnavailable
}

/// A long list that knows its size from the first page and loads the rest on demand. Row `i` can be asked for at any
/// time: it is a placeholder until its page arrives, which is what lets a screen scroll 10 000 rows, or jump straight
/// to a letter, without downloading everything first.
///
/// A page is requested at most once at a time. A response that arrives after `invalidate()` (sign-out, a changed sort)
/// is thrown away, and a response that does not start where it was asked to (a server ignoring `StartIndex`) counts as
/// a failure, because accepting it would put rows at the wrong positions.
@MainActor @Observable
public final class PagedList {
    public typealias Fetch = @Sendable (_ startIndex: Int, _ limit: Int) async throws -> LibraryPage

    public enum Phase: Equatable { case idle, loading, loaded, failed }
    /// What a row should show right now.
    public enum Slot: Equatable {
        case item(LibraryEntry)
        case loading
        /// The page failed to load: offer a retry.
        case failed
        /// The page loaded but this row could not become an item.
        case empty
    }

    public let pageSize: Int
    public private(set) var phase: Phase = .idle
    public private(set) var totalCount = 0
    public private(set) var failedPages: Set<Int> = []
    private var pages: [Int: [LibraryEntry?]] = [:]

    @ObservationIgnored private let fetch: Fetch
    @ObservationIgnored private var loading: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var isActive = true

    public init(pageSize: Int = 100, fetch: @escaping Fetch) {
        self.pageSize = max(pageSize, 1)
        self.fetch = fetch
    }

    public var isEmpty: Bool { phase == .loaded && totalCount == 0 }

    // MARK: Reading

    public func slot(at index: Int) -> Slot {
        guard index >= 0 else { return .empty }
        let page = index / pageSize
        if let rows = pages[page] {
            let row = index % pageSize
            if row < rows.count, let item = rows[row] { return .item(item) }
            return .empty
        }
        return failedPages.contains(page) ? .failed : .loading
    }

    public func item(at index: Int) -> LibraryEntry? {
        if case .item(let item) = slot(at: index) { item } else { nil }
    }

    // MARK: Loading

    /// Loads the first page, which also tells the size of the list.
    public func loadIfNeeded() {
        guard isActive, phase == .idle else { return }
        phase = .loading
        request(page: 0)
    }

    /// Call when row `index` appears: loads its page and, near a page edge, the neighbour a scroll is heading for.
    public func willDisplay(index: Int) {
        guard isActive, phase != .idle, index >= 0 else { return }
        let page = index / pageSize
        let row = index % pageSize
        request(page: page)
        if row >= pageSize - 20 { request(page: page + 1) }
        if row < 20 { request(page: page - 1) }
    }

    /// Tries again whatever failed: the first page, and any page that failed since.
    public func retry() {
        guard isActive else { return }
        if phase == .failed {
            phase = .loading
            request(page: 0)
        }
        for page in failedPages.sorted() { request(page: page) }
    }

    /// The items from `index` on (up to `count`), loading the pages they live in. Rows that could not become an item
    /// are skipped. Throws if a needed page cannot be loaded.
    public func items(from index: Int, count: Int) async throws -> [LibraryEntry] {
        guard isActive, count > 0 else { return [] }
        if phase == .idle { loadIfNeeded() }
        try await load(page: 0)
        let start = max(index, 0)
        guard start < totalCount else { return [] }
        let end = min(start + count, totalCount)
        for page in (start / pageSize)...((end - 1) / pageSize) { try await load(page: page) }
        return (start..<end).compactMap { item(at: $0) }
    }

    /// Selected server positions, in display order. Fetch every selected page; never truncate to the loaded rows.
    public func items(at indices: [Int]) async throws -> [LibraryEntry] {
        let ordered = Set(indices.filter { $0 >= 0 }).sorted()
        var result: [LibraryEntry] = []
        var position = 0
        while position < ordered.count {
            let start = ordered[position]
            var end = position + 1
            while end < ordered.count, ordered[end] == ordered[end - 1] + 1 { end += 1 }
            result += try await items(from: start, count: end - position)
            try Task.checkCancellation()
            position = end
        }
        return result
    }

    /// Ends this list for good (sign-out, or the content it showed was replaced).
    public func invalidate() {
        isActive = false
        generation += 1
        for task in loading.values { task.cancel() }
        loading = [:]
        pages = [:]
        failedPages = []
        totalCount = 0
        phase = .idle
    }

    // MARK: Internals

    private func load(page: Int) async throws {
        if pages[page] != nil { return }
        request(page: page)
        if let task = loading[page] { await task.value }
        guard pages[page] != nil else { throw PagedListError.pageUnavailable }
    }

    private func request(page: Int) {
        guard isActive, page >= 0, pages[page] == nil, loading[page] == nil else { return }
        // Until the first page says how long the list is, only that page can be asked for.
        guard page == 0 || page * pageSize < totalCount else { return }
        failedPages.remove(page)
        let currentGeneration = generation
        let size = pageSize
        let fetch = fetch
        loading[page] = Task { [weak self] in
            do {
                let result = try await fetch(page * size, size)
                self?.finish(page: page, generation: currentGeneration, result: .success(result))
            } catch {
                self?.finish(page: page, generation: currentGeneration, result: .failure(error))
            }
        }
    }

    private func finish(page: Int, generation: Int, result: Result<LibraryPage, Error>) {
        guard generation == self.generation, isActive else { return }
        loading[page] = nil
        switch result {
        case .success(let loaded) where loaded.startIndex == page * pageSize:
            pages[page] = Array(loaded.items.prefix(pageSize))
            failedPages.remove(page)
            totalCount = loaded.totalCount
            // The list got shorter since the pages were loaded: forget the pages that no longer exist.
            for stale in pages.keys where stale * pageSize >= totalCount && stale != 0 { pages[stale] = nil }
            if page == 0 || phase == .loading { phase = .loaded }
        case .success, .failure:
            if case .failure(let error) = result, error is CancellationError { return }
            failedPages.insert(page)
            if page == 0, phase != .loaded { phase = .failed }
        }
    }
}
