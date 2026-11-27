import SwiftUI
import JellyCore

struct MacHomeView: View {
    let workspace: MacWorkspace
    private var model: HomeModel { workspace.context.home }
    var body: some View {
        ScrollView {
            if let feed = model.snapshot, !feed.isEmpty {
                VStack(alignment: .leading, spacing: 28) {
                    shelf(L10n.text("Recently played"), entries: feed.recentlyPlayed.map(LibraryEntry.track))
                    shelf(L10n.text("Recently added"), entries: feed.recentlyAdded.map(LibraryEntry.album))
                    shelf(L10n.text("Favorites"), entries: feed.favorites.map { favorite in
                        switch favorite {
                        case .track(let v): .track(v)
                        case .album(let v): .album(v)
                        case .artist(let v): .artist(v)
                        }
                    })
                    shelf(L10n.text("Your artists"), entries: feed.artists.map(LibraryEntry.artist))
                    if !feed.mixes.isEmpty {
                        Text(L10n.text("Made for you")).font(.title2.bold())
                        ScrollView(.horizontal) {
                            HStack(spacing: 20) {
                                ForEach(feed.mixes) { artist in
                                    Button { workspace.start(.artistMix(artist)) } label: {
                                        VStack { ArtistCircle(artist: artist); Label(L10n.text("Start mix"), systemImage: "shuffle").font(.caption) }
                                            .frame(width: 140)
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    shelf(L10n.text("Discover albums"), entries: feed.randomAlbums.map(LibraryEntry.album))
                    if !model.failedSections.isEmpty {
                        Label(L10n.text("Some shelves couldn't load. Refresh to try again."), systemImage: "wifi.exclamationmark")
                            .foregroundStyle(.secondary)
                    }
                }.padding(24)
            } else if model.isRefreshing { ProgressView(L10n.text("Loading your music…")).padding(40) }
            else {
                ContentUnavailableView {
                    Label(model.failedSections.isEmpty ? L10n.text("Your music") : L10n.text("Couldn't load Home"), systemImage: "music.note")
                } description: { Text(L10n.text("Refresh to load your library.")) } actions: {
                    Button(L10n.text("Refresh")) { Task { await model.refresh() } }
                }
            }
        }
        .task { await model.loadIfNeeded() }
        .toolbar { Button(L10n.text("Refresh"), systemImage: "arrow.clockwise") { Task { await model.refresh() } }.disabled(model.isRefreshing) }
    }
    @ViewBuilder private func shelf(_ title: String, entries: [LibraryEntry]) -> some View {
        if !entries.isEmpty {
            Text(title).font(.title2.bold())
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 20) {
                    ForEach(entries) { MacEntryCard(item: $0, workspace: workspace).frame(width: 160) }
                }.padding(.bottom, 6)
            }
        }
    }
}

struct MacEntryCard: View {
    let item: LibraryEntry
    let workspace: MacWorkspace
    var remembersSearch = false
    @State private var dropTargeted = false
    var body: some View {
        Button { workspace.open(item, rememberSearch: remembersSearch) } label: {
            Group {
                switch item {
                case .album(let album): AlbumCard(album: album)
                case .artist(let artist): ArtistCircle(artist: artist)
                default:
                    VStack(alignment: .leading, spacing: 8) {
                        ArtworkView(image: item.image, placeholderSymbol: item.track == nil ? "music.note.list" : "music.note")
                        Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(item.subtitle).font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain).help(item.title)
        .contextMenu { MacMusicMenu(item: item, workspace: workspace) }
        .modifier(MacMusicAccessibility(item: item, selection: item.source.map(MacTrackSelection.collection) ?? .tracks([]), workspace: workspace, activate: { workspace.open(item, rememberSearch: remembersSearch) }))
        .onDrag { item.source.map { workspace.dragProvider(.collection($0)) } ?? NSItemProvider() }
        .dropDestination(for: MacMusicTransfer.self) { values, _ in
            guard case .playlist(let playlist) = item else { return false }
            return workspace.dropIntoPlaylist(values, playlist: playlist)
        } isTargeted: { dropTargeted = $0 }
        .overlay { if dropTargeted, case .playlist = item { RoundedRectangle(cornerRadius: 10).stroke(Theme.accent, lineWidth: 3).allowsHitTesting(false) } }
        .accessibilityIdentifier("mac.item.\(item.id)")
    }
}

struct MacFavoritesView: View {
    let workspace: MacWorkspace
    @State private var kind: LibraryKind = .tracks
    var body: some View {
        MacLibraryView(content: LibraryContent(kind: kind, favoritesOnly: true), title: L10n.text("Favorites"), workspace: workspace)
            .id(kind)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker(L10n.text("Favorites"), selection: $kind) {
                        Text(L10n.text("Songs")).tag(LibraryKind.tracks)
                        Text(L10n.text("Albums")).tag(LibraryKind.albums)
                        Text(L10n.text("Artists")).tag(LibraryKind.artists)
                    }.pickerStyle(.segmented).frame(width: 230)
                }
            }
    }
}

struct MacLibraryView: View {
    @State private var content: LibraryContent
    let title: String
    let workspace: MacWorkspace
    @State private var jumpError = false
    @State private var refreshOnEntry: Bool
    init(content: LibraryContent, title: String, workspace: MacWorkspace) {
        var initial = content
        initial.sort = workspace.sorts[content.kind] ?? content.sort
        _content = State(initialValue: initial)
        _refreshOnEntry = State(initialValue: content.favoritesOnly)
        self.title = title
        self.workspace = workspace
    }
    var body: some View {
        let list = workspace.context.library.list(for: content)
        Group {
            if list.phase == .failed && list.totalCount == 0 {
                ContentUnavailableView {
                    Label(L10n.text("Couldn't load \(displayTitle)"), systemImage: "wifi.exclamationmark")
                } actions: { Button(L10n.text("Retry")) { list.retry() } }
            } else if list.isEmpty {
                ContentUnavailableView(L10n.text("No \(displayTitle)"), systemImage: "music.note")
            } else if list.totalCount == 0 {
                ProgressView(L10n.text("Loading…"))
            } else if content.kind == .tracks {
                MacTrackTable(list: list, content: $content, workspace: workspace).id(content)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 145, maximum: 210), spacing: 22)], alignment: .leading, spacing: 24) {
                            ForEach(0..<list.totalCount, id: \.self) { index in
                                Group {
                                    if let item = list.item(at: index) { MacEntryCard(item: item, workspace: workspace) }
                                    else { MacLoadingSlot(list: list, index: index).frame(height: 190) }
                                }.id(index).onAppear { list.willDisplay(index: index) }
                            }
                        }.padding(24)
                    }
                    .toolbar {
                        if content.supportsLetterIndex {
                            Menu(L10n.text("Jump to letter"), systemImage: "list.bullet") {
                                ForEach(LibraryIndex.letters, id: \.self) { letter in
                                    Button(String(letter)) {
                                        Task {
                                            do {
                                                let index = try await workspace.context.library.letterOffset(for: content, letter: letter)
                                                if index < list.totalCount { proxy.scrollTo(index, anchor: .top) }
                                            } catch { jumpError = true }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(displayTitle)
        .task(id: ObjectIdentifier(list)) {
            if refreshOnEntry { refreshOnEntry = false; workspace.context.library.refresh(content) }
            else { list.loadIfNeeded() }
        }
        .onChange(of: content.sort) { _, sort in workspace.sorts[content.kind] = sort }
        .toolbar {
            if !sortFields.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Menu(L10n.text("Sort"), systemImage: "arrow.up.arrow.down") {
                        ForEach(sortFields, id: \.self) { field in
                            Button(sortTitle(field)) { content.sort = LibrarySort(field: field, descending: [.favorite, .dateAdded, .year, .playCount].contains(field)) }
                        }
                        Divider()
                        Toggle(L10n.text("Descending"), isOn: $content.sort.descending)
                    }
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Text(list.totalCount == 1 ? L10n.text("1 item") : L10n.text("\(list.totalCount) items"))
                    .foregroundStyle(.secondary)
                    .font(.caption)
                    .monospacedDigit()
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .accessibilityIdentifier("mac.library.count")
            }
            if #available(macOS 26.0, *) {
                ToolbarSpacer(.fixed, placement: .primaryAction)
            }
            ToolbarItem(placement: .primaryAction) {
                Button(L10n.text("Refresh"), systemImage: "arrow.clockwise") { workspace.context.library.refresh(content) }
                    .labelStyle(.iconOnly).help(L10n.text("Refresh this list"))
                    .accessibilityIdentifier("mac.library.refresh")
            }
        }
        .alert(L10n.text("Couldn't jump to that letter. Try again."), isPresented: $jumpError) { Button(L10n.text("OK")) {} }
    }
    private var displayTitle: String {
        if content.genreID != nil { return title }
        if content.favoritesOnly { return L10n.text("Favorites") }
        switch content.kind {
        case .tracks: return L10n.text("Tracks")
        case .albums: return L10n.text("Albums")
        case .artists: return L10n.text("Artists")
        case .playlists: return L10n.text("Playlists")
        case .genres: return L10n.text("Genres")
        }
    }

    private var sortFields: [LibrarySort.Field] { content.kind == .tracks ? [.name, .artist, .album, .duration, .favorite] : content.kind.sortFields }
    private func sortTitle(_ field: LibrarySort.Field) -> String {
        switch field {
        case .name: L10n.text("Name")
        case .dateAdded: L10n.text("Date added")
        case .year: L10n.text("Year")
        case .artist: L10n.text("Artist")
        case .album: L10n.text("Album")
        case .duration: L10n.text("Time")
        case .favorite: L10n.text("Favorite")
        case .playCount: L10n.text("Play count")
        }
    }
}

struct MacLoadingSlot: View {
    let list: PagedList
    let index: Int
    var body: some View {
        if case .failed = list.slot(at: index) {
            Button(L10n.text("Retry loading")) { list.retry() }.frame(maxWidth: .infinity)
        } else if case .empty = list.slot(at: index) {
            Text(L10n.text("Unavailable item")).foregroundStyle(.secondary)
        } else { ProgressView().frame(maxWidth: .infinity) }
    }
}
