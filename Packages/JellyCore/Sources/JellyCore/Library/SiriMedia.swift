import Foundation

/// Framework-free catalog matching for Siri. Ambiguous names remain choices for Siri to clarify.
public enum SiriMediaSelection: Sendable {
    public enum Kind: Sendable { case song, album, artist, playlist }
    case song(Track), album(Album), artist(Artist), playlist(Playlist)

    public var kind: Kind {
        switch self { case .song: .song; case .album: .album; case .artist: .artist; case .playlist: .playlist }
    }
    public var title: String {
        switch self { case .song(let v): v.title; case .album(let v): v.title; case .artist(let v): v.name; case .playlist(let v): v.name }
    }
    public var artist: String? {
        switch self { case .song(let v): v.artistName; case .album(let v): v.artistName; case .artist(let v): v.name; case .playlist: nil }
    }
    public var request: PlaybackRequest {
        switch self { case .song(let v): .track(v); case .album(let v): .album(v); case .artist(let v): .artist(v); case .playlist(let v): .playlist(v) }
    }

    public func request(shuffled: Bool) -> PlaybackRequest {
        guard shuffled else { return request }
        switch self {
        case .song: return request
        case .album(let album): return .shuffledCollection(.album(album))
        case .artist(let artist): return .shuffledCollection(.artist(artist))
        case .playlist(let playlist): return .shuffledCollection(.playlist(playlist))
        }
    }

    public static func matches(in results: SearchResults, name: String, kind: Kind?, artist: String?, album: String? = nil) -> [Self] {
        let all = results.tracks.map(Self.song) + results.albums.map(Self.album)
            + results.artists.map(Self.artist) + results.playlists.map(Self.playlist)
        let filtered = all.filter { item in
            guard kind == nil || item.kind == kind else { return false }
            if let artist, !artist.isEmpty, !item.artistNames.contains(where: { key($0) == key(artist) }) { return false }
            if let album, !album.isEmpty {
                guard case .song(let track) = item, key(track.album?.name ?? "") == key(album) else { return false }
            }
            return true
        }
        let exact = filtered.filter { key($0.title) == key(name) }
        return Array((exact.isEmpty ? filtered : exact).prefix(5))
    }

    private var artistNames: [String] {
        switch self {
        case .song(let track): track.artists.map(\.name) + [track.artistName] + [track.albumArtistName].compactMap { $0 }
        case .album(let album): album.artists.map(\.name) + [album.artistName]
        case .artist(let artist): [artist.name]
        case .playlist: []
        }
    }

    private static func key(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }
}
