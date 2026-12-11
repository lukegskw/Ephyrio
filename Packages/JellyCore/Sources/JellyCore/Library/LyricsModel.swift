import Foundation
import Observation

public enum LyricsState: Equatable, Sendable {
    case idle
    case loading(trackID: String)
    case loaded(trackID: String, TrackLyrics)
    case unavailable(trackID: String)
    case failed(trackID: String, String)

    public var trackID: String? {
        switch self {
        case .idle: nil
        case .loading(let trackID), .loaded(let trackID, _), .unavailable(let trackID), .failed(let trackID, _): trackID
        }
    }

    public var lyrics: TrackLyrics? {
        switch self {
        case .loaded(_, let lyrics): lyrics
        default: nil
        }
    }
}

/// Loads, caches and tracks lyrics for the active track with generation and session-invalidation guards.
@MainActor @Observable
public final class LyricsModel {
    public static let maxMemoryEntries = 64

    public private(set) var state: LyricsState = .idle

    private enum CachedEntry {
        case found(TrackLyrics)
        case unavailable
    }

    @ObservationIgnored private let fetch: @Sendable (String) async throws -> TrackLyrics?
    @ObservationIgnored private let cache: (any LyricsCacheStore)?
    @ObservationIgnored private var memoryCache: [String: CachedEntry] = [:]
    @ObservationIgnored private var memoryOrder: [String] = []
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var invalidated = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var activeTrackID: String?

    public init(cache: (any LyricsCacheStore)? = nil,
                fetch: @escaping @Sendable (String) async throws -> TrackLyrics?) {
        self.cache = cache
        self.fetch = fetch
    }

    public static func live(client: LibraryClient, session: UserSession) -> LyricsModel {
        LyricsModel(cache: FileLyricsCacheStore.standard(session: session)) { trackID in
            try await client.lyrics(trackID: trackID)
        }
    }

    /// Loads lyrics for `trackID` using memory cache, per-account disk cache, and finally the server.
    public func load(for trackID: String?, forceRefresh: Bool = false) {
        guard !invalidated else { return }
        guard let id = trackID, !id.isEmpty else {
            resetToIdle()
            return
        }

        if !forceRefresh {
            if activeTrackID == id {
                switch state {
                case .loading(id), .loaded(id, _), .unavailable(id):
                    return
                case .idle, .loading, .loaded, .unavailable, .failed:
                    break
                }
            }

            if let cached = memoryCache[id] {
                cancelPendingWork()
                activeTrackID = id
                touchMemoryOrder(id)
                switch cached {
                case .found(let lyrics):
                    state = .loaded(trackID: id, lyrics)
                case .unavailable:
                    state = .unavailable(trackID: id)
                }
                return
            }

            if let disk = cache?.load(trackID: id), !disk.isEmpty {
                cancelPendingWork()
                activeTrackID = id
                remember(.found(disk), for: id)
                state = .loaded(trackID: id, disk)
                return
            }
        }

        cancelPendingWork()
        let currentGeneration = generation
        activeTrackID = id
        state = .loading(trackID: id)

        task = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let result = try await fetch(id)
                guard !self.invalidated, !Task.isCancelled, self.generation == currentGeneration else { return }
                if let lyrics = result, !lyrics.isEmpty {
                    self.remember(.found(lyrics), for: id)
                    self.cache?.save(lyrics, for: id)
                    self.state = .loaded(trackID: id, lyrics)
                } else {
                    // Unavailable is kept only in memory for this session so server-added lyrics appear later.
                    self.remember(.unavailable, for: id)
                    self.state = .unavailable(trackID: id)
                }
            } catch is CancellationError {
                return
            } catch {
                guard !self.invalidated, self.generation == currentGeneration else { return }
                self.state = .failed(trackID: id, UserFacingError.message(error))
            }
        }
    }

    public func retry() {
        guard !invalidated, let id = activeTrackID else { return }
        load(for: id, forceRefresh: true)
    }

    public func clearCache() {
        memoryCache.removeAll()
        memoryOrder.removeAll()
        cache?.clearAll()
        resetToIdle()
    }

    /// Permanently disables this model on sign-out so late responses or disappearing views cannot refill state.
    public func invalidate() {
        invalidated = true
        memoryCache.removeAll()
        memoryOrder.removeAll()
        resetToIdle()
    }

    private func resetToIdle() {
        cancelPendingWork()
        activeTrackID = nil
        state = .idle
    }

    private func cancelPendingWork() {
        task?.cancel()
        task = nil
        generation += 1
    }

    private func touchMemoryOrder(_ trackID: String) {
        memoryOrder.removeAll { $0 == trackID }
        memoryOrder.append(trackID)
    }

    private func remember(_ entry: CachedEntry, for trackID: String) {
        memoryCache[trackID] = entry
        touchMemoryOrder(trackID)
        while memoryOrder.count > Self.maxMemoryEntries {
            let evicted = memoryOrder.removeFirst()
            memoryCache.removeValue(forKey: evicted)
        }
    }
}
