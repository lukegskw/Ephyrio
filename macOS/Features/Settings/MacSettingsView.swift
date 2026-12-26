import SwiftUI
import JellyCore

extension StreamQuality {
    @MainActor var displayName: String {
        switch self {
        case .original: L10n.text("Original quality")
        default: L10n.text("\(rawValue) kbps")
        }
    }
}

extension ReplayGainMode {
    @MainActor var displayName: String {
        switch self {
        case .off: L10n.text("Off")
        case .track: L10n.text("Track")
        case .album: L10n.text("Album")
        }
    }
}

struct MacSettingsRoot: View {
    #if DEBUG
    @State private var previewStreaming = StreamingSettingsModel(store: InMemoryStreamingSettings())
    #endif

    var body: some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-testing-mac") {
            MacSettingsView(streaming: previewStreaming, account: "Preview account", server: "Preview server",
                            cacheBytes: { 0 }, clearCache: {}, clearRecents: {}, signOut: {})
        } else { live }
        #else
        live
        #endif
    }

    private var live: some View {
        let env = AppEnvironment.shared
        return Group {
            if let session = env.auth.session {
                MacSettingsView(streaming: env.streaming, account: session.userName,
                                server: session.serverURL.absoluteString, cacheBytes: { env.imageCacheBytes },
                                clearCache: { await env.clearCaches() },
                                clearRecents: { env.searchModel(for: session).clearRecents() },
                                signOut: { await env.signOut() }, librarySync: env.librarySync,
                                synchronize: { await env.synchronizeLibrary(full: true) },
                                savedSessions: env.auth.sessions, activeSession: session,
                                switchAccount: { await env.switchAccount(to: $0) },
                                removeAccount: { await env.removeAccount($0) },
                                auth: env.auth, libraryFilter: env.musicLibraryFilter(for: session),
                                loadLibraries: { await env.loadMusicLibraries(for: session) })
            } else {
                ContentUnavailableView(L10n.text("Sign in to manage your account"), systemImage: "person.crop.circle")
                    .frame(width: 480, height: 280)
            }
        }
    }
}

struct MacSettingsView: View {
    let streaming: StreamingSettingsModel
    let account: String
    let server: String
    let cacheBytes: @MainActor () -> Int
    let clearCache: @MainActor () async -> Void
    let clearRecents: @MainActor () -> Void
    let signOut: @MainActor () async -> Void
    var librarySync: LibrarySyncStatus? = nil
    var synchronize: (@MainActor () async -> Void)? = nil
    var savedSessions: [UserSession] = []
    var activeSession: UserSession? = nil
    var switchAccount: (@MainActor (UserSession) async -> Void)? = nil
    var removeAccount: (@MainActor (UserSession) async -> Void)? = nil
    var auth: AuthService? = nil
    var libraryFilter: MusicLibraryFilterModel? = nil
    var loadLibraries: (@MainActor () async -> Void)? = nil
    @State private var confirmsSignOut = false
    @State private var confirmsClear = false
    @State private var showsAddAccount = false
    @State private var showsEqualizer = false
    @State private var busy = false
    @State private var bytes = 0
    @State private var status: String?
    private var otherSessions: [UserSession] {
        savedSessions.filter { $0 != activeSession }
    }

    var body: some View {
        Form {
            Section(L10n.text("Language")) { AppLanguagePicker() }
            Section(L10n.text("Account")) {
                LabeledContent(L10n.text("Server"), value: server).textSelection(.enabled)
                LabeledContent(L10n.text("Account"), value: account)
                ForEach(otherSessions, id: \.self) { session in
                    Button {
                        Task { await switchAccount?(session) }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(session.userName)
                                Text(session.serverURL.host() ?? session.serverURL.absoluteString)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "arrow.left.arrow.right").foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(L10n.text("Remove account"), role: .destructive) {
                            Task { await removeAccount?(session) }
                        }
                    }
                    .accessibilityIdentifier("mac.settings.account.\(session.userName)")
                }
                if auth != nil, switchAccount != nil {
                    Button(L10n.text("Add account…")) { showsAddAccount = true }
                        .accessibilityIdentifier("mac.settings.addAccount")
                }
                Button(L10n.text("Sign out…"), role: .destructive) { confirmsSignOut = true }
                    .accessibilityIdentifier("mac.settings.signOut")
            }
            if let libraryFilter {
                Section(L10n.text("Music library")) {
                    Picker(L10n.text("Music library"), selection: Binding(
                        get: { libraryFilter.selectedLibraryID },
                        set: { libraryFilter.select($0) })) {
                        Text(L10n.text("All music libraries")).tag(String?.none)
                        ForEach(libraryFilter.libraries) { library in
                            Text(library.name).tag(String?.some(library.id))
                        }
                    }
                    .accessibilityIdentifier("mac.settings.musicLibrary")
                }
            }
            Section(L10n.text("Streaming quality")) {
                quality(L10n.text("Wi-Fi / Ethernet"), network: .wifi)
                                Text(L10n.text("Changes apply immediately to streamed songs."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L10n.text("Downloads")) {
                Picker(L10n.text("Download quality"), selection: Binding(
                    get: { streaming.downloadQuality },
                    set: { streaming.setDownloadQuality($0) })) {
                    ForEach(StreamQuality.allCases, id: \.self) { value in
                        Text(value.displayName).tag(value)
                    }
                }
                .accessibilityIdentifier("mac.settings.downloadQuality")
                Text(L10n.text("Applies to new downloads. Existing files stay unchanged."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L10n.text("Playback")) {
                Toggle(L10n.text("Autoplay"), isOn: Binding(
                    get: { streaming.autoplay },
                    set: { streaming.setAutoplay($0) }
                ))
                .accessibilityIdentifier("mac.settings.autoplay")
                Text(L10n.text("Keep playing similar songs from your library when your queue ends."))
                    .font(.caption).foregroundStyle(.secondary)
                Picker(L10n.text("Volume normalization"), selection: Binding(
                    get: { streaming.replayGain },
                    set: { streaming.setReplayGain($0) })) {
                    ForEach(ReplayGainMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .accessibilityIdentifier("mac.settings.replayGain")
                Text(L10n.text("Balances loudness across songs using ReplayGain tags from your server."))
                    .font(.caption).foregroundStyle(.secondary)
                Picker(L10n.text("Crossfade"), selection: Binding(
                    get: { streaming.crossfadeSeconds },
                    set: { streaming.setCrossfadeSeconds($0) })) {
                    ForEach(CrossfadeSettings.presets, id: \.self) { seconds in
                        Text(CrossfadeCopy.label(for: seconds)).tag(seconds)
                    }
                }
                .accessibilityIdentifier("mac.settings.crossfade")
                Text(L10n.text("Smoothly blends the end of one song into the start of the next."))
                    .font(.caption).foregroundStyle(.secondary)
                LabeledContent(L10n.text("Equalizer")) {
                    HStack(spacing: 10) {
                        Text(EqualizerCopy.summary(for: streaming.equalizer))
                            .foregroundStyle(.secondary)
                        Button(L10n.text("Configure…")) { showsEqualizer = true }
                            .accessibilityIdentifier("mac.settings.equalizer")
                    }
                }
            }
            if let sync = librarySync, let synchronize {
                Section(L10n.text("Library sync")) {
                    if let date = sync.lastSynced { Text(L10n.text("Last synced \(date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(AppLanguageSettings.shared.locale)))")).font(.caption) }
                    if let error = sync.error { Text(L10n.key(error)).foregroundStyle(.secondary) }
                    Button {
                        Task { await synchronize() }
                    } label: {
                        HStack(spacing: 8) {
                            if sync.isSyncing {
                                ProgressView().controlSize(.small)
                            }
                            Text(sync.isSyncing ? L10n.text("Syncing library…") : L10n.text("Sync library now"))
                        }
                    }
                    .disabled(sync.isSyncing)
                }
            }
            #if EPHYRIO_DIRECT_DISTRIBUTION
            Section(L10n.text("Updates")) {
                Toggle(L10n.text("Automatically check for updates"), isOn: Binding(
                    get: { MacUpdater.shared.automaticallyChecksForUpdates },
                    set: { MacUpdater.shared.setAutomaticallyChecksForUpdates($0) }
                ))
                Toggle(L10n.text("Automatically download updates"), isOn: Binding(
                    get: { MacUpdater.shared.automaticallyDownloadsUpdates },
                    set: { MacUpdater.shared.setAutomaticallyDownloadsUpdates($0) }
                ))
                Button(L10n.text("Check for Updates…")) {
                    MacUpdater.shared.checkForUpdates()
                }
                .disabled(!MacUpdater.shared.canCheckForUpdates)
            }
            #endif
            Section(L10n.text("About")) { WhatsNewButton(); RateAppButton(); SupportButton(); PrivacyPolicyButton(); LicensesButton() }
            Section(L10n.text("Storage")) {
                LabeledContent(L10n.text("Cached covers"), value: Int64(bytes).formatted(.byteCount(style: .file).locale(AppLanguageSettings.shared.locale)))
                Button(L10n.text("Clear cached covers and library…")) { confirmsClear = true }
                Button(L10n.text("Clear recent searches")) { clearRecents(); status = L10n.text("Recent searches cleared") }
                if let status { Text(status).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped).frame(width: 540, height: 620).disabled(busy)
        .onAppear { bytes = cacheBytes() }
        .task { if libraryFilter != nil { await loadLibraries?() } }
        .sheet(isPresented: $showsEqualizer) {
            MacEqualizerView(streaming: streaming) { showsEqualizer = false }
                .ephyrioTheme()
        }
        .sheet(isPresented: $showsAddAccount) {
            if let auth {
                NavigationStack {
                    OnboardingView(auth: auth, activateOnSignIn: false) { newSession in
                        showsAddAccount = false
                        Task { await switchAccount?(newSession) }
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(L10n.text("Cancel")) { showsAddAccount = false }
                        }
                    }
                }
                .frame(width: 520, height: 680)
                .ephyrioTheme()
            }
        }
        .confirmationDialog(L10n.text("Sign out and stop playback?"), isPresented: $confirmsSignOut) {
            Button(L10n.text("Sign out"), role: .destructive) { Task { busy = true; await signOut(); busy = false } }
        }
        .confirmationDialog(L10n.text("Clear cached covers, Home and library metadata?"), isPresented: $confirmsClear) {
            Button(L10n.text("Clear cache"), role: .destructive) {
                Task { busy = true; await clearCache(); bytes = cacheBytes(); status = L10n.text("Cache cleared"); busy = false }
            }
        }
    }

    private func quality(_ title: String, network: NetworkKind) -> some View {
        Picker(title, selection: Binding(get: { streaming.quality(for: network) },
                                         set: { streaming.setQuality($0, for: network) })) {
            ForEach(StreamQuality.allCases, id: \.self) { value in
                Text(value == .original ? L10n.text("Original") : L10n.text("\(value.rawValue) kbps")).tag(value)
            }
        }
    }
}
