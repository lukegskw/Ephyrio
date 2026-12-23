import SwiftUI
import JellyCore

struct AlbumDetailView: View {
    let album: Album
    let player: PlayerEngine
    let request: (PlaybackRequest) -> Void

    @State private var tracks: Loadable<[Track]>
    @State private var toast: String?
    @Environment(\.itemActions) private var actions
    @Environment(\.downloadManager) private var downloads

    init(album: Album, details: DetailsProvider, player: PlayerEngine, request: @escaping (PlaybackRequest) -> Void) {
        self.album = album
        self.player = player
        self.request = request
        _tracks = State(initialValue: Loadable { try await details.albumTracks(album) })
    }

    private var list: [Track] { tracks.value ?? [] }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                DetailHeader(image: album.image, title: album.title, details: detailsLine) {
                    artistLine
                } actions: {
                    DetailActionBar(isEnabled: !list.isEmpty, onDownload: downloadAction,
                                    downloadState: downloads?.collectionDownloadState(for: list) ?? .notDownloaded,
                                    perform: perform)
                }
                content
            }
        }
        .background(Theme.ink)
        .navigationTitle(album.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await tracks.loadIfNeeded() }
        .refreshable { await tracks.reload() }
        .accessibilityIdentifier("detail.album")
        .actionToast($toast)
    }

    @ViewBuilder
    private var content: some View {
        switch tracks.phase {
        case .idle, .loading: DetailStatus(kind: .loading)
        case .failed: DetailStatus(kind: .failed { Task { await tracks.reload() } })
        case .loaded where list.isEmpty:
            DetailStatus(kind: .empty(title: L10n.text("No songs"), symbol: "music.note", text: L10n.text("This album has no songs in your library.")))
        case .loaded:
            DetailTrackRows(tracks: list, showsDiscs: true, player: player) { index in
                request(.tracks(list, startingAt: index, shuffled: false))
            }
        }
    }

    @ViewBuilder
    private var artistLine: some View {
        if let artist = album.artists.first {
            NavigationLink(value: Artist(id: artist.id, name: artist.name, image: ImageRef(itemID: artist.id))) {
                Text(album.artistName).font(.headline).foregroundStyle(Theme.accent)
            }
            .accessibilityLabel(L10n.text("Artist: \(album.artistName)"))
            .accessibilityIdentifier("detail.artist")
        } else {
            Text(album.artistName).font(.headline).foregroundStyle(Theme.accent)
        }
    }

    private var detailsLine: String {
        let count = tracks.value?.count ?? album.trackCount
        let seconds = tracks.value.map { $0.reduce(0) { $0 + $1.duration } } ?? album.duration
        return [album.year.map(String.init), count.map(songsCount), seconds.map(detailDuration)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private var downloadAction: (() -> Void)? {
        guard actions.download != nil else { return nil }
        return { actions.download?(.album(album)) }
    }

    private func perform(_ action: DetailAction) {
        switch action {
        case .play: request(.tracks(list, startingAt: 0, shuffled: false))
        case .secondary: request(.tracks(list, startingAt: nil, shuffled: true))
        case .playNext: request(.playNext(list)); toast = L10n.text("Playing next")
        case .addToQueue: request(.addToQueue(list)); toast = L10n.text("Added to queue")
        }
    }
}
