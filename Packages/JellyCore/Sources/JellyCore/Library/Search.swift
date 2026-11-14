import Foundation
import Observation

/// What a search found, grouped by kind.
public struct SearchResults: Codable, Sendable {
    public var tracks: [Track]
    public var albums: [Album]
    public var artists: [Artist]
    public var playlists: [Playlist]
    /// How many of the four queries failed (the others still answered).
    public var failedKinds: Int

    public init(tracks: [Track] = [], albums: [Album] = [], artists: [Artist] = [], playlists: [Playlist] = [], failedKinds: Int = 0) {
        self.tracks = tracks
        self.albums = albums
        self.artists = artists
        self.playlists = playlists
        self.failedKinds = failedKinds
    }

    public var isEmpty: Bool { tracks.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty }
}

/// Where the recent searches live. Only the words typed, never anything from the server.
public protocol RecentSearchStore: Sendable {
    func load() -> [String]
    func save(_ terms: [String])
}

/// In memory only (previews and tests).
public final class InMemoryRecentSearches: RecentSearchStore, @unchecked Sendable {
    private let lock = NSLock()
    private var terms: [String]
    public init(_ terms: [String] = []) { self.terms = terms }
    public func load() -> [String] { lock.withLock { terms } }
    public func save(_ terms: [String]) { lock.withLock { self.terms = terms } }
}

/// One list per server and account, in `UserDefaults`.
public struct UserDefaultsRecentSearches: RecentSearchStore {
    private let key: String
    private nonisolated(unsafe) let defaults: UserDefaults

    public init(session: UserSession, defaults: UserDefaults = .standard) {
        key = "recentSearches.\(session.serverID).\(session.userID)"
        self.defaults = defaults
    }

    public func load() -> [String] { defaults.stringArray(forKey: key) ?? [] }
    public func save(_ terms: [String]) {
        if terms.isEmpty { defaults.removeObject(forKey: key) } else { defaults.set(terms, forKey: key) }
    }
}

/// The Search tab's state: what was typed, the answer for it, and the recent searches. Typing waits `debounce` after
/// the last key before asking the server; only the newest question may fill the screen (an older answer that arrives
/// later is discarded, even when its request ignored the cancellation).
@MainActor @Observable
public final class SearchModel {
    public enum Phase: Equatable { case idle, searching, results, failed }

    public static let maxRecents = 10

    public private(set) var query = ""
    public private(set) var phase: Phase = .idle
    public private(set) var results = SearchResults()
    public private(set) var recents: [String]

    @ObservationIgnored private let debounce: Duration
    @ObservationIgnored private let store: any RecentSearchStore
    @ObservationIgnored private let fetch: @Sendable (String) async throws -> SearchResults
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var isActive = true

    public init(debounce: Duration = .milliseconds(300), store: any RecentSearchStore = InMemoryRecentSearches(),
                search: @escaping @Sendable (String) async throws -> SearchResults) {
        self.debounce = debounce
        self.store = store
        self.fetch = search
        self.recents = Array(store.load().prefix(Self.maxRecents))
    }

    private static func term(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The text field changed. Empty text goes back to the recent searches without asking anyone.
    public func setQuery(_ text: String) {
        guard isActive, text != query else { return }
        query = text
        let term = Self.term(text)
        cancel()
        guard !term.isEmpty else {
            results = SearchResults()
            phase = .idle
            return
        }
        start(term, after: debounce)
    }

    /// The keyboard's Search key: ask now, without waiting, and remember the words.
    public func submit() {
        let term = Self.term(query)
        guard isActive, !term.isEmpty else { return }
        cancel()
        start(term, after: .zero)
        remember(term)
    }

    /// Asks again after a failure.
    public func retry() {
        let term = Self.term(query)
        guard isActive, !term.isEmpty else { return }
        cancel()
        start(term, after: .zero)
    }

    /// The user picked something from the results: the words that found it are worth keeping.
    public func rememberCurrentQuery() {
        let term = Self.term(query)
        if isActive, !term.isEmpty { remember(term) }
    }

    /// Tapping a recent search runs it again.
    public func useRecent(_ term: String) {
        setQuery(term)
        submit()
    }

    public func removeRecent(_ term: String) {
        recents.removeAll { $0 == term }
        store.save(recents)
    }

    public func clearRecents() {
        recents = []
        store.save([])
    }

    /// Sign-out: nothing typed, found or remembered stays, and nothing in flight may land afterwards.
    public func invalidate() {
        isActive = false
        cancel()
        query = ""
        results = SearchResults()
        phase = .idle
        clearRecents()
    }

    private func cancel() {
        generation += 1
        task?.cancel()
        task = nil
    }

    private func start(_ term: String, after delay: Duration) {
        let current = generation
        let fetch = fetch
        // Older results stay visible while the new ones load, so the list does not flash empty on every key.
        phase = .searching
        task = Task { @MainActor [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
                if Task.isCancelled { return }
            }
            do {
                let found = try await fetch(term)
                guard let self, self.generation == current, self.isActive else { return }
                self.results = found
                self.phase = .results
            } catch {
                guard let self, self.generation == current, self.isActive, !(error is CancellationError) else { return }
                self.phase = .failed
            }
        }
    }

    private func remember(_ term: String) {
        var terms = recents.filter { $0.caseInsensitiveCompare(term) != .orderedSame }
        terms.insert(term, at: 0)
        recents = Array(terms.prefix(Self.maxRecents))
        store.save(recents)
    }
}
