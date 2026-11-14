import Foundation

extension LibraryEntry {
    public var name: String {
        switch self { case .track(let x): x.title; case .album(let x): x.title; case .artist(let x): x.name; case .playlist(let x): x.name; case .genre(let x): x.name }
    }
    func settingFavorite(_ value: Bool) -> LibraryEntry {
        switch self {
        case .track(let x): .track(x.settingFavorite(value))
        case .album(let x): .album(Album(id: x.id, title: x.title, artistName: x.artistName, artists: x.artists, year: x.year,
                                      trackCount: x.trackCount, duration: x.duration, genres: x.genres, isFavorite: value, image: x.image))
        case .artist(let x): .artist(Artist(id: x.id, name: x.name, albumCount: x.albumCount, trackCount: x.trackCount, genres: x.genres, isFavorite: value, image: x.image))
        case .playlist(let x): .playlist(Playlist(id: x.id, name: x.name, trackCount: x.trackCount, duration: x.duration, isFavorite: value, image: x.image))
        case .genre: self
        }
    }
    var rawID: String {
        switch self { case .track(let x): x.id; case .album(let x): x.id; case .artist(let x): x.id; case .playlist(let x): x.id; case .genre(let x): x.id }
    }
    var isFavorite: Bool {
        switch self { case .track(let x): x.isFavorite; case .album(let x): x.isFavorite; case .artist(let x): x.isFavorite; case .playlist(let x): x.isFavorite; case .genre: false }
    }
    var genres: [String] { switch self { case .track(let x): x.genres; case .album(let x): x.genres; case .artist(let x): x.genres; default: [] } }
    var year: Int { switch self { case .track(let x): x.year ?? 0; case .album(let x): x.year ?? 0; default: 0 } }
    var playCount: Int { track?.playCount ?? 0 }
    var seconds: Double { switch self { case .track(let x): x.duration; case .album(let x): x.duration ?? 0; case .playlist(let x): x.duration ?? 0; default: 0 } }
    var artistKey: String { switch self { case .track(let x): x.artistName; case .album(let x): x.artistName; default: name } }
    var albumKey: String { track?.album?.name ?? name }
}
