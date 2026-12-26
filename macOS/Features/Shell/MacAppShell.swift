import SwiftUI
import Accessibility
import JellyCore

enum MacDestination: String, CaseIterable, Identifiable {
    case home, search, albums, artists, tracks, genres, favorites, playlists, downloads
    var id: String { rawValue }
    @MainActor var title: String {
        switch self {
        case .home: L10n.text("Home")
        case .search: L10n.text("Search")
        case .albums: L10n.text("Albums")
        case .artists: L10n.text("Artists")
        case .tracks: L10n.text("Tracks")
        case .genres: L10n.text("Genres")
        case .favorites: L10n.text("Favorites")
        case .playlists: L10n.text("Playlists")
        case .downloads: L10n.text("Downloads")
        }
    }
    var symbol: String {
        switch self {
        case .home: "house.fill"
        case .search: "magnifyingglass"
        case .albums: "square.stack.fill"
        case .artists: "person.2.fill"
        case .tracks: "music.note.list"
        case .genres: "guitars.fill"
        case .favorites: "heart.fill"
        case .playlists: "list.bullet.rectangle"
        case .downloads: "arrow.down.circle.fill"
        }
    }
}

struct MacRootView: View {
    private let environment = AppEnvironment.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        #if DEBUG
        let _ = StartupTrace.rootBody()
        #endif
        let revision = environment.sessionState.revision
        Group {
            if let session = environment.auth.session {
                MacAppShell(context: .live(session)).id(session.serverID + "/" + session.userID + ":\(revision)")
            } else {
                OnboardingView(auth: environment.auth)
                    .frame(minWidth: 900, minHeight: 600)
            }
        }
            .environment(\.artworkStore, environment.auth.session.map { environment.artworkStore(for: $0) })
            .ephyrioTheme()
            .launchAnimation()
            .serviceNotices(environment)
            .whatsNewPrompt(isSignedIn: environment.auth.session != nil)
            .reviewPrompt(player: environment.player, isSignedIn: environment.auth.session != nil)
            .task(id: environment.auth.session) {
                await environment.prepareDownloads()
                if let session = environment.auth.session {
                    environment.startRemoteReceiver(for: session)
                }
                await environment.synchronizeLibrary()
            }
            .onChange(of: environment.network.isConnected) { _, connected in
                if connected {
                    if let session = environment.auth.session {
                        environment.ensureRemoteReceiver(for: session)
                    }
                    Task { await environment.synchronizeLibrary() }
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { environment.persister.flushNow() }
                else {
                    if let session = environment.auth.session {
                        environment.ensureRemoteReceiver(for: session)
                    }
                    Task { await environment.synchronizeLibrary() }
                }
            }
    }
}

struct MacAppShell: View {
    @State private var workspace: MacWorkspace
    @SceneStorage("mac.window.v1") private var savedWindow = ""
    @State private var visibility: NavigationSplitViewVisibility = .all
    @State private var didRestore = false
    @State private var restoredSelection: MacDestination?
    @State private var showsStoreEqualizer: Bool = {
        #if DEBUG
        return StoreCaptureMode.isActive && StoreCaptureMode.scene == "equalizer"
        #else
        return false
        #endif
    }()
    @Environment(\.scenePhase) private var scenePhase

    init(context: MacLibraryContext) {
        let workspace = MacWorkspace(context: context)
        #if DEBUG
        if StoreCaptureMode.isActive {
            workspace.selection = MacDestination(rawValue: StoreCaptureMode.scene) ?? .home
            workspace.showsQueue = StoreCaptureMode.scene == "queue"
            workspace.showsExpanded = StoreCaptureMode.scene == "player"
        }
        #endif
        _workspace = State(initialValue: workspace)
    }

    var body: some View {
        @Bindable var workspace = workspace
        focusedLayout
            .modifier(MacPlaylistPresentation(workspace: workspace, fromExpanded: false))
            .sheet(isPresented: $workspace.showsExpanded) {
                MacExpandedNowPlaying(workspace: workspace) { workspace.showsQueue = true }
            }
            .overlay {
                #if DEBUG
                if showsStoreEqualizer, let streaming = workspace.context.streaming {
                    ZStack {
                        Color.black.opacity(0.45).ignoresSafeArea()
                        MacEqualizerView(streaming: streaming) { showsStoreEqualizer = false }
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(Theme.line, lineWidth: 1)
                            }
                            .shadow(color: .black.opacity(0.55), radius: 28, y: 12)
                    }
                }
                #endif
            }
            .sheet(item: $workspace.renamingPlaylist) { playlist in
                MacRenamePlaylistSheet(playlist: playlist, workspace: workspace)
            }
            .confirmationDialog(L10n.text("Delete playlist?"),
                                isPresented: Binding(get: { workspace.deletingPlaylist != nil },
                                                     set: { if !$0 { workspace.deletingPlaylist = nil } }),
                                titleVisibility: .visible) {
                Button(L10n.text("Delete playlist"), role: .destructive) {
                    guard let playlist = workspace.deletingPlaylist else { return }
                    workspace.deletingPlaylist = nil
                    Task { await workspace.deletePlaylist(playlist) }
                }
                Button(L10n.text("Cancel"), role: .cancel) { workspace.deletingPlaylist = nil }
            } message: {
                Text(L10n.text("This removes the playlist from Jellyfin. The songs stay in your library."))
            }
            .overlay(alignment: .topTrailing) {
                if workspace.isLoadingPlayback { ProgressView().controlSize(.small).padding() }
            }
            .overlay(alignment: .bottomTrailing) { noticeView }
            .alert(L10n.text("Couldn't complete this action"), isPresented: Binding(get: { workspace.error != nil && workspace.playlistSelection == nil }, set: { if !$0 { workspace.error = nil } })) {
                Button(L10n.text("OK")) { workspace.error = nil }
            } message: { Text(workspace.error ?? "") }
    }
    private var shellLayout: some View {
        @Bindable var workspace = workspace
        return VStack(spacing: 0) {
            splitNavigation
            MacPlayerBar(player: workspace.player, showsQueue: $workspace.showsQueue, showsLyrics: $workspace.showsLyrics, workspace: workspace) { workspace.showsExpanded = true }
        }.frame(minWidth: 900, minHeight: 600)
    }
    private var splitNavigation: some View {
        @Bindable var workspace = workspace
        return NavigationSplitView(columnVisibility: $visibility) { sidebar } detail: { detailStack }
            .navigationSplitViewStyle(.balanced)
            .inspector(isPresented: Binding(get: { workspace.showsInspector }, set: { if !$0 { workspace.showsQueue = false; workspace.showsLyrics = false } })) {
                Group {
                    if workspace.showsLyrics {
                        MacLyricsView(workspace: workspace, compact: true) { workspace.showsLyrics = false }
                    } else {
                        MacQueueInspector(workspace: workspace) { workspace.showsQueue = false }
                    }
                }
                .inspectorColumnWidth(min: 260, ideal: 300, max: 360)
            }
    }
    @ViewBuilder
    private var sidebar: some View {
        @Bindable var workspace = workspace
        let library: [MacDestination] = [.albums, .artists, .tracks, .genres, .favorites]
        #if DEBUG
        if StoreCaptureMode.isActive {
            VStack(alignment: .leading, spacing: 2) {
                storeSidebarRow(.home)
                storeSidebarRow(.search)
                Text(L10n.text("Library"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 12)
                    .padding(.top, 14)
                    .padding(.bottom, 4)
                ForEach(library) { storeSidebarRow($0) }
                Divider().overlay(Theme.line).padding(.vertical, 8).padding(.horizontal, 12)
                storeSidebarRow(.playlists)
                storeSidebarRow(.downloads)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.ink2)
            .navigationTitle("Ephyrio")
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 280)
        } else {
            List(selection: $workspace.selection) {
                link(.home)
                link(.search)
                Section(L10n.text("Library")) { ForEach(library) { link($0) } }
                Section {
                    link(.playlists)
                    link(.downloads)
                }
            }
            .listStyle(.sidebar).navigationTitle("Ephyrio")
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 280)
        }
        #else
        List(selection: $workspace.selection) {
            link(.home)
            link(.search)
            Section(L10n.text("Library")) { ForEach(library) { link($0) } }
            Section {
                link(.playlists)
                link(.downloads)
            }
        }
        .listStyle(.sidebar).navigationTitle("Ephyrio")
        .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 280)
        #endif
    }

    #if DEBUG
    private func storeSidebarRow(_ destination: MacDestination) -> some View {
        let selected = (workspace.selection ?? .home) == destination
        return HStack(spacing: 8) {
            Image(systemName: destination.symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(selected ? Theme.accent : Theme.muted)
                .frame(width: 18, alignment: .center)
            Text(destination.title)
                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Theme.text : Theme.text.opacity(0.85))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(selected ? Color.white.opacity(0.10) : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
    #endif
    private var detailStack: some View {
        @Bindable var workspace = workspace
        return NavigationStack(path: $workspace.path) {
            MacDestinationView(destination: workspace.selection ?? .home, workspace: workspace)
                .id(workspace.selection)
                .navigationDestination(for: MacRoute.self) { route in
                    switch route {
                    case .item(let item): MacDetailsView(item: item, workspace: workspace)
                    case .library(let content, let title): MacLibraryView(content: content, title: title, workspace: workspace)
                    }
                }
        }
    }
    private var observedLayout: some View {
        shellLayout
            .onChange(of: workspace.selection) { _, now in
                if restoredSelection != now { workspace.path = [] }
                restoredSelection = nil
                workspace.select(nil, item: nil)
                saveWindow()
            }
            .onChange(of: workspace.notice) { _, notice in
                if let notice { AccessibilityNotification.Announcement(notice).post() }
            }
            .onChange(of: workspace.path) { _, _ in saveWindow() }
            .onChange(of: workspace.showsQueue) { _, _ in saveWindow() }
            .onChange(of: workspace.showsLyrics) { _, _ in saveWindow() }
            .onChange(of: workspace.sorts) { _, _ in saveWindow() }
            .onChange(of: visibility) { _, _ in saveWindow() }
            .onChange(of: scenePhase) { _, _ in saveWindow() }
    }
    private var focusedLayout: some View {
        observedLayout
            .focusedSceneValue(\.macWorkspace, workspace)
            .background(MacCommandWindowBridge(workspace: workspace).frame(width: 0, height: 0))
            .onAppear(perform: restoreWindow)
            .onDisappear {
                saveWindow()
                if !workspace.context.isCurrent() { savedWindow = ""; workspace.context.transferStore.clear() }
                workspace.cancelPlaybackRequest(); MacCommandState.shared.release(workspace)
            }
    }
    @ViewBuilder private var noticeView: some View {
        if let notice = workspace.notice {
            HStack { Text(notice); Button(L10n.text("Dismiss"), systemImage: "xmark") { workspace.notice = nil }.labelStyle(.iconOnly) }
                .padding(12).background(Theme.ink2, in: RoundedRectangle(cornerRadius: 10))
                .padding(.trailing, 16).padding(.bottom, 126)
        }
    }
    private func restoreWindow() {
        if !didRestore {
            if workspace.context.restoresWindow, let snapshot = MacWindowState.decode(savedWindow, account: workspace.context.accountScope) {
                let destination = MacDestination(rawValue: snapshot.destination)
                if workspace.selection != destination { restoredSelection = destination }
                snapshot.restore(to: workspace)
                visibility = snapshot.showsSidebar ? .all : .detailOnly
            }
            didRestore = true
        }
        MacCommandState.shared.activate(workspace)
    }

    private func saveWindow() {
        guard didRestore, workspace.context.restoresWindow else { return }
        guard workspace.context.isCurrent() else { savedWindow = ""; return }
        savedWindow = MacWindowState(workspace: workspace, showsSidebar: visibility != .detailOnly).encoded()
    }

    private func link(_ destination: MacDestination) -> some View {
        NavigationLink(value: destination) {
            Label(destination.title, systemImage: destination.symbol)
                .accessibilityIdentifier("mac.nav.\(destination.rawValue)")
        }
        .listItemTint(Theme.accent)
        .dropDestination(for: MacMusicTransfer.self) { values, _ in
            guard destination == .playlists else { return false }
            return workspace.choosePlaylistForDrop(values)
        }
    }
}

private struct MacRenamePlaylistSheet: View {
    let playlist: Playlist
    @Bindable var workspace: MacWorkspace
    @Environment(\.dismiss) private var dismiss
    @FocusState private var editingName: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.text("Rename playlist")).font(.title2.bold())
            TextField(L10n.text("Playlist name"), text: $workspace.renamePlaylistDraft)
                .textFieldStyle(.roundedBorder)
                .focused($editingName)
                .onSubmit { save() }
            HStack {
                Spacer()
                Button(L10n.text("Cancel")) { workspace.renamingPlaylist = nil; dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(L10n.text("Save")) { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(workspace.renamePlaylistDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24).frame(width: 400)
        .onAppear { editingName = true }
        .onChange(of: editingName) { _, now in workspace.isEditingText = now }
        .onDisappear { workspace.isEditingText = false }
    }

    private func save() {
        let trimmed = workspace.renamePlaylistDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        workspace.renamingPlaylist = nil
        dismiss()
        guard trimmed != playlist.name else { return }
        Task { await workspace.renamePlaylist(playlist, name: trimmed) }
    }
}

private struct MacDestinationView: View {
    let destination: MacDestination
    let workspace: MacWorkspace
    var body: some View {
        Group {
            switch destination {
            case .home: MacHomeView(workspace: workspace)
            case .search: MacSearchView(workspace: workspace)
            case .favorites: MacFavoritesView(workspace: workspace)
            case .downloads: MacDownloadsView(workspace: workspace)
            default:
                MacLibraryView(content: LibraryContent(kind: kind), title: destination.title, workspace: workspace)
            }
        }
        .background(Theme.ink)
        .accessibilityIdentifier("mac.destination.\(destination.rawValue)")
        .navigationTitle(destination.title)
    }
    private var kind: LibraryKind {
        switch destination {
        case .artists: .artists
        case .tracks: .tracks
        case .genres: .genres
        case .playlists: .playlists
        default: .albums
        }
    }
}
