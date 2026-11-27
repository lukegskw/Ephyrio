import SwiftUI
import JellyCore

/// Native tvOS text entry supplies the system keyboard and dictation when the device supports it.
struct TVSearchView: View {
    let model: SearchModel
    let request: (PlaybackRequest) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                if model.phase == .idle {
                    Text(L10n.text("Find songs, albums, artists and playlists.")).font(.title2).padding(.horizontal, 70)
                    if !model.recents.isEmpty {
                        HStack {
                            Text(L10n.text("Recent searches")).font(.title2.bold())
                            Spacer()
                            Button(L10n.text("Clear")) { model.clearRecents() }.jellySecondaryButton()
                        }.padding(.horizontal, 70)
                        ForEach(model.recents, id: \.self) { term in
                            Button(term) { model.useRecent(term) }.jellySecondaryButton().padding(.horizontal, 70)
                        }
                    }
                } else {
                    if model.phase == .searching { ProgressView(L10n.text("Searching…")).padding(.horizontal, 70) }
                    if model.phase == .failed || model.results.failedKinds > 0 {
                        HStack(spacing: 40) {
                            Text(model.phase == .failed ? L10n.text("Couldn't search your music.") : L10n.text("Some results couldn't load."))
                            Button(L10n.text("Retry")) { model.retry() }.jellySecondaryButton()
                        }.padding(.horizontal, 70)
                    }
                    if model.phase == .results && model.results.isEmpty {
                        ContentUnavailableView.search(text: model.query)
                    }
                    TVShelf(title: L10n.text("Songs"), entries: model.results.tracks.map(LibraryEntry.track), request: rememberAndPlay)
                    TVShelf(title: L10n.text("Albums"), entries: model.results.albums.map(LibraryEntry.album), request: rememberAndPlay)
                    TVShelf(title: L10n.text("Artists"), entries: model.results.artists.map(LibraryEntry.artist), request: rememberAndPlay)
                    TVShelf(title: L10n.text("Playlists"), entries: model.results.playlists.map(LibraryEntry.playlist), request: rememberAndPlay)
                }
            }.padding(.vertical, 40)
        }
        .searchable(text: Binding(get: { model.query }, set: { model.setQuery($0) }), prompt: L10n.text("Search music"))
        .onSubmit(of: .search) { model.submit() }
        .onDisappear {
            if !model.results.isEmpty { model.rememberCurrentQuery() }
        }
    }

    private func rememberAndPlay(_ request: PlaybackRequest) {
        model.rememberCurrentQuery()
        self.request(request)
    }
}
