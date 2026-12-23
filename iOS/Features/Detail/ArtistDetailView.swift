import SwiftUI
import JellyCore

struct ArtistDetailView: View {
    let artist: Artist
    let player: PlayerEngine
    let request: (PlaybackRequest) -> Void

    @State private var content: Loadable<ArtistContent>
    @State private var toast: String?
    @Environment(\.itemActions) private var actions
    @Environment(\.downloadManager) private var downloads

    init(artist: Artist, details: DetailsProvider, player: PlayerEngine, request: @escaping (PlaybackRequest) -> Void) {
        self.artist = artist
        self.player = player
        self.request = request
        _content = State(initialValue: Loadable { try await details.artistContent(artist) })
    }

    private var loaded: ArtistContent? { content.value }
    private var topTracks: [Track] { loaded?.topTracks ?? [] }

    /// "Most played" only when the user has actually played them; otherwise the songs are just songs.
    private var topTitle: String { topTracks.contains { $0.playCount > 0 } ? L10n.text("Most played") : L10n.text("Songs") }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                DetailHeader(image: artist.image, circular: true, placeholderSymbol: "person.fill", title: artist.name, details: detailsLine) {
                    EmptyView()
                } actions: {
                    DetailActionBar(isEnabled: loaded != nil, secondaryTitle: L10n.text("Radio"), secondarySymbol: "dot.radiowaves.left.and.right",
                                    secondaryIdentifier: "radio", onDownload: downloadAction,
                                    downloadState: downloads?.collectionDownloadState(collectionID: "artist-" + artist.id) ?? .notDownloaded,
                                    perform: perform)
                }
                phaseContent(for: content.phase)
            }
        }
        .background(Theme.ink)
        .navigationTitle(artist.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await content.loadIfNeeded() }
        .refreshable { await content.reload() }
        .accessibilityIdentifier("detail.artist.screen")
        .actionToast($toast)
    }

    @ViewBuilder
    private func phaseContent(for phase: Loadable<ArtistContent>.Phase) -> some View {
        switch phase {
        case .idle, .loading: DetailStatus(kind: .loading)
        case .failed: DetailStatus(kind: .failed { Task { await content.reload() } })
        case .loaded:
            if let loaded, loaded.hasContent {
                sections(loaded)
            } else if let loaded, loaded.topTracksFailed || loaded.albumsFailed {
                DetailStatus(kind: .failed { Task { await content.reload() } })
            } else {
                DetailStatus(kind: .empty(title: L10n.text("Nothing by this artist"), symbol: "person", text: L10n.text("Their music is not in your library.")))
            }
        }
    }

    @ViewBuilder
    private func sections(_ loaded: ArtistContent) -> some View {
        if loaded.topTracksFailed || loaded.albumsFailed {
            HStack {
                Text(L10n.text("Some of this couldn't load.")).font(.callout).foregroundStyle(Theme.muted)
                Spacer()
                Button(L10n.text("Retry")) { Task { await content.reload() } }.accessibilityIdentifier("detail.retry")
            }
            .padding(.horizontal, 20).padding(.bottom, 8)
        }
        if !loaded.topTracks.isEmpty {
            Text(topTitle).font(.title3.bold())
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
            DetailTrackRows(tracks: loaded.topTracks, showsArtwork: true, player: player) { index in
                request(.tracks(loaded.topTracks, startingAt: index, shuffled: false))
            }
        }
        if !loaded.albums.isEmpty {
            SectionCarousel(L10n.text("Albums")) {
                ForEach(loaded.albums) { album in
                    NavigationLink(value: album) { AlbumCard(album: album) }
                        .accessibilityLabel(L10n.text("Open album \(album.title)"))
                        .accessibilityIdentifier("detail.album.\(album.id)")
                        .albumMenu(album)
                }
            }
            .buttonStyle(.plain)
            .padding(.top, 20)
            .padding(.bottom, 24)
        }
    }

    private var detailsLine: String {
        guard let loaded else { return artist.albumCount.map { L10n.text("\($0) albums") } ?? "" }
        return [loaded.albums.isEmpty ? nil : L10n.text("\(loaded.albums.count) albums"),
                artist.trackCount.map(songsCount)].compactMap { $0 }.joined(separator: " · ")
    }

    private var downloadAction: (() -> Void)? {
        guard actions.download != nil else { return nil }
        return { actions.download?(.artist(artist)) }
    }

    private func perform(_ action: DetailAction) {
        switch action {
        case .play:
            // Their most played songs; with none to show, a radio built from the artist is the next best thing.
            request(topTracks.isEmpty ? .artistMix(artist) : .tracks(topTracks, startingAt: 0, shuffled: false))
        case .secondary:
            // The radio opens with one of their own songs; the server's mix alone may start with someone else.
            request(topTracks.first.map { .artistRadio(artist, firstSong: $0) } ?? .artistMix(artist))
        case .playNext: request(.playNext(topTracks)); toast = L10n.text("Playing next")
        case .addToQueue: request(.addToQueue(topTracks)); toast = L10n.text("Added to queue")
        }
    }
}
