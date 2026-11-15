import JellyCore

extension LibrarySort.Field {
    @MainActor var menuTitle: String {
        switch self {
        case .name: L10n.text("Name")
        case .dateAdded: L10n.text("Date added")
        case .year: L10n.text("Year")
        case .playCount: L10n.text("Play count")
        case .artist: L10n.text("Artist")
        case .album: L10n.text("Album")
        case .duration: L10n.text("Time")
        case .favorite: L10n.text("Favorite")
        }
    }
}

extension LibrarySort {
    /// What the sort bar says: the order in words a person uses, not the field and a direction.
    @MainActor var title: String {
        switch field {
        case .name: descending ? L10n.text("Z–A") : L10n.text("A–Z")
        case .dateAdded: descending ? L10n.text("Recently added") : L10n.text("Oldest first")
        case .year: descending ? L10n.text("Newest first") : L10n.text("Oldest first")
        case .playCount: descending ? L10n.text("Most played") : L10n.text("Least played")
        case .artist: descending ? L10n.text("Artist Z–A") : L10n.text("Artist A–Z")
        case .album: descending ? L10n.text("Album Z–A") : L10n.text("Album A–Z")
        case .duration: descending ? L10n.text("Longest first") : L10n.text("Shortest first")
        case .favorite: descending ? L10n.text("Favorites first") : L10n.text("Favorites last")
        }
    }
}

extension LibraryModel.Segment {
    @MainActor var title: String {
        switch self {
        case .playlists: L10n.text("Playlists")
        case .artists: L10n.text("Artists")
        case .albums: L10n.text("Albums")
        case .tracks: L10n.text("Songs")
        case .genres: L10n.text("Genres")
        case .favorites: L10n.text("Favorites")
        }
    }
}

extension LibraryModel.FavoriteKind {
    @MainActor var title: String {
        switch self {
        case .songs: L10n.text("Songs")
        case .albums: L10n.text("Albums")
        case .artists: L10n.text("Artists")
        }
    }
}
