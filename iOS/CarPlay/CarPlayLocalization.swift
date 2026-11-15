import JellyCore

extension CarPlayIndexKind {
    @MainActor var localizedTitle: String { self == .artists ? L10n.text("Artists") : L10n.text("Albums") }
}
extension CarPlayList {
    @MainActor var localizedTitle: String {
        switch self {
        case .artists: L10n.text("Artists")
        case .albums: L10n.text("Albums")
        case .playlists: L10n.text("Playlists")
        case .index(let kind, _): L10n.text("\(kind.localizedTitle) A–Z")
        case .letter(let kind, let letter): "\(kind.localizedTitle) · \(letter)"
        // These names belong to the server, even when they happen to match an app label.
        case .artist(let artist): artist.name
        case .album(let album): album.title
        case .playlist(let playlist): playlist.name
        }
    }
}
extension CarPlayRow {
    @MainActor var localizedTitle: String { symbol == nil ? title : L10n.key(title) }
    @MainActor var localizedSubtitle: String? {
        switch action {
        case .open(.artist(let artist)):
            artist.albumCount.map { L10n.text("\($0) albums") }
        case .open(.playlist(let playlist)):
            playlist.trackCount.map { L10n.text("\($0) songs") }
        default:
            symbol == nil ? subtitle : subtitle.map { L10n.key($0) }
        }
    }
}
