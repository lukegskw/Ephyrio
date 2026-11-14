import Foundation

/// What a menu can queue: songs it already has, or a collection the shell loads first.
public enum EnqueueSource: Sendable {
    case tracks([Track])
    case album(Album)
    case playlist(Playlist)
    /// The artist's most played songs.
    case artist(Artist)
}

/// Everything a screen can ask the shell to start playing. The shell loads what is needed (it may be a network
/// request) and checks that the session is still the same before touching the player.
public enum PlaybackRequest: Sendable {
    case track(Track)
    case album(Album)
    case playlist(Playlist)
    /// Plays the artist's most played songs (a car list has no artist page to open).
    case artist(Artist)
    case artistMix(Artist)
    /// An artist radio that begins with one of the artist's own songs and goes on with the server's mix.
    case artistRadio(Artist, firstSong: Track)
    /// The track at `index` of a library list, followed by the rows after it (the list's own order).
    case libraryTrack(PagedList, index: Int)
    /// An explicit selection, including rows whose pages have not loaded yet.
    case librarySelection(PagedList, indices: [Int], shuffled: Bool)
    /// Songs a screen already has (an album, a playlist, an artist's top songs). `startingAt` nil with `shuffled` starts anywhere.
    case tracks([Track], startingAt: Int?, shuffled: Bool)
    case playNext([Track])
    case addToQueue([Track])
    /// Load the whole collection and choose its first song from a shuffled order.
    case shuffledCollection(EnqueueSource)
    /// Queue a collection (loaded first) right after the current song, or at the end.
    case enqueue(EnqueueSource, next: Bool)
}

extension PlaybackRequest {
    /// Resolves a request and dispatches it to the one player. Re-checks ownership after every asynchronous load.
    @MainActor
    public func perform(on player: PlayerEngine, using library: LibraryClient,
                        isCurrent: @MainActor () -> Bool) async throws -> Bool {
        guard isCurrent() else { throw CancellationError() }
        let tracks: [Track]
        switch self {
        case .track(let track): tracks = [track]
        case .album(let album): tracks = try await library.albumTracks(albumID: album.id)
        case .playlist(let playlist): tracks = try await library.playlistTracks(playlistID: playlist.id)
        case .artist(let artist): tracks = try await library.artistTopTracks(artistID: artist.id, limit: 20)
        case .artistMix(let artist):
            async let mix = library.instantMix(itemID: artist.id)
            async let own = try? library.artistTopTracks(artistID: artist.id, limit: 1)
            let seed = await own?.first
            let rest = try await mix
            tracks = seed.map { first in [first] + rest.filter { $0.id != first.id } } ?? rest
        case .artistRadio(let artist, let first):
            tracks = [first] + (try await library.instantMix(itemID: artist.id)).filter { $0.id != first.id }
        case .tracks(let songs, _, _), .playNext(let songs), .addToQueue(let songs): tracks = songs
        case .enqueue(let source, _), .shuffledCollection(let source):
            switch source {
            case .tracks(let songs): tracks = songs
            case .album(let album): tracks = try await library.albumTracks(albumID: album.id)
            case .playlist(let playlist): tracks = try await library.playlistTracks(playlistID: playlist.id)
            case .artist(let artist): tracks = try await library.artistTopTracks(artistID: artist.id, limit: 20)
            }
        case .libraryTrack(let list, let index):
            tracks = try await list.items(from: index, count: 100).compactMap(\.track)
        case .librarySelection(let list, let indices, _):
            tracks = try await list.items(at: indices).compactMap(\.track)
        }
        try Task.checkCancellation()
        guard isCurrent() else { throw CancellationError() }
        guard !tracks.isEmpty else { return false }
        switch self {
        case .tracks(_, let index, let shuffled):
            player.play(tracks, startingAt: shuffled ? nil : index, shuffled: shuffled)
        case .shuffledCollection: player.play(tracks, shuffled: true)
        case .librarySelection(_, _, let shuffled): player.play(tracks, startingAt: shuffled ? nil : 0, shuffled: shuffled)
        case .playNext: player.playNext(tracks)
        case .addToQueue: player.addToQueue(tracks)
        case .enqueue(_, let next): next ? player.playNext(tracks) : player.addToQueue(tracks)
        case .track, .album, .playlist, .artist, .artistMix, .artistRadio, .libraryTrack: player.play(tracks)
        }
        return true
    }

    public var replacesQueue: Bool {
        switch self {
        case .playNext, .addToQueue, .enqueue: false
        default: true
        }
    }
}

