import SwiftUI
import JellyCore

/// Fixed-size labels keep the layout stable while the shared artwork cache fills them.
struct TVMediaLabel: View {
    let entry: LibraryEntry
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ArtworkView(image: entry.tvImage, cornerRadius: 14, placeholderSymbol: entry.tvSymbol)
                .frame(width: 220, height: 220)
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(isFocused ? Theme.accent : .clear, lineWidth: 4)
                }
            Text(entry.tvTitle)
                .font(.headline)
                .foregroundStyle(isFocused ? Theme.accent : Theme.text)
                .lineLimit(1)
            Text(entry.tvSubtitle).font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
        }.frame(width: 220, height: 340, alignment: .topLeading).padding(12)
    }
}

/// Square radio-badged label for "Made for You" mixes so they stand apart from artist profiles.
private struct TVMixLabel: View {
    let artist: Artist
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ArtworkView(image: artist.image, cornerRadius: 14, placeholderSymbol: "waveform")
                .frame(width: 220, height: 220)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 48, height: 48)
                        .background(Theme.ink2.opacity(0.92), in: Circle())
                        .overlay { Circle().strokeBorder(Theme.line, lineWidth: 1) }
                        .padding(12)
                        .accessibilityHidden(true)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(isFocused ? Theme.accent : .clear, lineWidth: 4)
                }
            Text(L10n.text("\(artist.name) Mix"))
                .font(.headline)
                .foregroundStyle(isFocused ? Theme.accent : Theme.text)
                .lineLimit(1)
            Text(L10n.text("\(artist.name) & similar")).font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
        }.frame(width: 220, height: 340, alignment: .topLeading).padding(12)
    }
}

/// Circular artist avatar so artist cards match iOS/macOS instead of using tvOS's rectangular card plate.
struct TVArtistLabel: View {
    let entry: LibraryEntry
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        VStack(spacing: 12) {
            ArtworkView(image: entry.tvImage, cornerRadius: 0, placeholderSymbol: "person.fill")
                .frame(width: 220, height: 220)
                .clipShape(Circle())
                .overlay {
                    Circle()
                        .strokeBorder(isFocused ? Theme.accent : Theme.line.opacity(0.7), lineWidth: isFocused ? 5 : 1.5)
                }
                .shadow(color: isFocused ? Theme.accent.opacity(0.45) : .black.opacity(0.35),
                        radius: isFocused ? 20 : 10, y: isFocused ? 10 : 4)
            Text(entry.tvTitle)
                .font(.headline)
                .foregroundStyle(isFocused ? Theme.accent : Theme.text)
                .lineLimit(1)
            Text(entry.tvSubtitle)
                .font(.caption)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
        }
        .frame(width: 220, height: 340, alignment: .top)
        .padding(12)
    }
}

/// Custom button style for circular artist cards, suppressing tvOS's rectangular card plate and plain white focus plate.
private struct TVArtistCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration)
    }

    private struct BodyView: View {
        let configuration: Configuration
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.97 : (isFocused ? 1.06 : 1.0))
                .animation(.easeOut(duration: 0.16), value: isFocused)
                .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
        }
    }
}

struct TVMediaLink: View {
    let entry: LibraryEntry
    let request: (PlaybackRequest) -> Void
    var body: some View {
        Group {
            switch entry {
            case .track(let track):
                Button { request(.track(track)) } label: { TVMediaLabel(entry: entry) }
                    .buttonStyle(.card)
            case .genre(let genre):
                NavigationLink(value: TVRoute.library(LibraryContent(kind: .albums, genreID: genre.id))) {
                    TVMediaLabel(entry: entry)
                }
                .buttonStyle(.card)
            case .artist:
                NavigationLink(value: TVRoute.item(entry)) {
                    TVArtistLabel(entry: entry)
                }
                .buttonStyle(TVArtistCardButtonStyle())
            default:
                NavigationLink(value: TVRoute.item(entry)) {
                    TVMediaLabel(entry: entry)
                }
                .buttonStyle(.card)
            }
        }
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
                HStack(alignment: .center, spacing: 24) {
                    Text(L10n.text("Your music")).font(.largeTitle.bold())
                    Button {
                        Task { await model.refresh() }
                    } label: {
                        HStack(spacing: 10) {
                            if model.isRefreshing {
                                ProgressView()
                                    .tint(Theme.muted)
                                    .scaleEffect(0.4)
                                    .frame(width: 22, height: 22)
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                            Text(L10n.text("Refresh"))
                        }
                    }
                    .jellyCompactButton()
                    .disabled(model.isRefreshing)
                    .accessibilityIdentifier("tv.home.refresh")
                    Spacer()
                }
                .focusSection()
                .padding(.horizontal, 70)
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
                                        Button { request(.artistMix(artist)) } label: { TVMixLabel(artist: artist) }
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
        ScrollView {
            VStack(spacing: 16) {
                ForEach(LibraryKind.allCases, id: \.self) { kind in
                    NavigationLink(value: TVRoute.library(LibraryContent(kind: kind))) {
                        HStack {
                            Text(L10n.key(kind.rawValue.capitalized))
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).opacity(0.7)
                        }
                    }
                    .jellyRowButton()
                    .accessibilityIdentifier("tv.library.\(kind.rawValue)")
                }
                NavigationLink(value: TVRoute.library(LibraryContent(kind: .tracks, favoritesOnly: true))) {
                    HStack {
                        Text(L10n.text("Favorite Songs"))
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).opacity(0.7)
                    }
                }
                .jellyRowButton()
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 70)
            .padding(.vertical, 48)
        }
    }
}

struct TVLibraryPage: View {
    let model: LibraryModel
    let content: LibraryContent
    let request: (PlaybackRequest) -> Void
    private var list: PagedList { model.list(for: content) }
    private var categoryTitle: String {
        content.favoritesOnly ? L10n.text("Favorites") : L10n.key(content.kind.rawValue.capitalized)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                Text(categoryTitle)
                    .font(.largeTitle.bold())
                if list.phase == .failed {
                    VStack(spacing: 20) {
                        Text(L10n.text("Couldn't load your library."))
                        Button(L10n.text("Retry")) { list.retry() }.jellyProminentButton()
                    }
                } else if list.isEmpty {
                    Text(L10n.text("Nothing here yet")).font(.title)
                } else if list.totalCount == 0 {
                    ProgressView(L10n.text("Loading…"))
                } else {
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
                                        .jellySecondaryButton()
                                        .frame(width: 244, height: 364)
                                }
                            }.onAppear { list.willDisplay(index: index) }
                        }
                    }.focusSection()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 70)
            .padding(.vertical, 40)
        }
        .toolbar(.hidden, for: .navigationBar)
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
                    if case .artist = entry {
                        ArtworkView(image: entry.tvImage, cornerRadius: 0, placeholderSymbol: entry.tvSymbol)
                            .frame(width: 300, height: 300)
                            .clipShape(Circle())
                    } else {
                        ArtworkView(image: entry.tvImage, cornerRadius: 18, placeholderSymbol: entry.tvSymbol)
                            .frame(width: 300, height: 300)
                    }
                    VStack(alignment: .leading, spacing: 24) {
                        Text(entry.tvTitle).font(.largeTitle.bold())
                        Text(entry.tvSubtitle).foregroundStyle(Theme.muted)
                        if let value = content.value, !value.tracks.isEmpty {
                            HStack(spacing: 30) {
                                Button(L10n.text("Play"), systemImage: "play.fill") { request(.tracks(value.tracks, startingAt: 0, shuffled: false)) }
                                    .jellyProminentButton()
                                    .accessibilityIdentifier("tv.detail.play")
                                Button(L10n.text("Shuffle"), systemImage: "shuffle") { request(.tracks(value.tracks, startingAt: nil, shuffled: true)) }
                                    .jellySecondaryButton()
                            }
                        }
                        if case .artist(let artist) = entry {
                            Button(L10n.text("Start a Mix"), systemImage: "dot.radiowaves.left.and.right") { request(.artistMix(artist)) }
                                .jellySecondaryButton()
                        }
                    }
                }.padding(.horizontal, 70)
                if let value = content.value {
                    if value.partialFailure {
                        Button(L10n.text("Some content couldn't load. Retry")) { Task { await content.reload() } }
                            .jellySecondaryButton()
                            .padding(.horizontal, 70)
                    }
                    if value.tracks.isEmpty && value.albums.isEmpty { Text(L10n.text("No music here yet.")).padding(.horizontal, 70) }
                    VStack(spacing: 12) {
                        ForEach(Array(value.tracks.enumerated()), id: \.offset) { index, track in
                            Button { request(.tracks(value.tracks, startingAt: index, shuffled: false)) } label: {
                                HStack { Text(track.title); Spacer(); Text(track.artistName).opacity(0.75) }
                            }
                            .jellyRowButton()
                            .accessibilityIdentifier("tv.detail.track.\(index)")
                        }
                    }.padding(.horizontal, 70)
                    TVShelf(title: L10n.text("Albums"), entries: value.albums.map(LibraryEntry.album), request: request)
                } else if content.phase == .failed {
                    Button(L10n.text("Couldn't load this collection. Retry")) { Task { await content.reload() } }
                        .jellyProminentButton()
                        .padding(70)
                } else { ProgressView(L10n.text("Loading…")).padding(70) }
            }.padding(.vertical, 50)
        }.toolbar(.hidden, for: .navigationBar).task { await content.loadIfNeeded() }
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
