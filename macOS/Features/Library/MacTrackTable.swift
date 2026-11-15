import SwiftUI
import JellyCore

/// IDs are server positions, including unloaded/malformed slots. Only visible pages are fetched.
struct MacTrackTable: View {
    struct Row: Identifiable {
        let id: Int
        let track: Track?
        var title: String { track?.title ?? "" }
        var artist: String { track?.artistName ?? "" }
        var album: String { track?.album?.name ?? "" }
        var duration: Double { track?.duration ?? 0 }
        var favorite: Int { track?.isFavorite == true ? 1 : 0 }
    }
    let list: PagedList
    @Binding var content: LibraryContent
    let workspace: MacWorkspace
    @State private var selection = Set<Int>()
    @State private var sortOrder: [KeyPathComparator<Row>]

    init(list: PagedList, content: Binding<LibraryContent>, workspace: MacWorkspace) {
        self.list = list
        _content = content
        self.workspace = workspace
        let order: SortOrder = content.wrappedValue.sort.descending ? .reverse : .forward
        let comparator: KeyPathComparator<Row>
        switch content.wrappedValue.sort.field {
        case .artist: comparator = KeyPathComparator(\.artist, order: order)
        case .album: comparator = KeyPathComparator(\.album, order: order)
        case .duration: comparator = KeyPathComparator(\.duration, order: order)
        case .favorite: comparator = KeyPathComparator(\.favorite, order: order)
        default: comparator = KeyPathComparator(\.title, order: order)
        }
        _sortOrder = State(initialValue: [comparator])
    }

    var body: some View {
        songTable
        .accessibilityLabel(L10n.text("Songs"))
        .accessibilityIdentifier("mac.tracks.table")
        .contextMenu(forSelectionType: Int.self) { indices in
            if let index = indices.sorted().first, let track = list.item(at: index)?.track {
                MacMusicMenu(item: .track(track), workspace: workspace, selection: .library(list, indices: indices.sorted()))
            }
        } primaryAction: { indices in play(indices) }
        .onChange(of: selection) { _, indices in
            workspace.select(indices.isEmpty ? nil : .library(list, indices: indices.sorted()),
                             item: indices.sorted().compactMap { list.item(at: $0) }.first)
        }
        .onKeyPress(.return, phases: .down) { _ in
            guard !selection.isEmpty else { return .ignored }
            workspace.playSelection(.library(list, indices: selection.sorted())); return .handled
        }
        .onChange(of: sortOrder) { _, order in
            guard let first = order.first else { return }
            let field: LibrarySort.Field
            switch first.keyPath {
            case \Row.artist: field = .artist
            case \Row.album: field = .album
            case \Row.duration: field = .duration
            case \Row.favorite: field = .favorite
            default: field = .name
            }
            content.sort = LibrarySort(field: field, descending: first.order == .reverse)
        }
        .toolbar { playSelectedButton }
    }
    private var playSelectedButton: some View {
        Button { workspace.playSelection(.library(list, indices: selection.sorted())) } label: { Label(L10n.text("Play selected"), systemImage: "play.fill") }
            .disabled(selection.isEmpty)
    }
    private var songTable: some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            titleColumn.width(min: 150, ideal: 240)
            artistColumn.width(min: 90, ideal: 160)
            albumColumn.width(min: 90, ideal: 160)
            timeColumn.width(60)
            favoriteColumn.width(65)
        }
    }

    // Keep the column types concrete for the compiler and give every cell the same drag selection.
    private typealias Column = TableColumn<Row, KeyPathComparator<Row>, AnyView, Text>
    private var titleColumn: Column {
        Column(L10n.text("Title"), sortUsing: KeyPathComparator(\Row.title)) { AnyView(titleCell($0).modifier(dragSource($0))) }
    }
    private var artistColumn: Column {
        Column(L10n.text("Artist"), sortUsing: KeyPathComparator(\Row.artist)) { row in
            AnyView(Text(row.artist).lineLimit(1).frame(maxWidth: .infinity, minHeight: 34, alignment: .leading).contentShape(Rectangle()).onAppear { list.willDisplay(index: row.id) }.modifier(dragSource(row)))
        }
    }
    private var albumColumn: Column {
        Column(L10n.text("Album"), sortUsing: KeyPathComparator(\Row.album)) { row in
            AnyView(Text(row.album).lineLimit(1).frame(maxWidth: .infinity, minHeight: 34, alignment: .leading).contentShape(Rectangle()).onAppear { list.willDisplay(index: row.id) }.modifier(dragSource(row)))
        }
    }
    private var timeColumn: Column {
        Column(L10n.text("Time"), sortUsing: KeyPathComparator(\Row.duration)) { AnyView(timeCell($0).modifier(dragSource($0))) }
    }
    private var favoriteColumn: Column {
        Column(L10n.text("Favorite"), sortUsing: KeyPathComparator(\Row.favorite)) { AnyView(favoriteCell($0).modifier(dragSource($0))) }
    }
    private func dragSource(_ row: Row) -> MacTrackDragSource {
        MacTrackDragSource(selection: .library(list, indices: selection.contains(row.id) ? selection.sorted() : [row.id]), workspace: workspace)
    }
    private func titleCell(_ row: Row) -> some View {
        HStack(spacing: 8) {
            if let track = row.track {
                ArtworkView(image: track.image, pixelWidth: 96).frame(width: 28, height: 28)
                Text(track.title).lineLimit(1)
                if workspace.player.currentTrack?.id == track.id { Image(systemName: "speaker.wave.2.fill").foregroundStyle(Theme.accent) }
            } else { MacLoadingSlot(list: list, index: row.id) }
        }.frame(maxWidth: .infinity, minHeight: 34, alignment: .leading).contentShape(Rectangle()).onAppear { list.willDisplay(index: row.id) }
    }
    private func timeCell(_ row: Row) -> some View {
        let time: String = row.track.map { macDuration($0.duration) } ?? "…"
        return Text(time).monospacedDigit().onAppear { list.willDisplay(index: row.id) }
    }
    private func favoriteCell(_ row: Row) -> some View {
        Group {
            if let track = row.track {
                Button { workspace.toggleFavorite(.track(track)) } label: {
                    Image(systemName: workspace.favorites.isFavorite(track.id, fallback: track.isFavorite) ? "heart.fill" : "heart")
                }.buttonStyle(.borderless).help(L10n.text("Toggle favorite")).accessibilityLabel(L10n.text("Favorite \(track.title)"))
            } else { Text("…") }
        }.onAppear { list.willDisplay(index: row.id) }
    }
    private var rows: [Row] { (0..<list.totalCount).map { Row(id: $0, track: list.item(at: $0)?.track) } }
    private func play(_ indices: Set<Int>) {
        guard let index = indices.sorted().first else { return }
        if indices.count > 1 { workspace.playSelection(.library(list, indices: indices.sorted())) }
        else if list.item(at: index)?.track != nil { workspace.start(.libraryTrack(list, index: index)) }
    }
}

func macDuration(_ seconds: Double) -> String {
    Duration.seconds(seconds.isFinite ? max(0, seconds) : 0).formatted(.time(pattern: .minuteSecond))
}
