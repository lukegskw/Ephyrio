import SwiftUI
import UIKit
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
    var librarySync: LibrarySyncStatus? = nil
    var synchronize: (@MainActor () async -> Void)? = nil
    var refreshFavorite: @MainActor (String) async -> Void = { _ in }

    static func live(session: UserSession) -> TVContext {
        let environment = AppEnvironment.shared
        return TVContext(player: environment.player, home: environment.homeModel(for: session),
                         library: environment.libraryModel(for: session), search: environment.searchModel(for: session),
                         details: environment.detailsProvider(for: session), streaming: environment.streaming,
                         userName: session.userName, serverName: session.serverURL.host() ?? "Jellyfin",
                         play: { try await environment.play($0, for: session) },
                         favorite: {
                             guard environment.auth.session == session else { return false }
                             return await environment.setFavorite(id: $0, wanted: $1)
                         },
                         clearCaches: { await environment.clearCaches() }, signOut: { await environment.signOut() }, librarySync: environment.librarySync,
                         synchronize: { await environment.synchronizeLibrary(full: true) },
                         refreshFavorite: { await environment.refreshFavorite(id: $0, for: session) })
    }
}

enum TVTab: String, CaseIterable { case home, library, search, nowPlaying, settings }
enum TVRoute: Hashable { case item(LibraryEntry), library(LibraryContent) }

struct TVAppShell: View {
    let context: TVContext
    @State private var tab = TVTab.home
    @State private var message: String?
    @State private var playTask: Task<Void, Never>?

    init(context: TVContext, initialTab: TVTab = .home) {
        self.context = context
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        TabView(selection: $tab) {
            stack { TVHomeView(model: context.home, request: start) }
                .tabItem { Label("Home", systemImage: "house.fill") }.tag(TVTab.home)
            stack { TVLibraryView() }
                .tabItem { Label("Library", systemImage: "rectangle.stack.fill") }.tag(TVTab.library)
            stack { TVSearchView(model: context.search, request: start) }
                .tabItem { Label("Search", systemImage: "magnifyingglass") }.tag(TVTab.search)
            NavigationStack { TVNowPlayingView(context: context) }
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
    @State private var tabAccess = TVTabAccess()
    @FocusState private var focused: Control?
    private enum Control: Hashable { case quality, sync, cache, recents, signOut }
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
                .accessibilityIdentifier("tv.settings.quality")
                .focused($focused, equals: .quality)
                .foregroundStyle(focused == .quality ? Theme.ink : Theme.text)
                .onMoveCommand { if $0 == .up { tabAccess.revealTabs() } }
                Text("Changes apply to the next song.").foregroundStyle(Theme.muted)
            }
            if let sync = context.librarySync, let synchronize = context.synchronize {
                Section("Library cache") {
                    if sync.isSyncing { ProgressView("Syncing library…") }
                    if let error = sync.error { Text(error) }
                    Button("Sync library now") { Task { await synchronize() } }.disabled(sync.isSyncing)
                        .accessibilityIdentifier("tv.settings.sync")
                        .focused($focused, equals: .sync)
                        .foregroundStyle(focused == .sync ? Theme.ink : Theme.text)
                }
            }
            Section("Storage") {
                Button("Clear cached covers and library") { confirmsClear = true }
                    .focused($focused, equals: .cache)
                    .foregroundStyle(focused == .cache ? Theme.ink : Theme.text)
                Button("Clear recent searches") { context.search.clearRecents(); status = "Recent searches cleared" }
                    .focused($focused, equals: .recents)
                    .foregroundStyle(focused == .recents ? Theme.ink : Theme.text)
                if !status.isEmpty { Text(status) }
            }
            Button("Sign out", role: .destructive) { confirmsSignOut = true }
                .accessibilityIdentifier("tv.settings.signout")
                .focused($focused, equals: .signOut)
                .foregroundStyle(focused == .signOut ? Theme.ink : .red)
        }
        .background(TVTabBridge(access: tabAccess).frame(width: 0, height: 0))
        .onExitCommand { tabAccess.revealTabs() }
        .confirmationDialog("Clear cached data?", isPresented: $confirmsClear, titleVisibility: .visible) {
            Button("Clear cache", role: .destructive) { Task { await context.clearCaches(); status = "Cache cleared" } }
        }
        .confirmationDialog("Sign out of JellyBeat?", isPresented: $confirmsSignOut, titleVisibility: .visible) {
            Button("Sign out now", role: .destructive) { Task { await context.signOut() } }
        } message: { Text("Playback stops and the queue is cleared on this Apple TV.") }
    }
}

/// Keep the native tab controller; explicitly reveal its focus environment when leaving a long Settings form.
@MainActor private final class TVTabAccess {
    weak var controller: UIViewController?
    func revealTabs() {
        guard let tabs = controller?.tabBarController else { return }
        tabs.setTabBarHidden(false, animated: false)
        tabs.view.layoutIfNeeded()
        let system = UIFocusSystem(for: tabs.tabBar)
        system?.requestFocusUpdate(to: tabs.tabBar)
        system?.updateFocusIfNeeded()
    }
}

private struct TVTabBridge: UIViewControllerRepresentable {
    let access: TVTabAccess
    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController(); access.controller = controller; return controller
    }
    func updateUIViewController(_ controller: UIViewController, context: Context) { access.controller = controller }
}
