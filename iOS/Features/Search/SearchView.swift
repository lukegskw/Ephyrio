import SwiftUI
import JellyCore

/// The Search tab: recent searches while the field is empty, then results grouped as Songs, Albums, Artists and Playlists.
/// Typing asks the server after a short pause (see `SearchModel`); the keyboard's Search key asks at once.
struct SearchView: View {
    let model: SearchModel
    let player: PlayerEngine
    let play: (PlaybackRequest) -> Void

    var body: some View {
        content
            .searchable(text: Binding(get: { model.query }, set: { model.setQuery($0) }),
                        placement: .navigationBarDrawer(displayMode: .always), prompt: "Songs, albums, artists")
            .onSubmit(of: .search) { model.submit() }
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .scrollDismissesKeyboard(.interactively)
    }

    private var trimmed: String { model.query.trimmingCharacters(in: .whitespacesAndNewlines) }

    @ViewBuilder
    private var content: some View {
        if trimmed.isEmpty {
            recents
        } else {
            switch model.phase {
            case .idle, .searching where model.results.isEmpty:
                ProgressView("Searching…").frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("search.loading")
            case .failed:
                ContentUnavailableView {
                    Label("Couldn't search", systemImage: "wifi.exclamationmark")
                } description: {
                    Text("Check your connection and try again.")
                } actions: {
                    Button("Retry") { model.retry() }.buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("search.retry")
                }
            default:
                if model.results.isEmpty {
                    ContentUnavailableView.search(text: trimmed).accessibilityIdentifier("search.empty")
                } else {
                    results
                }
            }
        }
    }

    // MARK: Recent searches

    @ViewBuilder
    private var recents: some View {
        if model.recents.isEmpty {
            ContentUnavailableView {
                Label("Search your music", systemImage: "magnifyingglass").foregroundStyle(Theme.text)
            } description: {
                Text("Find songs, albums, artists and playlists.").foregroundStyle(Theme.muted)
            }
            .accessibilityIdentifier("search.prompt")
        } else {
            List {
                Section {
                    ForEach(Array(model.recents.enumerated()), id: \.element) { index, term in
                        Button { model.useRecent(term) } label: {
                            Label(term, systemImage: "clock.arrow.circlepath")
                                .foregroundStyle(Theme.text)
                        }
                        .accessibilityIdentifier("search.recent.\(index)")
                        .listRowBackground(Theme.ink)
                        .swipeActions { Button("Remove", role: .destructive) { model.removeRecent(term) } }
                    }
                } header: {
                    HStack {
                        Text("Recent searches").font(.headline).foregroundStyle(Theme.text).textCase(nil)
                        Spacer()
                        Button("Clear") { model.clearRecents() }
                            .font(.subheadline).foregroundStyle(Theme.accent).textCase(nil)
                            .accessibilityIdentifier("search.clearRecents")
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .accessibilityIdentifier("search.recents")
        }
    }

    // MARK: Results

    private var results: some View {
        let found = model.results
        return List {
            if !found.tracks.isEmpty {
                section("Songs") {
                    ForEach(Array(found.tracks.enumerated()), id: \.element.id) { index, track in
                        Button {
                            model.rememberCurrentQuery()
                            play(.tracks(found.tracks, startingAt: index, shuffled: false))
                        } label: {
                            TrackRow(track: track, isCurrent: player.currentTrack?.id == track.id, isPlaying: player.isPlaying)
                        }
                        .accessibilityLabel("Play \(track.title) by \(track.artistName)")
                        .accessibilityIdentifier("search.song.\(track.id)")
                        .trackMenu(track)
                        .styled()
                    }
                }
            }
            if !found.albums.isEmpty {
                section("Albums") {
                    ForEach(found.albums) { album in
                        NavigationLink(value: album) { LibraryRow(album: album) }
                            .accessibilityLabel("Open album \(album.title) by \(album.artistName)")
                            .accessibilityIdentifier("search.album.\(album.id)")
                            .albumMenu(album)
                            .styled()
                    }
                }
            }
            if !found.artists.isEmpty {
                section("Artists") {
                    ForEach(found.artists) { artist in
                        NavigationLink(value: artist) { LibraryRow(artist: artist) }
                            .accessibilityLabel("Open artist \(artist.name)")
                            .accessibilityIdentifier("search.artist.\(artist.id)")
                            .artistMenu(artist)
                            .styled()
                    }
                }
            }
            if !found.playlists.isEmpty {
                section("Playlists") {
                    ForEach(found.playlists) { playlist in
                        NavigationLink(value: playlist) { LibraryRow(playlist: playlist) }
                            .accessibilityLabel("Open playlist \(playlist.name)")
                            .accessibilityIdentifier("search.playlist.\(playlist.id)")
                            .playlistMenu(playlist)
                            .styled()
                    }
                }
            }
            if found.failedKinds > 0 {
                Text("Some results could not be loaded.").font(.footnote).foregroundStyle(Theme.muted)
                    .listRowBackground(Theme.ink)
                    .accessibilityIdentifier("search.partial")
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .accessibilityIdentifier("search.results")
        // Opening an album, artist or playlist leaves this list: the words that found it are worth keeping. (A gesture
        // added to the NavigationLink itself stopped it from navigating.)
        .onDisappear { model.rememberCurrentQuery() }
    }

    private func section<Rows: View>(_ title: String, @ViewBuilder rows: () -> Rows) -> some View {
        Section {
            rows()
        } header: {
            Text(title).font(.headline).foregroundStyle(Theme.text).textCase(nil)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

private extension View {
    func styled() -> some View {
        listRowBackground(Theme.ink).listRowSeparatorTint(Theme.line)
    }
}
