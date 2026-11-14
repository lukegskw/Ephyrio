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
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Title", value: \.title) { row in
                HStack(spacing: 8) {
                    if let track = row.track {
                        ArtworkView(image: track.image, pixelWidth: 96).frame(width: 28, height: 28)
                        Text(track.title).lineLimit(1)
                        if workspace.player.currentTrack?.id == track.id {
                            Image(systemName: "speaker.wave.2.fill").foregroundStyle(Theme.accent)
                        }
                    } else { MacLoadingSlot(list: list, index: row.id) }
                }
                .frame(height: 34)
                .onAppear { list.willDisplay(index: row.id) }
            }.width(min: 150, ideal: 240)
            TableColumn("Artist", value: \.artist) { row in
                Text(row.artist).lineLimit(1).onAppear { list.willDisplay(index: row.id) }
            }.width(min: 90, ideal: 160)
            TableColumn("Album", value: \.album) { row in
                Text(row.album).lineLimit(1).onAppear { list.willDisplay(index: row.id) }
            }.width(min: 90, ideal: 160)
            TableColumn("Time", value: \.duration) { row in
                Text(row.track.map { macDuration($0.duration) } ?? "…").monospacedDigit()
                    .onAppear { list.willDisplay(index: row.id) }
            }.width(60)
            TableColumn("Favorite", value: \.favorite) { row in
                Group {
                    if let track = row.track {
                        let item = LibraryEntry.track(track)
                        Button { workspace.toggleFavorite(item) } label: {
                            Image(systemName: workspace.favorites.isFavorite(track.id, fallback: track.isFavorite) ? "heart.fill" : "heart")
                        }.buttonStyle(.borderless).help("Toggle favorite")
                    } else { Text("…") }
                }.onAppear { list.willDisplay(index: row.id) }
            }.width(65)
        }
        .accessibilityIdentifier("mac.tracks.table")
        .contextMenu(forSelectionType: Int.self) { indices in
            if let index = indices.sorted().first, let track = list.item(at: index)?.track {
                MacMusicMenu(item: .track(track), workspace: workspace)
            }
        } primaryAction: { indices in play(indices) }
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
        .toolbar {
            Button("Play selected", systemImage: "play.fill") { play(selection) }
                .disabled(!selection.contains { list.item(at: $0)?.track != nil })
        }
    }
    private var rows: [Row] { (0..<list.totalCount).map { Row(id: $0, track: list.item(at: $0)?.track) } }
    private func play(_ indices: Set<Int>) {
        guard let index = indices.sorted().first, list.item(at: index)?.track != nil else { return }
        workspace.start(.libraryTrack(list, index: index))
    }
}

func macDuration(_ seconds: Double) -> String {
    Duration.seconds(seconds.isFinite ? max(0, seconds) : 0).formatted(.time(pattern: .minuteSecond))
}
