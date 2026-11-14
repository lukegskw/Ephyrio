import SwiftUI
import JellyCore

/// The TV consumes the same account services and one engine as every other surface.
@MainActor struct TVContext {
    let player: PlayerEngine
    let home: HomeModel
    let library: LibraryModel
    let search: SearchModel
    let details: DetailsProvider
    let streaming: StreamingSettingsModel
    let userName: String
    let serverName: String
    let play: @MainActor (PlaybackRequest) async throws -> Bool
    let favorite: @MainActor (String, Bool) async -> Bool
    let clearCaches: @MainActor () async -> Void
    let signOut: @MainActor () async -> Void

    static func live(session: UserSession) -> TVContext {
        let environment = AppEnvironment.shared
        return TVContext(player: environment.player, home: environment.homeModel(for: session),
                         library: environment.libraryModel(for: session), search: environment.searchModel(for: session),
                         details: environment.detailsProvider(for: session), streaming: environment.streaming,
                         userName: session.userName, serverName: session.serverURL.host() ?? "Jellyfin",
                         play: { try await environment.play($0, for: session) },
                         favorite: { await environment.setFavorite(id: $0, wanted: $1) },
                         clearCaches: { await environment.clearCaches() }, signOut: { await environment.signOut() })
    }
}

enum TVTab: String, CaseIterable { case home, library, search, nowPlaying, settings }
enum TVRoute: Hashable { case item(LibraryEntry), library(LibraryContent) }

struct TVAppShell: View {
    let context: TVContext
    @State private var tab = TVTab.home
    @State private var message: String?
    @State private var playTask: Task<Void, Never>?

    var body: some View {
        TabView(selection: $tab) {
            stack { TVHomeView(model: context.home, request: start) }
                .tabItem { Label("Home", systemImage: "house.fill") }.tag(TVTab.home)
            stack { TVLibraryView() }
                .tabItem { Label("Library", systemImage: "rectangle.stack.fill") }.tag(TVTab.library)
            stack { Text("Search your music").font(.title) }
                .tabItem { Label("Search", systemImage: "magnifyingglass") }.tag(TVTab.search)
            NavigationStack { basicPlayer }
                .tabItem { Label("Now Playing", systemImage: "play.circle.fill") }.tag(TVTab.nowPlaying)
            NavigationStack { TVSettingsView(context: context) }
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }.tag(TVTab.settings)
        }
        .onPlayPauseCommand { context.player.togglePlayPause() }
        .onDisappear { playTask?.cancel() }
        .alert("Playback", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }

    private func stack<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        NavigationStack {
            content().navigationDestination(for: TVRoute.self) { route in
                switch route {
                case .library(let content): TVLibraryPage(model: context.library, content: content, request: start)
                case .item(let entry): TVDetailView(entry: entry, provider: context.details, request: start)
                }
            }
        }
    }

    private var basicPlayer: some View {
        VStack(spacing: 32) {
            if let track = context.player.currentTrack {
                Text(track.title).font(.largeTitle.bold())
                Text(track.artistName).foregroundStyle(Theme.muted)
                Button(context.player.isPlaying ? "Pause" : "Play") { context.player.togglePlayPause() }
            } else { Text("Choose music from Home, Library or Search.").font(.title) }
        }.navigationTitle("Now Playing")
    }

    private func start(_ request: PlaybackRequest) {
        playTask?.cancel()
        playTask = Task {
            do {
                let started = try await context.play(request)
                guard !Task.isCancelled else { return }
                if started { tab = .nowPlaying } else { message = "No songs available for this selection." }
            } catch is CancellationError {} catch {
                guard !Task.isCancelled else { return }
                message = "Couldn't play this selection. Check your connection and try again."
            }
        }
    }
}

private struct TVSettingsView: View {
    let context: TVContext
    @State private var confirmsSignOut = false
    @State private var confirmsClear = false
    @State private var status = ""
    var body: some View {
        Form {
            Section("Account") {
                LabeledContent("User", value: context.userName)
                LabeledContent("Server", value: context.serverName)
                LabeledContent("Version", value: RootView.versionText)
            }
            Section("Streaming quality") {
                Picker("Wi-Fi / Ethernet", selection: Binding(get: { context.streaming.quality(for: .wifi) },
                                                              set: { context.streaming.setQuality($0, for: .wifi) })) {
                    ForEach(StreamQuality.allCases, id: \.self) { quality in
                        Text(quality == .original ? "Original quality" : "\(quality.rawValue) kbps").tag(quality)
                    }
                }
                Text("Changes apply to the next song.").foregroundStyle(Theme.muted)
            }
            Section("Storage") {
                Button("Clear cached covers and Home") { confirmsClear = true }
                Button("Clear recent searches") { context.search.clearRecents(); status = "Recent searches cleared" }
                if !status.isEmpty { Text(status) }
            }
            Button("Sign out", role: .destructive) { confirmsSignOut = true }
        }
        .navigationTitle("Settings")
        .confirmationDialog("Clear cached data?", isPresented: $confirmsClear, titleVisibility: .visible) {
            Button("Clear cache", role: .destructive) { Task { await context.clearCaches(); status = "Cache cleared" } }
        }
        .confirmationDialog("Sign out of JellyBeat?", isPresented: $confirmsSignOut, titleVisibility: .visible) {
            Button("Sign out now", role: .destructive) { Task { await context.signOut() } }
        } message: { Text("Playback stops and the queue is cleared on this Apple TV.") }
    }
}
