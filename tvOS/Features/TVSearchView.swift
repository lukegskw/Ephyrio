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
                    if model.recents.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "magnifyingglass")
                                .font(.title3)
                                .foregroundStyle(Theme.muted)
                                .accessibilityHidden(true)
                            Text(L10n.text("Search your music"))
                                .font(.headline)
                                .foregroundStyle(Theme.text)
                            Text(L10n.text("Find songs, albums, artists and playlists."))
                                .font(.callout)
                                .foregroundStyle(Theme.muted)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 70)
                        .padding(.top, 48)
                        .accessibilityIdentifier("tv.search.prompt")
                    } else {
                        VStack(alignment: .leading, spacing: 18) {
                            HStack(alignment: .center) {
                                Text(L10n.text("Recent searches"))
                                    .font(.headline)
                                    .foregroundStyle(Theme.muted)
                                Spacer()
                                Button(L10n.text("Clear")) { model.clearRecents() }
                                    .jellyCompactButton()
                                    .accessibilityIdentifier("tv.search.clearRecents")
                            }
                            .padding(.horizontal, 70)
                            ScrollView(.horizontal) {
                                LazyHStack(spacing: 20) {
                                    ForEach(Array(model.recents.enumerated()), id: \.element) { index, term in
                                        Button {
                                            model.useRecent(term)
                                        } label: {
                                            HStack(spacing: 12) {
                                                Image(systemName: "clock.arrow.circlepath")
                                                    .font(.callout)
                                                    .opacity(0.75)
                                                Text(term)
                                                    .lineLimit(1)
                                            }
                                        }
                                        .jellySecondaryButton()
                                        .accessibilityIdentifier("tv.search.recent.\(index)")
                                    }
                                }
                                .padding(.horizontal, 70)
                                .padding(.vertical, 16)
                            }
                            .scrollClipDisabled()
                            .focusSection()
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
