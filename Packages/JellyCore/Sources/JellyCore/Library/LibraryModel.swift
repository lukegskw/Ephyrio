import Foundation
import Observation

/// What the Library tab shows and remembers: which segment is selected, how each kind is sorted, and the lists already
/// opened (so going back to a segment finds its rows where they were). One per signed-in session.
@MainActor @Observable
public final class LibraryModel {
    public enum Segment: String, CaseIterable, Sendable {
        case playlists, artists, albums, tracks, genres, favorites

        public var kind: LibraryKind? {
            switch self {
            case .playlists: .playlists
            case .artists: .artists
            case .albums: .albums
            case .tracks: .tracks
            case .genres: .genres
            case .favorites: nil
            }
        }
    }

    /// Favorites are shown one kind at a time: mixing songs, albums and artists would make paging and sorting meaningless.
    public enum FavoriteKind: String, CaseIterable, Sendable {
        case songs, albums, artists

        public var kind: LibraryKind {
            switch self {
            case .songs: .tracks
            case .albums: .albums
            case .artists: .artists
            }
        }
    }

    public typealias PageLoader = @Sendable (LibraryContent, _ startIndex: Int, _ limit: Int) async throws -> LibraryPage
    public typealias OffsetLoader = @Sendable (LibraryContent, Character) async throws -> Int

    public var segment: Segment = .albums
    public var favoriteKind: FavoriteKind = .songs
    public private(set) var sorts: [LibraryKind: LibrarySort] = [:]
    public private(set) var revision = 0

    @ObservationIgnored private let loadPage: PageLoader
    @ObservationIgnored private let loadOffset: OffsetLoader
    @ObservationIgnored private let pageSize: Int
    @ObservationIgnored private let capacity: Int
    // Not observed: a view asks for a list while it is being drawn, and creating one must not trigger another update.
    @ObservationIgnored private var lists: [LibraryContent: PagedList] = [:]
    @ObservationIgnored private var order: [LibraryContent] = []
    @ObservationIgnored private var offsets: [LibraryContent: [Character: Int]] = [:]
    @ObservationIgnored private var isActive = true
    @ObservationIgnored private var fresh = Set<LibraryContent>()

    public init(pageSize: Int = 100, capacity: Int = 8, loadPage: @escaping PageLoader, loadOffset: @escaping OffsetLoader) {
        self.pageSize = pageSize
        self.capacity = max(capacity, 1)
        self.loadPage = loadPage
        self.loadOffset = loadOffset
    }

    // MARK: What is selected

    public func sort(for kind: LibraryKind) -> LibrarySort { sorts[kind] ?? .name }

    public func setSort(_ sort: LibrarySort, for kind: LibraryKind) {
        guard kind.sortFields.contains(sort.field) else { return }
        sorts[kind] = sort
    }

    /// The list for the selected segment, in the kind's current order.
    public var content: LibraryContent {
        if let kind = segment.kind { return LibraryContent(kind: kind, sort: sort(for: kind)) }
        let kind = favoriteKind.kind
        return LibraryContent(kind: kind, sort: sort(for: kind), favoritesOnly: true)
    }

    /// The albums of one genre, in album order.
    public func albums(in genre: Genre) -> LibraryContent {
        LibraryContent(kind: .albums, sort: sort(for: .albums), genreID: genre.id)
    }

    // MARK: Lists

    /// The list for `content`. The same content gives the same list, so scrolling and loaded pages are kept.
    public func list(for content: LibraryContent) -> PagedList {
        _ = revision
        if let existing = lists[content] {
            order.removeAll { $0 == content }
            order.append(content)
            return existing
        }
        let load = loadPage
        let refresh = fresh.remove(content) != nil
        let list = PagedList(pageSize: pageSize) { start, limit in
            try await LibraryCachePolicy.$refresh.withValue(refresh) { try await load(content, start, limit) }
        }
        if !isActive { list.invalidate() }
        lists[content] = list
        order.append(content)
        // Keep memory bounded: the list used least recently goes first.
        while order.count > capacity, let oldest = order.first {
            order.removeFirst()
            lists.removeValue(forKey: oldest)?.invalidate()
            offsets[oldest] = nil
        }
        return list
    }

    /// How many lists are kept; a screen that keeps its own views alive must not keep more.
    public var listCapacity: Int { capacity }

    public var currentList: PagedList { list(for: content) }

    /// Explicit refresh replaces successful/empty pages as well as failed ones and bypasses warm metadata.
    public func refresh(_ content: LibraryContent) {
        guard isActive else { return }
        lists.removeValue(forKey: content)?.invalidate()
        order.removeAll { $0 == content }; offsets[content] = nil
        fresh.insert(content); revision &+= 1
    }

    /// After a server write, active views get new pages while unrelated lists keep their place.
    public func reloadLists(of kind: LibraryKind) {
        guard isActive else { return }
        let keys = order.filter { $0.kind == kind }
        for key in keys {
            lists.removeValue(forKey: key)?.invalidate()
            offsets[key] = nil
        }
        order.removeAll { $0.kind == kind }
        revision &+= 1
    }

    /// Where the first row starting at `letter` sits in the list. Remembered per list, so a letter is looked up once.
    public func letterOffset(for content: LibraryContent, letter: Character) async throws -> Int {
        if let known = offsets[content]?[letter] { return known }
        let value = try await loadOffset(content, letter)
        guard isActive else { throw CancellationError() }
        offsets[content, default: [:]][letter] = value
        return value
    }

    /// Ends the session: every list stops, nothing is kept.
    public func invalidate() {
        isActive = false
        for list in lists.values { list.invalidate() }
        lists = [:]
        order = []
        offsets = [:]
        fresh = []
    }
}
