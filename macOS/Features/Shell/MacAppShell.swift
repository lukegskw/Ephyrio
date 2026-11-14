import SwiftUI
import JellyCore

enum MacDestination: String, CaseIterable, Identifiable {
    case home, search, albums, artists, tracks, genres, favorites, playlists
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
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
        Group {
            if let session = environment.auth.session {
                MacAppShell(context: .live(session)).id(session.serverID + "/" + session.userID)
            } else {
                OnboardingView(auth: environment.auth)
                    .frame(minWidth: 900, minHeight: 600)
            }
        }
            .environment(\.artworkStore, environment.auth.session.map { environment.artworkStore(for: $0) })
            .jellyBeatTheme()
            .launchAnimation()
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { environment.persister.flushNow() }
            }
    }
}

struct MacAppShell: View {
    @State private var workspace: MacWorkspace
    @FocusState private var contentFocused: Bool

    init(context: MacLibraryContext) {
        _workspace = State(initialValue: MacWorkspace(context: context))
    }

    var body: some View {
        @Bindable var workspace = workspace
        VStack(spacing: 0) {
            NavigationSplitView {
                List(selection: $workspace.selection) {
                    link(.home)
                    link(.search)
                    Section("Library") {
                        ForEach([MacDestination.albums, .artists, .tracks, .genres, .favorites]) { link($0) }
                    }
                    Section { link(.playlists) }
                }
                .listStyle(.sidebar)
                .navigationTitle("JellyBeat")
                .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 280)
            } detail: {
                NavigationStack(path: $workspace.path) {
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
            .navigationSplitViewStyle(.balanced)
            .inspector(isPresented: $workspace.showsQueue) {
                MacQueueInspector(player: workspace.player) { workspace.showsQueue = false }
                    .inspectorColumnWidth(min: 260, ideal: 300, max: 360)
            }
            MacPlayerBar(player: workspace.player, showsQueue: $workspace.showsQueue) { workspace.showsExpanded = true }
        }
        .frame(minWidth: 900, minHeight: 600)
        .onChange(of: workspace.selection) { _, _ in workspace.path = [] }
        .focusable(interactions: .edit)
        .focusEffectDisabled()
        .focused($contentFocused)
        .defaultFocus($contentFocused, true)
        .focusedSceneValue(\.macWorkspace, workspace)
        .onKeyPress(.space, phases: .down) { press in
            workspace.handleSpace(modifiers: press.modifiers) ? .handled : .ignored
        }
        .background(MacCommandWindowBridge(workspace: workspace).frame(width: 0, height: 0))
        .onAppear { MacCommandState.shared.activate(workspace) }
        .onDisappear { workspace.cancelPlaybackRequest(); MacCommandState.shared.release(workspace) }
        .sheet(isPresented: $workspace.showsExpanded) {
            MacExpandedNowPlaying(workspace: workspace) { workspace.showsQueue = true }
        }
        .overlay(alignment: .topTrailing) {
            if workspace.isLoadingPlayback { ProgressView().controlSize(.small).padding() }
        }
        .alert("Couldn't complete this action", isPresented: Binding(get: { workspace.error != nil }, set: { if !$0 { workspace.error = nil } })) {
            Button("OK") { workspace.error = nil }
        } message: { Text(workspace.error ?? "") }
    }

    private func link(_ destination: MacDestination) -> some View {
        NavigationLink(value: destination) {
            Label(destination.title, systemImage: destination.symbol)
                .accessibilityIdentifier("mac.nav.\(destination.rawValue)")
        }
        .listItemTint(Theme.accent)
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
