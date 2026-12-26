import SwiftUI
import UIKit
import JellyCore

/// The TV consumes the same account services and one engine as every other surface.
@MainActor struct TVContext {
    let player: PlayerEngine
    let sleepTimer: SleepTimer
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
    var lyrics: LyricsModel = LyricsModel { _ in nil }
    var savedSessions: [UserSession] = []
    var activeSession: UserSession? = nil
    var switchAccount: (@MainActor (UserSession) async -> Void)? = nil
    var removeAccount: (@MainActor (UserSession) async -> Void)? = nil
    var auth: AuthService? = nil
    var libraryFilter: MusicLibraryFilterModel? = nil
    var loadLibraries: (@MainActor () async -> Void)? = nil

    static func live(session: UserSession) -> TVContext {
        let environment = AppEnvironment.shared
        return TVContext(player: environment.player, sleepTimer: environment.sleepTimer, home: environment.homeModel(for: session),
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
                         refreshFavorite: { await environment.refreshFavorite(id: $0, for: session) },
                         lyrics: environment.lyricsModel(for: session),
                         savedSessions: environment.auth.sessions,
                         activeSession: session,
                         switchAccount: { await environment.switchAccount(to: $0) },
                         removeAccount: { await environment.removeAccount($0) },
                         auth: environment.auth,
                         libraryFilter: environment.musicLibraryFilter(for: session),
                         loadLibraries: { await environment.loadMusicLibraries(for: session) })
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
        TVTabAccess.configureAppearance()
    }

    var body: some View {
        TabView(selection: $tab) {
            stack { TVHomeView(model: context.home, request: start) }
                .tabItem { Label(L10n.text("Home"), systemImage: "house.fill") }.tag(TVTab.home)
            stack { TVLibraryView() }
                .tabItem { Label(L10n.text("Library"), systemImage: "rectangle.stack.fill") }.tag(TVTab.library)
            stack { TVSearchView(model: context.search, request: start) }
                .tabItem { Label(L10n.text("Search"), systemImage: "magnifyingglass") }.tag(TVTab.search)
            NavigationStack { TVNowPlayingView(context: context) }
                .tabItem { Label(L10n.text("Now Playing"), systemImage: "play.circle.fill") }.tag(TVTab.nowPlaying)
            NavigationStack { TVSettingsView(context: context) }
                .tabItem { Label(L10n.text("Settings"), systemImage: "gearshape.fill") }.tag(TVTab.settings)
        }
        .onPlayPauseCommand { context.player.togglePlayPause() }
        .onDisappear { playTask?.cancel() }
        .alert(L10n.text("Playback"), isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button(L10n.text("OK")) { message = nil }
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
                if started { tab = .nowPlaying } else { message = L10n.text("No songs available for this selection.") }
            } catch is CancellationError {} catch {
                guard !Task.isCancelled else { return }
                message = L10n.text("Couldn't play this selection. Check your connection and try again.")
            }
        }
    }
}

private struct TVSettingsView: View {
    let context: TVContext
    @State private var confirmsSignOut = false
    @State private var confirmsClear = false
    @State private var showsQuality = false
    @State private var showsReplayGain = false
    @State private var showsCrossfade = false
    @State private var showsEqualizer = false
    @State private var showsMusicLibrary = false
    @State private var showsAddAccount = false
    @State private var status = ""
    @State private var tabAccess = TVTabAccess()
    private var otherSessions: [UserSession] {
        context.savedSessions.filter { $0 != context.activeSession }
    }

    private var qualityTitle: String {
        let quality = context.streaming.quality(for: .wifi)
        return quality == .original ? L10n.text("Original quality") : L10n.text("\(quality.rawValue) kbps")
    }

    private func selectedLibraryName(_ filter: MusicLibraryFilterModel) -> String {
        guard let id = filter.selectedLibraryID, let library = filter.libraries.first(where: { $0.id == id }) else {
            return L10n.text("All music libraries")
        }
        return library.name
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                section(L10n.text("Language")) {
                    AppLanguagePicker()
                }

                section(L10n.text("Account")) {
                    VStack(spacing: 0) {
                        infoRow(L10n.text("User"), value: context.userName)
                        Divider().overlay(Theme.line)
                        infoRow(L10n.text("Server"), value: context.serverName)
                        Divider().overlay(Theme.line)
                        infoRow(L10n.text("Version"), value: RootView.versionText)
                    }
                    .background(Theme.ink2, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.line, lineWidth: 1.5) }
                    if !otherSessions.isEmpty {
                        VStack(spacing: 12) {
                            ForEach(otherSessions, id: \.self) { session in
                                Button {
                                    Task { await context.switchAccount?(session) }
                                } label: {
                                    HStack(spacing: 16) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(session.userName)
                                            Text(session.serverURL.host() ?? session.serverURL.absoluteString)
                                                .font(.footnote)
                                                .foregroundStyle(Theme.muted)
                                        }
                                        Spacer(minLength: 16)
                                        Image(systemName: "arrow.left.arrow.right").opacity(0.7)
                                    }
                                }
                                .jellyRowButton()
                                .contextMenu {
                                    Button(L10n.text("Remove account"), role: .destructive) {
                                        Task { await context.removeAccount?(session) }
                                    }
                                }
                                .accessibilityIdentifier("tv.settings.account.\(session.userName)")
                            }
                        }
                    }
                    if context.auth != nil, context.switchAccount != nil {
                        Button {
                            showsAddAccount = true
                        } label: {
                            HStack(spacing: 16) {
                                Text(L10n.text("Add account"))
                                Spacer(minLength: 16)
                                Image(systemName: "plus").font(.footnote.weight(.semibold)).opacity(0.7)
                            }
                        }
                        .jellyRowButton()
                        .accessibilityIdentifier("tv.settings.addAccount")
                    }
                }

                if let libraryFilter = context.libraryFilter {
                    section(L10n.text("Music library")) {
                        Button {
                            showsMusicLibrary = true
                        } label: {
                            HStack(spacing: 16) {
                                Text(L10n.text("Music library"))
                                Spacer(minLength: 16)
                                Text(selectedLibraryName(libraryFilter)).opacity(0.85)
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).opacity(0.7)
                            }
                        }
                        .jellyRowButton()
                        .accessibilityIdentifier("tv.settings.musicLibrary")
                    }
                }

                section(L10n.text("Streaming quality")) {
                    Button {
                        showsQuality = true
                    } label: {
                        HStack(spacing: 16) {
                            Text(L10n.text("Wi-Fi / Ethernet"))
                            Spacer(minLength: 16)
                            Text(qualityTitle).opacity(0.85)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).opacity(0.7)
                        }
                    }
                    .jellyRowButton()
                    .accessibilityIdentifier("tv.settings.quality")
                    Text(L10n.text("Changes apply immediately to streamed songs."))
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }

                section(L10n.text("Playback")) {
                    Button {
                        context.streaming.setAutoplay(!context.streaming.autoplay)
                    } label: {
                        HStack(spacing: 16) {
                            Text(L10n.text("Autoplay"))
                            Spacer(minLength: 16)
                            Text(context.streaming.autoplay ? L10n.text("On") : L10n.text("Off")).opacity(0.85)
                        }
                    }
                    .jellyRowButton()
                    .accessibilityIdentifier("tv.settings.autoplay")
                    Text(L10n.text("Keep playing similar songs from your library when your queue ends."))
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                    Button {
                        showsReplayGain = true
                    } label: {
                        HStack(spacing: 16) {
                            Text(L10n.text("Volume normalization"))
                            Spacer(minLength: 16)
                            Text(context.streaming.replayGain.displayName).opacity(0.85)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).opacity(0.7)
                        }
                    }
                    .jellyRowButton()
                    .accessibilityIdentifier("tv.settings.replayGain")
                    Text(L10n.text("Balances loudness across songs using ReplayGain tags from your server."))
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                    Button {
                        showsCrossfade = true
                    } label: {
                        HStack(spacing: 16) {
                            Text(L10n.text("Crossfade"))
                            Spacer(minLength: 16)
                            Text(CrossfadeCopy.label(for: context.streaming.crossfadeSeconds)).opacity(0.85)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).opacity(0.7)
                        }
                    }
                    .jellyRowButton()
                    .accessibilityIdentifier("tv.settings.crossfade")
                    Text(L10n.text("Smoothly blends the end of one song into the start of the next."))
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                    Button {
                        showsEqualizer = true
                    } label: {
                        HStack(spacing: 16) {
                            Text(L10n.text("Equalizer"))
                            Spacer(minLength: 16)
                            Text(EqualizerCopy.summary(for: context.streaming.equalizer)).opacity(0.85)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).opacity(0.7)
                        }
                    }
                    .jellyRowButton()
                    .accessibilityIdentifier("tv.settings.equalizer")
                }

                if let sync = context.librarySync, let synchronize = context.synchronize {
                    section(L10n.text("Library sync")) {
                        if let error = sync.error { Text(L10n.key(error)).foregroundStyle(Theme.gold) }
                        Button {
                            Task { await synchronize() }
                        } label: {
                            HStack(spacing: 16) {
                                if sync.isSyncing {
                                    ProgressView()
                                }
                                Text(sync.isSyncing ? L10n.text("Syncing library…") : L10n.text("Sync library now"))
                            }
                        }
                        .jellyRowButton()
                        .disabled(sync.isSyncing)
                        .accessibilityIdentifier("tv.settings.sync")
                    }
                }

                section(L10n.text("Storage")) {
                    Button {
                        confirmsClear = true
                    } label: {
                        Text(L10n.text("Clear cached covers and library"))
                    }
                    .jellyRowButton()
                    Button {
                        context.search.clearRecents()
                        status = L10n.text("Recent searches cleared")
                    } label: {
                        Text(L10n.text("Clear recent searches"))
                    }
                    .jellyRowButton()
                    if !status.isEmpty { Text(status).foregroundStyle(Theme.muted) }
                }

                section(L10n.text("About")) {
                    WhatsNewButton().jellyRowButton()
                    RateAppButton().jellyRowButton()
                    SupportButton().jellyRowButton()
                    PrivacyPolicyButton().jellyRowButton()
                    LicensesButton().jellyRowButton()
                }

                Button(role: .destructive) {
                    confirmsSignOut = true
                } label: {
                    Text(L10n.text("Sign out"))
                }
                .jellyRowButton()
                .accessibilityIdentifier("tv.settings.signout")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 70)
            .padding(.vertical, 48)
        }
        .background(TVTabBridge(access: tabAccess).frame(width: 0, height: 0))
        .task { if context.libraryFilter != nil { await context.loadLibraries?() } }
        .sheet(isPresented: $showsQuality) {
            TVQualitySheet(streaming: context.streaming) { showsQuality = false }
        }
        .sheet(isPresented: $showsReplayGain) {
            TVReplayGainSheet(streaming: context.streaming) { showsReplayGain = false }
        }
        .sheet(isPresented: $showsCrossfade) {
            TVCrossfadeSheet(streaming: context.streaming) { showsCrossfade = false }
        }
        .sheet(isPresented: $showsEqualizer) {
            TVEqualizerView(streaming: context.streaming) { showsEqualizer = false }
        }
        .sheet(isPresented: $showsMusicLibrary) {
            if let libraryFilter = context.libraryFilter {
                TVMusicLibrarySheet(filter: libraryFilter, loadLibraries: context.loadLibraries) { showsMusicLibrary = false }
            }
        }
        .sheet(isPresented: $showsAddAccount) {
            if let auth = context.auth {
                OnboardingView(auth: auth, activateOnSignIn: false) { newSession in
                    showsAddAccount = false
                    Task { await context.switchAccount?(newSession) }
                }
                .onExitCommand { showsAddAccount = false }
                .ephyrioTheme()
            }
        }
        .confirmationDialog(L10n.text("Clear cached data?"), isPresented: $confirmsClear, titleVisibility: .visible) {
            Button(L10n.text("Clear cache"), role: .destructive) { Task { await context.clearCaches(); status = L10n.text("Cache cleared") } }
        }
        .confirmationDialog(L10n.text("Sign out of Ephyrio?"), isPresented: $confirmsSignOut, titleVisibility: .visible) {
            Button(L10n.text("Sign out now"), role: .destructive) { Task { await context.signOut() } }
        } message: { Text(L10n.text("Playback stops and the queue is cleared on this Apple TV.")) }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.headline).foregroundStyle(Theme.muted)
            content()
        }
    }

    private func infoRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(Theme.text)
            Spacer(minLength: 16)
            Text(value).foregroundStyle(Theme.muted).lineLimit(1)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 18)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel("\(title), \(value)")
    }
}

private struct TVQualitySheet: View {
    let streaming: StreamingSettingsModel
    let close: () -> Void

    var body: some View {
        let current = streaming.quality(for: .wifi)
        VStack(spacing: 28) {
            Text(L10n.text("Wi-Fi / Ethernet")).font(.title2.bold())
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(StreamQuality.allCases, id: \.self) { quality in
                        let selected = current == quality
                        Button {
                            streaming.setQuality(quality, for: .wifi)
                            close()
                        } label: {
                            HStack {
                                Text(quality == .original ? L10n.text("Original quality") : L10n.text("\(quality.rawValue) kbps"))
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark").fontWeight(.bold)
                                }
                            }
                        }
                        .jellyRowButton(isActive: selected)
                    }
                }
                .padding(.horizontal, 70)
                .padding(.vertical, 16)
            }
            Button(L10n.text("Done"), action: close)
                .jellySecondaryButton()
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ephyrioTheme()
        .onExitCommand(perform: close)
    }
}

private extension ReplayGainMode {
    @MainActor var displayName: String {
        switch self {
        case .off: L10n.text("Off")
        case .track: L10n.text("Track")
        case .album: L10n.text("Album")
        }
    }
}

private struct TVReplayGainSheet: View {
    let streaming: StreamingSettingsModel
    let close: () -> Void

    var body: some View {
        let current = streaming.replayGain
        VStack(spacing: 28) {
            Text(L10n.text("Volume normalization")).font(.title2.bold())
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(ReplayGainMode.allCases, id: \.self) { mode in
                        let selected = current == mode
                        Button {
                            streaming.setReplayGain(mode)
                            close()
                        } label: {
                            HStack {
                                Text(mode.displayName)
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark").fontWeight(.bold)
                                }
                            }
                        }
                        .jellyRowButton(isActive: selected)
                        .accessibilityIdentifier("tv.settings.replayGain.\(mode.rawValue)")
                    }
                }
                .padding(.horizontal, 70)
                .padding(.vertical, 16)
            }
            Button(L10n.text("Done"), action: close)
                .jellySecondaryButton()
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ephyrioTheme()
        .onExitCommand(perform: close)
    }
}

private struct TVCrossfadeSheet: View {
    let streaming: StreamingSettingsModel
    let close: () -> Void

    var body: some View {
        let current = streaming.crossfadeSeconds
        VStack(spacing: 28) {
            Text(L10n.text("Crossfade")).font(.title2.bold())
            Text(L10n.text("Smoothly blends the end of one song into the start of the next."))
                .font(.footnote)
                .foregroundStyle(Theme.muted)
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(CrossfadeSettings.presets, id: \.self) { seconds in
                        let selected = current == seconds
                        Button {
                            streaming.setCrossfadeSeconds(seconds)
                            close()
                        } label: {
                            HStack {
                                Text(CrossfadeCopy.label(for: seconds))
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark").fontWeight(.bold)
                                }
                            }
                        }
                        .jellyRowButton(isActive: selected)
                        .accessibilityIdentifier("tv.settings.crossfade.\(seconds)")
                    }
                }
                .padding(.horizontal, 70)
                .padding(.vertical, 16)
            }
            Button(L10n.text("Done"), action: close)
                .jellySecondaryButton()
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ephyrioTheme()
        .onExitCommand(perform: close)
    }
}

private struct TVMusicLibrarySheet: View {
    let filter: MusicLibraryFilterModel
    let loadLibraries: (@MainActor () async -> Void)?
    let close: () -> Void

    var body: some View {
        VStack(spacing: 28) {
            Text(L10n.text("Music library")).font(.title2.bold())
            ScrollView {
                VStack(spacing: 14) {
                    option(title: L10n.text("All music libraries"), id: nil, identifier: "tv.settings.musicLibrary.all")
                    ForEach(filter.libraries) { library in
                        option(title: library.name, id: library.id, identifier: "tv.settings.musicLibrary.\(library.id)")
                    }
                }
                .padding(.horizontal, 70)
                .padding(.vertical, 16)
            }
            Button(L10n.text("Done"), action: close)
                .jellySecondaryButton()
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ephyrioTheme()
        .task { await loadLibraries?() }
        .onExitCommand(perform: close)
    }

    private func option(title: String, id: String?, identifier: String) -> some View {
        let selected = filter.selectedLibraryID == id
        return Button {
            filter.select(id)
            close()
        } label: {
            HStack {
                Text(title)
                Spacer()
                if selected {
                    Image(systemName: "checkmark").fontWeight(.bold)
                }
            }
        }
        .jellyRowButton(isActive: selected)
        .accessibilityIdentifier(identifier)
    }
}

/// Keep the native tab bar appearance styled across updates without intercepting native Back/Up focus transitions.
@MainActor private final class TVTabAccess {
    static func makeTabBarAppearance() -> UITabBarAppearance {
        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.backgroundColor = UIColor(Theme.ink2.opacity(0.92))
        appearance.selectionIndicatorTintColor = UIColor(Theme.accent)

        let item = UITabBarItemAppearance()
        item.normal.iconColor = UIColor(Theme.text)
        item.normal.titleTextAttributes = [.foregroundColor: UIColor(Theme.text)]
        item.selected.iconColor = .white
        item.selected.titleTextAttributes = [.foregroundColor: UIColor.white]
        item.focused.iconColor = .white
        item.focused.titleTextAttributes = [.foregroundColor: UIColor.white]
        appearance.stackedLayoutAppearance = item
        appearance.inlineLayoutAppearance = item
        appearance.compactInlineLayoutAppearance = item
        return appearance
    }

    static func configureAppearance() {
        let appearance = makeTabBarAppearance()
        let bar = UITabBar.appearance()
        bar.standardAppearance = appearance
        bar.scrollEdgeAppearance = appearance
        bar.tintColor = UIColor(Theme.accent)
        bar.unselectedItemTintColor = UIColor(Theme.text)
    }

    func apply(to controller: UIViewController) {
        guard let tabBar = controller.tabBarController?.tabBar else { return }
        let appearance = Self.makeTabBarAppearance()
        tabBar.standardAppearance = appearance
        tabBar.scrollEdgeAppearance = appearance
        tabBar.tintColor = UIColor(Theme.accent)
        tabBar.unselectedItemTintColor = UIColor(Theme.text)
    }
}

private struct TVTabBridge: UIViewControllerRepresentable {
    let access: TVTabAccess
    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        access.apply(to: controller)
        return controller
    }
    func updateUIViewController(_ controller: UIViewController, context: Context) {
        access.apply(to: controller)
    }
}
