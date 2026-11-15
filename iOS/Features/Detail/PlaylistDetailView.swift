import SwiftUI
import JellyCore

struct PlaylistDetailView: View {
    let playlist: Playlist
    let player: PlayerEngine
    let request: (PlaybackRequest) -> Void

    @State private var tracks: Loadable<[Track]>
    @State private var toast: String?

    init(playlist: Playlist, details: DetailsProvider, player: PlayerEngine, request: @escaping (PlaybackRequest) -> Void) {
        self.playlist = playlist
        self.player = player
        self.request = request
        _tracks = State(initialValue: Loadable { try await details.playlistTracks(playlist) })
    }

    private var list: [Track] { tracks.value ?? [] }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                DetailHeader(image: playlist.image, placeholderSymbol: "music.note.list", title: playlist.name, details: detailsLine) {
                    EmptyView()
                } actions: {
                    DetailActionBar(isEnabled: !list.isEmpty, perform: perform)
                }
                content
            }
        }
        .background(Theme.ink)
        .navigationTitle(playlist.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await tracks.loadIfNeeded() }
        .refreshable { await tracks.reload() }
        .accessibilityIdentifier("detail.playlist")
        .actionToast($toast)
    }

    @ViewBuilder
    private var content: some View {
        switch tracks.phase {
        case .idle, .loading: DetailStatus(kind: .loading)
        case .failed: DetailStatus(kind: .failed { Task { await tracks.reload() } })
        case .loaded where list.isEmpty:
            DetailStatus(kind: .empty(title: L10n.text("Empty playlist"), symbol: "music.note.list", text: L10n.text("Add songs to this playlist in Jellyfin.")))
        case .loaded:
            DetailTrackRows(tracks: list, showsArtwork: true, player: player) { index in
                request(.tracks(list, startingAt: index, shuffled: false))
            }
        }
    }

    private var detailsLine: String {
        let count = tracks.value?.count ?? playlist.trackCount
        let seconds = tracks.value.map { $0.reduce(0) { $0 + $1.duration } } ?? playlist.duration
        return [count.map(songsCount), seconds.map(detailDuration)].compactMap { $0 }.joined(separator: " · ")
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
