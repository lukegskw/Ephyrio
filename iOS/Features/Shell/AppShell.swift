import SwiftUI
import JellyCore

/// The iOS navigation shell. Each tab keeps its own stack; all of them observe the same player.
struct AppShell: View {
    let player: PlayerEngine
    let home: HomeModel
    let library: LibraryModel
    let search: SearchModel
    let details: DetailsProvider
    /// Asks the server to favorite or unfavorite a track (the Now Playing heart).
    let favorite: @MainActor (Track, Bool) async -> Void
    /// Returns false for an empty selection. Authentication and queue changes belong to the caller.
    let play: @MainActor (PlaybackRequest) async throws -> Bool
    let signOut: @MainActor () async -> Void

    private enum AppTab: Hashable { case home, search, library, downloads }
    @State private var selection: AppTab = AppShell.startTab
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var loadTask: Task<Void, Never>?
    @State private var isSigningOut = false
    @State private var showsNowPlaying = false

    var body: some View {
        TabView(selection: $selection) {
            tab(title: "Home") {
                HomeView(model: home, player: player, isStartingPlayback: isLoading, playbackError: loadError, play: startPlayback)
            }
                .tabItem { Label("Home", systemImage: "house.fill") }
                .tag(AppTab.home)
            tab(title: "Search") {
                SearchView(model: search, player: player, play: startPlayback)
            }
            .tabItem { Label("Search", systemImage: "magnifyingglass") }
            .tag(AppTab.search)
            tab(title: "Library") {
                LibraryView(model: library, player: player, play: startPlayback)
            }
            .tabItem { Label("Library", systemImage: "square.stack.fill") }
            .tag(AppTab.library)
            tab(title: "Downloads") {
                comingSoon("Listen offline", symbol: "arrow.down.circle",
                           description: "Keep your music close, wherever you go. Downloads are coming soon.")
            }
            .tabItem { Label("Downloads", systemImage: "arrow.down.circle.fill") }
            .tag(AppTab.downloads)
        }
        .tabViewStyle(.tabBarOnly)
        .jellyBeatTheme()
        .disabled(isSigningOut)
        .fullScreenCover(isPresented: $showsNowPlaying) {
            NowPlayingView(player: player, favorite: favorite) { showsNowPlaying = false }
                .jellyBeatTheme()
        }
        .onDisappear { loadTask?.cancel() }
    }

    /// DEBUG only: `--start-tab library` opens the preview shell on that tab (for screenshots and UI tests).
    private static var startTab: AppTab {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--start-tab"), arguments.indices.contains(index + 1) {
            switch arguments[index + 1] {
            case "search": return .search
            case "library": return .library
            case "downloads": return .downloads
            default: break
            }
        }
        #endif
        return .home
    }

    private func tab<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        // A sibling footer reserves real layout space for every pushed destination. Insetting the whole
        // NavigationStack left the final Home shelf behind the player on the current iOS runtime.
        VStack(spacing: 0) {
            NavigationStack {
                content()
                    // Registered once per tab: any screen in it (Home, Library, another detail) can push these.
                    .navigationDestination(for: Album.self) { album in
                        AlbumDetailView(album: album, details: details, player: player, request: startPlayback)
                    }
                    .navigationDestination(for: Artist.self) { artist in
                        ArtistDetailView(artist: artist, details: details, player: player, request: startPlayback)
                    }
                    .navigationDestination(for: Playlist.self) { playlist in
                        PlaylistDetailView(playlist: playlist, details: details, player: player, request: startPlayback)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.ink.ignoresSafeArea())
                    .navigationTitle(title)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Menu {
                                Button("Sign out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                                    isSigningOut = true
                                    loadTask?.cancel()
                                    Task { await signOut() }
                                }
                            } label: {
                                Image(systemName: "person.crop.circle")
                                    .font(.title3)
                                    .foregroundStyle(Theme.text)
                            }
                            .accessibilityLabel("Account")
                        }
                    }
            }
            if player.currentTrack != nil {
                MiniPlayer(player: player) { showsNowPlaying = true }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 6)
                    .background(Theme.ink)
            }
        }
        .toolbarBackground(Theme.ink2, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
    }

    private func comingSoon(_ title: String, symbol: String, description: String) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol).foregroundStyle(Theme.text)
        } description: {
            Text(description).foregroundStyle(Theme.muted)
        }
    }

    private func startPlayback(_ request: PlaybackRequest) {
        guard !isLoading else { return }
        isLoading = true
        loadError = nil
        loadTask = Task { @MainActor in
            defer { isLoading = false; loadTask = nil }
            do {
                let hasMusic = try await play(request)
                guard !Task.isCancelled else { return }
                if !hasMusic { loadError = "No tracks found for this selection. Try another album or mix." }
            } catch is CancellationError {
                // Leaving the signed-in shell cancels the request without surfacing an error.
            } catch {
                guard !Task.isCancelled else { return }
                loadError = "Couldn't load your music. Check your connection and try again."
            }
        }
    }
}

#if DEBUG
#Preview("iOS shell · playing") { ShellPreview(queued: true) }
#Preview("iOS shell · empty") { ShellPreview(queued: false) }
#endif
