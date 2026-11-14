import Foundation
import Observation

/// One value fetched once for a screen (an album's songs, an artist's page), with the states a screen needs: loading,
/// loaded, failed and retry. An answer that arrives after `invalidate()` is discarded, even when the request itself
/// ignored its cancellation.
@MainActor @Observable
public final class Loadable<Value: Sendable> {
    public enum Phase: Equatable { case idle, loading, loaded, failed }

    public private(set) var phase: Phase = .idle
    public private(set) var value: Value?

    @ObservationIgnored private let fetch: @Sendable () async throws -> Value
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var isActive = true

    public init(fetch: @escaping @Sendable () async throws -> Value) {
        self.fetch = fetch
    }

    /// Loads once. Calling it again while loading waits for the same request; once loaded it does nothing.
    public func loadIfNeeded() async {
        guard isActive else { return }
        if phase == .loaded { return }
        await load()
    }

    /// Fetches again (retry, pull to refresh). The previous value stays visible until the new one arrives, and stays
    /// if the new request fails.
    public func reload() async {
        guard isActive else { return }
        await load(forceRefresh: true)
    }

    private func load(forceRefresh: Bool = false) async {
        if let task { await task.value; return }
        let current = generation
        if value == nil { phase = .loading }
        let fetch = fetch
        let request = Task { @MainActor [weak self] in
            do {
                let result = try await LibraryCachePolicy.$refresh.withValue(forceRefresh) { try await fetch() }
                guard let self, self.generation == current, self.isActive else { return }
                self.value = result
                self.phase = .loaded
            } catch {
                guard let self, self.generation == current, self.isActive, !(error is CancellationError) else { return }
                self.phase = self.value == nil ? .failed : .loaded
            }
        }
        task = request
        await request.value
        if generation == current { task = nil }
    }

    /// Ends this screen's data (sign-out): nothing already in flight may land afterwards.
    public func invalidate() {
        isActive = false
        generation += 1
        task?.cancel()
        task = nil
        value = nil
        phase = .idle
    }
}

/// What an artist's page shows: the songs they are most played for and their albums. The two are fetched
/// independently, so one failing does not hide the other.
public struct ArtistContent: Codable, Sendable, Equatable {
    public var topTracks: [Track]
    public var albums: [Album]
    public var topTracksFailed: Bool
    public var albumsFailed: Bool

    public init(topTracks: [Track] = [], albums: [Album] = [], topTracksFailed: Bool = false, albumsFailed: Bool = false) {
        self.topTracks = topTracks
        self.albums = albums
        self.topTracksFailed = topTracksFailed
        self.albumsFailed = albumsFailed
    }

    /// True when the artist has something to show.
    public var hasContent: Bool { !topTracks.isEmpty || !albums.isEmpty }
}

/// The reads the detail screens need, as closures so screens and previews do not depend on the network client.
public struct DetailsProvider: Sendable {
    public let albumTracks: @Sendable (Album) async throws -> [Track]
    public let artistContent: @Sendable (Artist) async throws -> ArtistContent
    public let playlistTracks: @Sendable (Playlist) async throws -> [Track]

    public init(
        albumTracks: @escaping @Sendable (Album) async throws -> [Track],
        artistContent: @escaping @Sendable (Artist) async throws -> ArtistContent,
        playlistTracks: @escaping @Sendable (Playlist) async throws -> [Track]
    ) {
        self.albumTracks = albumTracks
        self.artistContent = artistContent
        self.playlistTracks = playlistTracks
    }

    /// Backed by the server.
    public static func live(_ library: LibraryClient) -> DetailsProvider {
        DetailsProvider(
            albumTracks: { try await library.albumTracks(albumID: $0.id) },
            artistContent: { try await library.artistContent(artistID: $0.id) },
            playlistTracks: { try await library.playlistTracks(playlistID: $0.id) })
    }
}
