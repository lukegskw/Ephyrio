import SwiftUI
import JellyCore

/// Fixed-size labels keep the layout stable while the shared artwork cache fills them.
struct TVMediaLabel: View {
    let entry: LibraryEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ArtworkView(image: entry.tvImage, cornerRadius: 14, placeholderSymbol: entry.tvSymbol)
                .frame(width: 220, height: 220)
            Text(entry.tvTitle).font(.headline).lineLimit(1)
            Text(entry.tvSubtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }.frame(width: 220, height: 340, alignment: .topLeading).padding(12)
    }
}

struct TVMediaLink: View {
    let entry: LibraryEntry
    let request: (PlaybackRequest) -> Void
    var body: some View {
        Group {
            switch entry {
            case .track(let track): Button { request(.track(track)) } label: { TVMediaLabel(entry: entry) }
            case .genre(let genre):
                NavigationLink(value: TVRoute.library(LibraryContent(kind: .albums, genreID: genre.id))) { TVMediaLabel(entry: entry) }
            default: NavigationLink(value: TVRoute.item(entry)) { TVMediaLabel(entry: entry) }
            }
        }
        .buttonStyle(.card)
        .accessibilityIdentifier("tv.item.\(entry.id)")
    }
}

struct TVShelf: View {
    let title: String
    let entries: [LibraryEntry]
    let request: (PlaybackRequest) -> Void
    var body: some View {
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 24) {
                Text(title).font(.title2.bold()).padding(.horizontal, 70)
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 36) {
                        ForEach(entries) { TVMediaLink(entry: $0, request: request) }
                    }.padding(.horizontal, 70).padding(.vertical, 24)
                }.scrollClipDisabled().focusSection()
            }
        }
    }
}

struct TVHomeView: View {
    let model: HomeModel
    let request: (PlaybackRequest) -> Void
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                HStack {
                    Text(L10n.text("Your music")).font(.largeTitle.bold())
                    Spacer()
                    Button(L10n.text("Refresh")) { Task { await model.refresh() } }
                }.padding(.horizontal, 70)
                if let feed = model.snapshot, !feed.isEmpty {
                    TVShelf(title: L10n.text("Recently Played"), entries: feed.recentlyPlayed.map(LibraryEntry.track), request: request)
                    TVShelf(title: L10n.text("Recently Added"), entries: feed.recentlyAdded.map(LibraryEntry.album), request: request)
                    TVShelf(title: L10n.text("Favorites"), entries: feed.favorites.map { favorite in
                        switch favorite { case .track(let t): .track(t); case .album(let a): .album(a); case .artist(let a): .artist(a) }
                    }, request: request)
                    TVShelf(title: L10n.text("Your Artists"), entries: feed.artists.map(LibraryEntry.artist), request: request)
                    if !feed.mixes.isEmpty {
                        VStack(alignment: .leading, spacing: 24) {
                            Text(L10n.text("Made for You")).font(.title2.bold()).padding(.horizontal, 70)
                            ScrollView(.horizontal) {
                                LazyHStack(spacing: 36) {
                                    ForEach(feed.mixes) { artist in
                                        Button { request(.artistMix(artist)) } label: { TVMediaLabel(entry: .artist(artist)) }
                                            .buttonStyle(.card)
                                    }
                                }.padding(.horizontal, 70).padding(.vertical, 24)
                            }.scrollClipDisabled().focusSection()
                        }
                    }
                    TVShelf(title: L10n.text("Explore Your Albums"), entries: feed.randomAlbums.map(LibraryEntry.album), request: request)
                } else if model.isRefreshing { ProgressView(L10n.text("Loading your music…")).padding(70) }
                else { Text(model.failedSections.isEmpty ? L10n.text("Your library is empty.") : L10n.text("Couldn't load Home. Choose Refresh to retry.")).padding(70) }
                if !model.failedSections.isEmpty, model.snapshot?.isEmpty == false {
                    Text(L10n.text("Some shelves couldn't refresh. Cached music is still available.")).foregroundStyle(Theme.muted).padding(.horizontal, 70)
                }
            }.padding(.vertical, 40)
        }.task { await model.loadIfNeeded() }
    }
}

struct TVLibraryView: View {
    var body: some View {
        List {
            ForEach(LibraryKind.allCases, id: \.self) { kind in
                NavigationLink(L10n.key(kind.rawValue.capitalized), value: TVRoute.library(LibraryContent(kind: kind)))
                    .accessibilityIdentifier("tv.library.\(kind.rawValue)")
            }
            NavigationLink(L10n.text("Favorite Songs"), value: TVRoute.library(LibraryContent(kind: .tracks, favoritesOnly: true)))
        }
    }
}

struct TVLibraryPage: View {
    let model: LibraryModel
    let content: LibraryContent
    let request: (PlaybackRequest) -> Void
    private var list: PagedList { model.list(for: content) }
    var body: some View {
        ScrollView {
            if list.phase == .failed {
                VStack { Text(L10n.text("Couldn't load your library.")); Button(L10n.text("Retry")) { list.retry() } }.padding(70)
            } else if list.isEmpty { Text(L10n.text("Nothing here yet")).font(.title).padding(70) }
            else if list.totalCount == 0 { ProgressView(L10n.text("Loading…")).padding(70) }
            else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 245, maximum: 300), spacing: 36)], spacing: 44) {
                    ForEach(0..<list.totalCount, id: \.self) { index in
                        Group {
                            if let entry = list.item(at: index) {
                                if case .track = entry {
                                    Button { request(.libraryTrack(list, index: index)) } label: { TVMediaLabel(entry: entry) }
                                        .buttonStyle(.card).accessibilityIdentifier("tv.item.\(entry.id)")
                                } else { TVMediaLink(entry: entry, request: request) }
                            } else if case .empty = list.slot(at: index) {
                                Text(L10n.text("Unavailable item")).frame(width: 244, height: 364)
                            } else {
                                Button(list.failedPages.contains(index / list.pageSize) ? L10n.text("Retry loading") : L10n.text("Loading…")) { list.retry() }
                                    .frame(width: 244, height: 364)
                            }
                        }.onAppear { list.willDisplay(index: index) }
                    }
                }.focusSection().padding(70)
            }
        }.navigationTitle(content.favoritesOnly ? L10n.text("Favorites") : L10n.key(content.kind.rawValue.capitalized))
            .task(id: ObjectIdentifier(list)) { list.loadIfNeeded() }
    }
}

private struct TVDetailContent: Sendable { let tracks: [Track]; let albums: [Album]; let partialFailure: Bool }

struct TVDetailView: View {
    let entry: LibraryEntry
    let request: (PlaybackRequest) -> Void
    @State private var content: Loadable<TVDetailContent>
    init(entry: LibraryEntry, provider: DetailsProvider, request: @escaping (PlaybackRequest) -> Void) {
        self.entry = entry
        self.request = request
        _content = State(initialValue: Loadable {
            switch entry {
            case .album(let album): return TVDetailContent(tracks: try await provider.albumTracks(album), albums: [], partialFailure: false)
            case .playlist(let playlist): return TVDetailContent(tracks: try await provider.playlistTracks(playlist), albums: [], partialFailure: false)
            case .artist(let artist):
                let found = try await provider.artistContent(artist)
                return TVDetailContent(tracks: found.topTracks, albums: found.albums, partialFailure: found.albumsFailed || found.topTracksFailed)
            default: return TVDetailContent(tracks: [], albums: [], partialFailure: false)
            }
        })
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                HStack(spacing: 50) {
                    ArtworkView(image: entry.tvImage).frame(width: 300, height: 300)
                    VStack(alignment: .leading, spacing: 24) {
                        Text(entry.tvTitle).font(.largeTitle.bold())
                        Text(entry.tvSubtitle).foregroundStyle(Theme.muted)
                        if let value = content.value, !value.tracks.isEmpty {
                            HStack(spacing: 30) {
                                Button(L10n.text("Play"), systemImage: "play.fill") { request(.tracks(value.tracks, startingAt: 0, shuffled: false)) }
                                    .accessibilityIdentifier("tv.detail.play")
                                Button(L10n.text("Shuffle"), systemImage: "shuffle") { request(.tracks(value.tracks, startingAt: nil, shuffled: true)) }
                            }
                        }
                        if case .artist(let artist) = entry {
                            Button(L10n.text("Start a Mix"), systemImage: "dot.radiowaves.left.and.right") { request(.artistMix(artist)) }
                        }
                    }
                }.padding(.horizontal, 70)
                if let value = content.value {
                    if value.partialFailure { Button(L10n.text("Some content couldn't load. Retry")) { Task { await content.reload() } } }
                    if value.tracks.isEmpty && value.albums.isEmpty { Text(L10n.text("No music here yet.")).padding(.horizontal, 70) }
                    ForEach(Array(value.tracks.enumerated()), id: \.offset) { index, track in
                        Button { request(.tracks(value.tracks, startingAt: index, shuffled: false)) } label: {
                            HStack { Text(track.title); Spacer(); Text(track.artistName).foregroundStyle(.secondary) }.padding(24)
                        }.padding(.horizontal, 70).accessibilityIdentifier("tv.detail.track.\(index)")
                    }
                    TVShelf(title: L10n.text("Albums"), entries: value.albums.map(LibraryEntry.album), request: request)
                } else if content.phase == .failed {
                    Button(L10n.text("Couldn't load this collection. Retry")) { Task { await content.reload() } }.padding(70)
                } else { ProgressView(L10n.text("Loading…")).padding(70) }
            }.padding(.vertical, 50)
        }.navigationTitle(entry.tvTitle).task { await content.loadIfNeeded() }
    }
}

extension LibraryEntry {
    var tvTitle: String {
        switch self { case .track(let t): t.title; case .album(let a): a.title; case .artist(let a): a.name; case .playlist(let p): p.name; case .genre(let g): g.name }
    }
    @MainActor var tvSubtitle: String {
        switch self { case .track(let t): t.artistName; case .album(let a): a.artistName; case .artist: L10n.text("Artist"); case .playlist(let p): p.trackCount.map { L10n.text("\($0) songs") } ?? L10n.text("Playlist"); case .genre: L10n.text("Genre") }
    }
    var tvImage: ImageRef? {
        switch self { case .track(let t): t.image; case .album(let a): a.image; case .artist(let a): a.image; case .playlist(let p): p.image; case .genre(let g): g.image }
    }
    var tvSymbol: String { if case .artist = self { "person.fill" } else { "music.note" } }
}
