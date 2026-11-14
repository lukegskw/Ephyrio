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
                    Text("Find songs, albums, artists and playlists.").font(.title2).padding(.horizontal, 70)
                    if !model.recents.isEmpty {
                        HStack {
                            Text("Recent searches").font(.title2.bold())
                            Spacer()
                            Button("Clear") { model.clearRecents() }
                        }.padding(.horizontal, 70)
                        ForEach(model.recents, id: \.self) { term in
                            Button(term) { model.useRecent(term) }.padding(.horizontal, 70)
                        }
                    }
                } else {
                    if model.phase == .searching { ProgressView("Searching…").padding(.horizontal, 70) }
                    if model.phase == .failed || model.results.failedKinds > 0 {
                        HStack(spacing: 40) {
                            Text(model.phase == .failed ? "Couldn't search your music." : "Some results couldn't load.")
                            Button("Retry") { model.retry() }
                        }.padding(.horizontal, 70)
                    }
                    if model.phase == .results && model.results.isEmpty {
                        ContentUnavailableView.search(text: model.query)
                    }
                    TVShelf(title: "Songs", entries: model.results.tracks.map(LibraryEntry.track), request: rememberAndPlay)
                    TVShelf(title: "Albums", entries: model.results.albums.map(LibraryEntry.album), request: rememberAndPlay)
                    TVShelf(title: "Artists", entries: model.results.artists.map(LibraryEntry.artist), request: rememberAndPlay)
                    TVShelf(title: "Playlists", entries: model.results.playlists.map(LibraryEntry.playlist), request: rememberAndPlay)
                }
            }.padding(.vertical, 40)
        }
        .navigationTitle("Search")
        .searchable(text: Binding(get: { model.query }, set: { model.setQuery($0) }), prompt: "Search music")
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
