import SwiftUI
import JellyCore

/// The iOS navigation shell. Each tab keeps its own stack; all of them observe the same player.
struct AppShell: View {
    let player: PlayerEngine
    let sleepTimer: SleepTimer
    let lyrics: LyricsModel
    let chromecast: ChromecastService
    var isOnline: Bool = true
    var remoteSessions: RemoteSessionController? = nil
    let home: HomeModel
    let library: LibraryModel
    let search: SearchModel
    let details: DetailsProvider
    let editor: PlaylistEditor
    let settings: SettingsContext
    /// Asks the server to favorite or unfavorite an item; true when it accepted.
    let favorite: @MainActor (String, Bool) async -> Bool
    /// Returns false for an empty selection. Authentication and queue changes belong to the caller.
    let play: @MainActor (PlaybackRequest) async throws -> Bool
    let signOut: @MainActor () async -> Void
    var downloads: DownloadManager? = nil
    var download: (@MainActor (EnqueueSource) async throws -> Void)? = nil

    private enum AppTab: Hashable { case home, search, library, downloads }
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: AppTab = AppShell.startTab
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var loadTask: Task<Void, Never>?
    @State private var isSigningOut = false
    @State private var showsNowPlaying: Bool = {
        #if DEBUG
        return StoreCaptureMode.isActive && ["player", "queue", "equalizer"].contains(StoreCaptureMode.scene)
        #else
        return false
        #endif
    }()
    @State private var showsSettings = false
    @State private var coverPlaylistSource: PlaylistSource?
    @State private var homePath = NavigationPath()
    @State private var searchPath = NavigationPath()
    @State private var libraryPath = NavigationPath()
    @State private var downloadsPath = NavigationPath()
    @State private var favorites = FavoriteStore()
    @State private var toast: String?
    @State private var playlistSource: PlaylistSource?

    var body: some View {
        let textSize = dynamicTypeSize
        TabView(selection: $selection) {
            tab(title: L10n.text("Home"), path: $homePath) {
                HomeView(model: home, player: player, isStartingPlayback: isLoading, playbackError: loadError, play: startPlayback)
            }
                .tabItem { Label(L10n.text("Home"), systemImage: "house.fill") }
                .tag(AppTab.home)
            tab(title: L10n.text("Search"), path: $searchPath) {
                SearchView(model: search, player: player, play: startPlayback)
            }
            .tabItem { Label(L10n.text("Search"), systemImage: "magnifyingglass") }
            .tag(AppTab.search)
            tab(title: L10n.text("Library"), path: $libraryPath) {
                LibraryView(model: library, player: player, play: startPlayback)
            }
            .tabItem { Label(L10n.text("Library"), systemImage: "square.stack.fill") }
            .tag(AppTab.library)
            tab(title: L10n.text("Downloads"), path: $downloadsPath) {
                if let downloads { DownloadsView(manager: downloads, player: player, play: startPlayback, streaming: settings.streaming) }
                else { ContentUnavailableView(L10n.text("No downloads"), systemImage: "arrow.down.circle", description: Text(L10n.text("Download music from a song, album, artist or playlist menu."))) }
            }
            .tabItem { Label(L10n.text("Downloads"), systemImage: "arrow.down.circle.fill") }
            .tag(AppTab.downloads)
        }
        .tabViewStyle(.tabBarOnly)
        .ephyrioTheme()
        .disabled(isSigningOut)
        // A sheet, not a full-screen cover: dragging it down closes it, like the players of other music apps.
        .sheet(isPresented: $showsNowPlaying) {
            // "Go to album" from the player closes it first, then navigates in the tab underneath. The playlist sheet and
            // the confirmation message live inside the player: the ones of the shell are hidden behind it.
            var actions = itemActions
            let open = itemActions.open
            actions.open = { destination in showsNowPlaying = false; open(destination) }
            actions.addToPlaylist = { coverPlaylistSource = $0 }
            return NowPlayingView(player: player, sleepTimer: sleepTimer, lyrics: lyrics, chromecast: chromecast, isOnline: isOnline, remoteSessions: remoteSessions, streaming: settings.streaming) { showsNowPlaying = false }
                .environment(\.dynamicTypeSize, textSize)
                .environment(\.itemActions, actions)
                .environment(\.downloadManager, downloads)
                .sheet(item: $coverPlaylistSource) { source in
                    PlaylistPickerView(source: source, editor: editor, details: details, done: { name in
                        coverPlaylistSource = nil
                        library.reloadLists(of: .playlists)
                        toast = L10n.text("Added to \(name)")
                    }, cancel: { coverPlaylistSource = nil })
                    .ephyrioTheme()
                }
                .actionToast($toast, bottomPadding: 96)
                .presentationDragIndicator(.visible)
                .presentationBackground(Theme.ink)
                .presentationSizing(.page)
                .ephyrioTheme()
        }
        .sheet(item: $playlistSource) { source in
            PlaylistPickerView(source: source, editor: editor, details: details, done: { name in
                playlistSource = nil
                library.reloadLists(of: .playlists)
                toast = L10n.text("Added to \(name)")
            }, cancel: { playlistSource = nil })
            .ephyrioTheme()
        }
        .sheet(isPresented: $showsSettings) {
            SettingsView(context: settingsContext, signOut: beginSignOut, close: { showsSettings = false })
                .environment(\.dynamicTypeSize, textSize)
                .ephyrioTheme()
        }
        // While the player is up it shows the message itself (below); two copies would confuse people and tests.
        .actionToast(showsNowPlaying ? .constant(nil) : $toast, bottomPadding: 150)
        .environment(\.itemActions, itemActions)
        .environment(\.favoriteStore, favorites)
        .environment(\.downloadManager, downloads)
        .onDisappear { loadTask?.cancel() }
        .animation(reduceMotion ? nil : .snappy, value: player.currentTrack == nil)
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

    private func tab<Content: View>(title: String, path: Binding<NavigationPath>, @ViewBuilder content: () -> Content) -> some View {
        // A sibling footer reserves real layout space for every pushed destination. Insetting the whole
        // NavigationStack left the final Home shelf behind the player on the current iOS runtime.
        VStack(spacing: 0) {
            NavigationStack(path: path) {
                content()
                    // Registered once per tab: any screen in it (Home, Library, another detail) can push these.
                    .navigationDestination(for: Album.self) { album in
                        AlbumDetailView(album: album, details: details, player: player, request: startPlayback)
                    }
                    .navigationDestination(for: Artist.self) { artist in
                        ArtistDetailView(artist: artist, details: details, player: player, request: startPlayback)
                    }
                    .navigationDestination(for: Playlist.self) { playlist in
                        PlaylistDetailView(playlist: playlist, details: details, player: player, editor: editor,
                                           request: startPlayback,
                                           onPlaylistChanged: { library.reloadLists(of: .playlists) },
                                           onPlaylistDeleted: { library.reloadLists(of: .playlists) })
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.ink.ignoresSafeArea())
                    .navigationTitle(title)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Menu {
                                Button(L10n.text("Settings"), systemImage: "gearshape") { showsSettings = true }
                                Button(L10n.text("Sign out"), systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { beginSignOut() }
                            } label: {
                                Image(systemName: "person.crop.circle")
                                    .font(.title3)
                                    .foregroundStyle(Theme.text)
                            }
                            .accessibilityLabel(L10n.text("Account"))
                        }
                    }
            }
            if player.currentTrack != nil {
                // Swiping the mini-player away stops the music and empties the queue; with nothing queued it is gone.
                MiniPlayer(player: player, castDeviceName: chromecast.connectedDevice?.name, onOpen: { showsNowPlaying = true }, onDismiss: { player.stop() })
                    .transition(.opacity)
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

    /// The settings context, with the recent searches of this shell added.
    private var settingsContext: SettingsContext {
        SettingsContext(streaming: settings.streaming, userName: settings.userName, serverAddress: settings.serverAddress,
                        appVersion: settings.appVersion, cacheBytes: settings.cacheBytes, clearCaches: settings.clearCaches,
                        clearRecentSearches: { search.clearRecents() }, librarySync: settings.librarySync, synchronize: settings.synchronize,
                        savedSessions: settings.savedSessions, activeSession: settings.activeSession,
                        switchAccount: settings.switchAccount, removeAccount: settings.removeAccount,
                        auth: settings.auth, libraryFilter: settings.libraryFilter, loadLibraries: settings.loadLibraries)
    }

    private func beginSignOut() {
        isSigningOut = true
        loadTask?.cancel()
        Task { await signOut() }
    }

    // MARK: Menu actions

    private var itemActions: ItemActions {
        var result = ItemActions(
            playNext: { enqueue($0, next: true) },
            addToQueue: { enqueue($0, next: false) },
            open: { open($0) },
            addToPlaylist: { playlistSource = $0 },
            setFavorite: { id, wanted in
                Task { @MainActor in
                    if await favorite(id, wanted) {
                        favorites.record(id, isFavorite: wanted)
                        toast = wanted ? L10n.text("Added to favorites") : L10n.text("Removed from favorites")
                    } else {
                        toast = L10n.text("Couldn't update favorites")
                    }
                }
            })
        if let download {
            result.download = { source in
                Task { @MainActor in
                    do { try await download(source); toast = L10n.text("Added to downloads") }
                    catch is CancellationError {} catch { toast = L10n.text("Couldn't download this selection. Try again when connected.") }
                }
            }
        }
        return result
    }

    /// Pushes onto whichever tab is showing.
    private func open(_ destination: Destination) {
        func push<Value: Hashable>(_ value: Value) {
            switch selection {
            case .home: homePath.append(value)
            case .search: searchPath.append(value)
            case .library: libraryPath.append(value)
            case .downloads: downloadsPath.append(value)
            }
        }
        switch destination {
        case .album(let album): push(album)
        case .artist(let artist): push(artist)
        }
    }

    /// Not gated by `isLoading`: adding to the queue should work while something else is loading.
    private func enqueue(_ source: EnqueueSource, next: Bool) {
        Task { @MainActor in
            do {
                let added = try await play(.enqueue(source, next: next))
                guard !Task.isCancelled else { return }
                toast = added ? (next ? L10n.text("Playing next") : L10n.text("Added to queue")) : L10n.text("Nothing to add")
            } catch is CancellationError {
            } catch {
                toast = L10n.text("Couldn't load that. Check your connection and try again.")
            }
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
                if !hasMusic { loadError = L10n.text("No tracks found for this selection. Try another album or mix.") }
            } catch is CancellationError {
                // Leaving the signed-in shell cancels the request without surfacing an error.
            } catch {
                guard !Task.isCancelled else { return }
                loadError = L10n.text("Couldn't load your music. Check your connection and try again.")
            }
        }
    }
}

#if DEBUG
#Preview("iOS shell · playing") { ShellPreview(queued: true) }
#Preview("iOS shell · empty") { ShellPreview(queued: false) }
#endif
