#if DEBUG
import Foundation
import JellyCore

/// A silent search over a few fixed items, for previews and UI tests (no server). `--search-recents` starts with two
/// recent searches. Answers take 120 ms so the debounce and the loading state are really exercised.
enum SearchPreviewData {
    @MainActor
    static func model() -> SearchModel {
        let arguments = ProcessInfo.processInfo.arguments
        let store = InMemoryRecentSearches(arguments.contains("--search-recents") ? ["Ember", "Nova"] : [])
        let tracks = ComponentPreviewData.tracks, albums = ComponentPreviewData.albums, artists = ComponentPreviewData.artists
        let model = SearchModel(store: store) { term in
            try await Task.sleep(for: .milliseconds(120))
            func hit(_ text: String) -> Bool { text.localizedCaseInsensitiveContains(term) }
            return SearchResults(
                tracks: tracks.filter { hit($0.title) || hit($0.artistName) },
                albums: albums.filter { hit($0.title) || hit($0.artistName) },
                artists: artists.filter { hit($0.name) },
                playlists: [Playlist(id: "pl-nova", name: "Nova Favorites", trackCount: 12),
                            Playlist(id: "pl-night", name: "Late Night Drive", trackCount: 20)].filter { hit($0.name) })
        }
        if StoreCaptureMode.isActive && StoreCaptureMode.scene == "search" { model.setQuery("Nova"); model.submit() }
        return model
    }
}
#endif
