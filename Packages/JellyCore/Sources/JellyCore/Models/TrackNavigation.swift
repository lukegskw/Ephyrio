import Foundation

extension Track {
    /// The album of this song as much as the song knows of it, for "Go to album". The cover is the album's own picture
    /// (a song's own artwork can differ), found by the album id: without it the screen showed a bare placeholder.
    public var albumForNavigation: Album? {
        guard let album else { return nil }
        return Album(id: album.id, title: album.name, artistName: albumArtistName ?? artistName, artists: artists,
                     image: ImageRef(itemID: album.id))
    }

    /// The artists of this song, for "Go to artist", each with the picture the server keeps under the artist's id.
    public var artistsForNavigation: [Artist] {
        artists.map { Artist(id: $0.id, name: $0.name, image: ImageRef(itemID: $0.id)) }
    }
}
