import JellyCore

extension LibrarySort.Field {
    var menuTitle: String {
        switch self {
        case .name: "Name"
        case .dateAdded: "Date added"
        case .year: "Year"
        case .playCount: "Play count"
        case .artist: "Artist"
        case .album: "Album"
        case .duration: "Time"
        case .favorite: "Favorite"
        }
    }
}

extension LibrarySort {
    /// What the sort bar says: the order in words a person uses, not the field and a direction.
    var title: String {
        switch field {
        case .name: descending ? "Z–A" : "A–Z"
        case .dateAdded: descending ? "Recently added" : "Oldest first"
        case .year: descending ? "Newest first" : "Oldest first"
        case .playCount: descending ? "Most played" : "Least played"
        case .artist: descending ? "Artist Z–A" : "Artist A–Z"
        case .album: descending ? "Album Z–A" : "Album A–Z"
        case .duration: descending ? "Longest first" : "Shortest first"
        case .favorite: descending ? "Favorites first" : "Favorites last"
        }
    }
}

extension LibraryModel.Segment {
    var title: String {
        switch self {
        case .playlists: "Playlists"
        case .artists: "Artists"
        case .albums: "Albums"
        case .tracks: "Songs"
        case .genres: "Genres"
        case .favorites: "Favorites"
        }
    }
}

extension LibraryModel.FavoriteKind {
    var title: String {
        switch self {
        case .songs: "Songs"
        case .albums: "Albums"
        case .artists: "Artists"
        }
    }
}
