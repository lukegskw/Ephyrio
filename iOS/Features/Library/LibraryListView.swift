import SwiftUI
import JellyCore

/// One library list: a long, lazily loaded `List` with an optional A to Z index. Rows are positions, not items: row `i`
/// is a placeholder until its page arrives, so the scroll bar is right from the first page and a jump to a letter can
/// land anywhere without loading what lies in between.
struct LibraryListView: View {
    let model: LibraryModel
    let content: LibraryContent
    let player: PlayerEngine
    /// False while another segment is on top and this list waits, hidden, with its scroll position.
    var isActive = true
    let play: (PlaybackRequest) -> Void

    @State private var list: PagedList
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var jump: Task<Void, Never>?
    /// Every row, placeholder or real, is exactly this tall (it grows with the text size). A long list only knows
    /// where row N is if the rows have one height: skeletons of another height than the real rows made the jump land elsewhere.
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 68

    init(model: LibraryModel, content: LibraryContent, player: PlayerEngine, isActive: Bool = true,
         play: @escaping (PlaybackRequest) -> Void) {
        self.isActive = isActive
        self.model = model
        self.content = content
        self.player = player
        self.play = play
        _list = State(initialValue: model.list(for: content))
    }

    /// Only a long list in name order is worth an index.
    private var showsIndex: Bool { isActive && content.supportsLetterIndex && list.totalCount > 40 }

    var body: some View {
        Group {
            switch list.phase {
            case .idle, .loading:
                ProgressView(L10n.text("Loading…")).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed:
                ContentUnavailableView {
                    Label(L10n.text("Couldn't load your library"), systemImage: "wifi.exclamationmark")
                } description: {
                    Text(L10n.text("Check your connection and try again."))
                } actions: {
                    Button(L10n.text("Retry")) { list.retry() }.jellyProminentButton()
                        .accessibilityIdentifier("library.retry")
                }
            case .loaded where list.totalCount == 0:
                ContentUnavailableView(emptyTitle, systemImage: emptySymbol, description: Text(emptyDescription))
                    .accessibilityIdentifier("library.empty")
            case .loaded:
                rows
            }
        }
        .task(id: ObjectIdentifier(list)) { list.loadIfNeeded() }
        .onChange(of: model.revision) { _, _ in list = model.list(for: content) }
        .onDisappear { jump?.cancel() }
    }

    private var rows: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .trailing) {
                List {
                    ForEach(0..<list.totalCount, id: \.self) { index in
                        row(list.slot(at: index), index: index)
                            .frame(height: dynamicTypeSize.isAccessibilitySize ? nil : rowHeight)
                            .frame(minHeight: rowHeight)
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
            .accessibilityLabel(L10n.text("Play \(track.title) by \(track.artistName)"))
            .accessibilityIdentifier("library.row.\(item.id)")
            .trackMenu(track)
        case .album(let album):
            NavigationLink(value: album) { LibraryRow(album: album) }
                .accessibilityLabel(L10n.text("Open album \(album.title) by \(album.artistName)"))
                .accessibilityIdentifier("library.row.\(item.id)")
                .albumMenu(album)
        case .artist(let artist):
            NavigationLink(value: artist) { LibraryRow(artist: artist) }
                .accessibilityLabel(L10n.text("Open artist \(artist.name)"))
                .accessibilityIdentifier("library.row.\(item.id)")
                .artistMenu(artist)
        case .playlist(let playlist):
            NavigationLink(value: playlist) { LibraryRow(playlist: playlist) }
                .accessibilityLabel(L10n.text("Open playlist \(playlist.name)"))
                .accessibilityIdentifier("library.row.\(item.id)")
                .playlistMenu(playlist)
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
            // Rows around the target change while its page arrives; scroll again once they are real so the letter stays on top.
            for _ in 0..<40 {
                if case .item = list.slot(at: target) { break }
                try? await Task.sleep(for: .milliseconds(50))
                if Task.isCancelled { return }
            }
            proxy.scrollTo(target, anchor: .top)
        }
    }

    private var emptyTitle: String {
        content.favoritesOnly ? L10n.text("No favorites yet") : L10n.text("Nothing here yet")
    }
    private var emptySymbol: String { content.favoritesOnly ? "heart" : "music.note" }
    private var emptyDescription: String {
        content.favoritesOnly ? L10n.text("Mark items with a heart to find them here.")
                              : L10n.text("Add music to your Jellyfin library to see it here.")
    }
}
