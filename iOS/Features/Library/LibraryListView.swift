import SwiftUI
import JellyCore

/// One library list: a long, lazily loaded `List` with an optional A to Z index. Rows are positions, not items: row `i`
/// is a placeholder until its page arrives, so the scroll bar is right from the first page and a jump to a letter can
/// land anywhere without loading what lies in between.
struct LibraryListView: View {
    let model: LibraryModel
    let content: LibraryContent
    let player: PlayerEngine
    let play: (PlaybackRequest) -> Void

    @State private var list: PagedList
    @State private var jump: Task<Void, Never>?

    init(model: LibraryModel, content: LibraryContent, player: PlayerEngine, play: @escaping (PlaybackRequest) -> Void) {
        self.model = model
        self.content = content
        self.player = player
        self.play = play
        _list = State(initialValue: model.list(for: content))
    }

    /// Only a long list in name order is worth an index.
    private var showsIndex: Bool { content.supportsLetterIndex && list.totalCount > 40 }

    var body: some View {
        Group {
            switch list.phase {
            case .idle, .loading:
                ProgressView("Loading…").frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed:
                ContentUnavailableView {
                    Label("Couldn't load your library", systemImage: "wifi.exclamationmark")
                } description: {
                    Text("Check your connection and try again.")
                } actions: {
                    Button("Retry") { list.retry() }.buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("library.retry")
                }
            case .loaded where list.totalCount == 0:
                ContentUnavailableView(emptyTitle, systemImage: emptySymbol, description: Text(emptyDescription))
                    .accessibilityIdentifier("library.empty")
            case .loaded:
                rows
            }
        }
        .task { list.loadIfNeeded() }
        .onDisappear { jump?.cancel() }
    }

    private var rows: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .trailing) {
                List {
                    ForEach(0..<list.totalCount, id: \.self) { index in
                        row(list.slot(at: index), index: index)
                            .listRowBackground(Theme.ink)
                            .listRowSeparatorTint(Theme.line)
                            // Keep the separators off the A to Z strip.
                            .alignmentGuide(.listRowSeparatorTrailing) { $0[.trailing] - (showsIndex ? 28 : 0) }
                            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: showsIndex ? 32 : 16))
                            .onAppear { list.willDisplay(index: index) }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .accessibilityIdentifier("library.list")

                if showsIndex {
                    LetterIndex(letters: LibraryIndex.letters) { letter in jump(to: letter, proxy: proxy) }
                        .padding(.vertical, 8)
                        .padding(.trailing, 4)
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ slot: PagedList.Slot, index: Int) -> some View {
        switch slot {
        case .item(let item): itemRow(item, index: index)
        case .loading: SkeletonRow()
        case .failed: RetryRow { list.retry() }
        case .empty: Color.clear.frame(height: 8)
        }
    }

    @ViewBuilder
    private func itemRow(_ item: LibraryEntry, index: Int) -> some View {
        switch item {
        case .track(let track):
            Button { play(.libraryTrack(list, index: index)) } label: {
                TrackRow(track: track, isCurrent: player.currentTrack?.id == track.id, isPlaying: player.isPlaying)
            }
            .accessibilityLabel("Play \(track.title) by \(track.artistName)")
            .accessibilityIdentifier("library.row.\(item.id)")
        case .album(let album):
            Button { play(.album(album)) } label: { LibraryRow(album: album) }
                .accessibilityLabel("Play album \(album.title) by \(album.artistName)")
                .accessibilityIdentifier("library.row.\(item.id)")
        case .artist(let artist):
            Button { play(.artistMix(artist)) } label: { LibraryRow(artist: artist) }
                .accessibilityLabel("Play a mix inspired by \(artist.name)")
                .accessibilityIdentifier("library.row.\(item.id)")
        case .playlist(let playlist):
            Button { play(.playlist(playlist)) } label: { LibraryRow(playlist: playlist) }
                .accessibilityLabel("Play playlist \(playlist.name)")
                .accessibilityIdentifier("library.row.\(item.id)")
        case .genre(let genre):
            NavigationLink(value: genre) { LibraryRow(genre: genre) }
                .accessibilityIdentifier("library.row.\(item.id)")
        }
    }

    /// Looks up where the letter starts (remembered per list) and scrolls there; a newer touch replaces an older one.
    private func jump(to letter: Character, proxy: ScrollViewProxy) {
        jump?.cancel()
        jump = Task { @MainActor in
            guard let offset = try? await model.letterOffset(for: content, letter: letter), !Task.isCancelled else { return }
            let target = min(max(offset, 0), max(list.totalCount - 1, 0))
            list.willDisplay(index: target)
            proxy.scrollTo(target, anchor: .top)
        }
    }

    private var emptyTitle: String {
        content.favoritesOnly ? "No favorites yet" : "Nothing here yet"
    }
    private var emptySymbol: String { content.favoritesOnly ? "heart" : "music.note" }
    private var emptyDescription: String {
        content.favoritesOnly ? "Mark \(content.kind == .tracks ? "songs" : content.kind.rawValue) with a heart to find them here."
                              : "Add music to your Jellyfin library to see it here."
    }
}
