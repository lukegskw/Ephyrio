import SwiftUI
import JellyCore
import Intents

/// Everything the Settings screen needs from the outside, so it can run on a fixture.
struct SettingsContext {
    let streaming: StreamingSettingsModel
    let userName: String
    /// The server's address as typed at sign-in, for the user to recognise (never the token).
    let serverAddress: String
    let appVersion: String
    /// Bytes the image cache holds on disk right now.
    let cacheBytes: @MainActor () -> Int
    /// Empties the image cache and the saved Home feed.
    let clearCaches: @MainActor () async -> Void
    let clearRecentSearches: @MainActor () -> Void
    var librarySync: LibrarySyncStatus? = nil
    var synchronize: (@MainActor () async -> Void)? = nil
    var savedSessions: [UserSession] = []
    var activeSession: UserSession? = nil
    var switchAccount: (@MainActor (UserSession) async -> Void)? = nil
    var removeAccount: (@MainActor (UserSession) async -> Void)? = nil
    var auth: AuthService? = nil
    var libraryFilter: MusicLibraryFilterModel? = nil
    var loadLibraries: (@MainActor () async -> Void)? = nil
}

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

/// Server, account, streaming quality per connection, storage and about, with sign out.
struct SettingsView: View {
    let context: SettingsContext
    let signOut: () -> Void
    let close: () -> Void

    @State private var confirmsClear = false
    @State private var confirmsSignOut = false
    @State private var showsAddAccount = false
    @State private var showsEqualizer = false
    @State private var siriStatus = INPreferences.siriAuthorizationStatus()
    @Environment(\.openURL) private var openURL
    @State private var cacheByteCount = 0
    private var cacheText: String { Self.size(cacheByteCount) }
    @State private var cacheStatus: String?
    private var otherSessions: [UserSession] {
        context.savedSessions.filter { $0 != context.activeSession }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(L10n.text("Language")) { AppLanguagePicker() }.listRowBackground(Theme.ink2)
                Section(L10n.text("Account")) {
                    row(L10n.text("User"), context.userName, id: "settings.user")
                    row(L10n.text("Server"), context.serverAddress, id: "settings.server")
                    ForEach(otherSessions, id: \.self) { session in
                        Button {
                            Task { await context.switchAccount?(session) }
                        } label: {
                            LabeledContent {
                                Image(systemName: "arrow.left.arrow.right")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.muted)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(session.userName).foregroundStyle(Theme.text)
                                    Text(session.serverURL.host() ?? session.serverURL.absoluteString)
                                        .font(.caption)
                                        .foregroundStyle(Theme.muted)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .foregroundStyle(Theme.text)
                        .contextMenu {
                            Button(L10n.text("Remove account"), role: .destructive) {
                                Task { await context.removeAccount?(session) }
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button(L10n.text("Remove account"), role: .destructive) {
                                Task { await context.removeAccount?(session) }
                            }
                        }
                        .accessibilityIdentifier("settings.account.\(session.userName)")
                    }
                    if context.auth != nil, context.switchAccount != nil {
                        Button(L10n.text("Add account")) { showsAddAccount = true }
                            .accessibilityIdentifier("settings.addAccount")
                    }
                }
                .listRowBackground(Theme.ink2)

                if let libraryFilter = context.libraryFilter {
                    Section {
                        menuRow(L10n.text("Library"), value: selectedLibraryName(libraryFilter), selection: Binding(
                            get: { libraryFilter.selectedLibraryID },
                            set: { libraryFilter.select($0) }), id: "settings.musicLibrary") {
                            Text(L10n.text("All music libraries")).tag(String?.none)
                            ForEach(libraryFilter.libraries) { library in
                                Text(library.name).tag(String?.some(library.id))
                            }
                        }
                    } header: {
                        Text(L10n.text("Music library"))
                    } footer: {
                        Text(L10n.text("Show music from only one library across Home, Library and Search."))
                    }
                    .listRowBackground(Theme.ink2)
                    .task { await context.loadLibraries?() }
                }

                Section {
                    qualityPicker(L10n.text("Wi-Fi"), network: .wifi, id: "settings.quality.wifi")
                    qualityPicker(L10n.text("Cellular"), network: .cellular, id: "settings.quality.cellular")
                } header: {
                    Text(L10n.text("Streaming quality"))
                } footer: {
                    Text(L10n.text("A lower quality uses less data; the server converts the song. A change applies from the next song that starts."))
                }
                .listRowBackground(Theme.ink2)

                Section {
                    menuRow(L10n.text("Download quality"), value: context.streaming.downloadQuality.displayName, selection: Binding(
                        get: { context.streaming.downloadQuality },
                        set: { context.streaming.setDownloadQuality($0) }), id: "settings.quality.download") {
                        ForEach(StreamQuality.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                } header: {
                    Text(L10n.text("Downloads"))
                } footer: {
                    Text(L10n.text("Applies to new downloads. Existing files stay unchanged."))
                }
                .listRowBackground(Theme.ink2)

                Section {
                    Toggle(L10n.text("Autoplay"), isOn: Binding(
                        get: { context.streaming.autoplay },
                        set: { context.streaming.setAutoplay($0) }
                    ))
                    .tint(Theme.accent)
                    .accessibilityIdentifier("settings.autoplay")
                } header: {
                    Text(L10n.text("Playback"))
                } footer: {
                    Text(L10n.text("Keep playing similar songs from your library when your queue ends."))
                }
                .listRowBackground(Theme.ink2)

                Section {
                    menuRow(L10n.text("Volume normalization"), value: context.streaming.replayGain.displayName, selection: Binding(
                        get: { context.streaming.replayGain },
                        set: { context.streaming.setReplayGain($0) }), id: "settings.replayGain") {
                        ForEach(ReplayGainMode.allCases, id: \.self) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                } footer: {
                    Text(L10n.text("Balances loudness across songs using ReplayGain tags from your server."))
                }
                .listRowBackground(Theme.ink2)

                Section {
                    menuRow(L10n.text("Crossfade"), value: CrossfadeCopy.label(for: context.streaming.crossfadeSeconds), selection: Binding(
                        get: { context.streaming.crossfadeSeconds },
                        set: { context.streaming.setCrossfadeSeconds($0) }), id: "settings.crossfade") {
                        ForEach(CrossfadeSettings.presets, id: \.self) { seconds in
                            Text(CrossfadeCopy.label(for: seconds)).tag(seconds)
                        }
                    }
                } footer: {
                    Text(L10n.text("Smoothly blends the end of one song into the start of the next."))
                }
                .listRowBackground(Theme.ink2)

                Section {
                    Button {
                        showsEqualizer = true
                    } label: {
                        HStack(spacing: 12) {
                            Text(L10n.text("Equalizer"))
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Text(EqualizerCopy.summary(for: context.streaming.equalizer))
                                .foregroundStyle(Theme.accent)
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.muted)
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(L10n.text("Equalizer"))
                    .accessibilityValue(EqualizerCopy.summary(for: context.streaming.equalizer))
                    .accessibilityIdentifier("settings.equalizer")
                }
                .listRowBackground(Theme.ink2)

                if let sync = context.librarySync, let synchronize = context.synchronize {
                    Section(L10n.text("Library sync")) {
                        if let date = sync.lastSynced { Text(L10n.text("Last synced \(date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(AppLanguageSettings.shared.locale)))")).font(.footnote) }
                        if let error = sync.error { Text(L10n.key(error)).foregroundStyle(Theme.gold) }
                        Button {
                            Task { await synchronize() }
                        } label: {
                            HStack(spacing: 10) {
                                if sync.isSyncing {
                                    ProgressView()
                                }
                                Text(sync.isSyncing ? L10n.text("Syncing library…") : L10n.text("Sync library now"))
                            }
                        }
                        .disabled(sync.isSyncing)
                        .accessibilityIdentifier("settings.syncLibrary")
                    }.listRowBackground(Theme.ink2)
                }
                Section {
                    row(L10n.text("Image cache"), cacheText, id: "settings.cacheSize")
                    Button(L10n.text("Clear cache")) { confirmsClear = true }
                        .accessibilityIdentifier("settings.clearCache")
                    Button(L10n.text("Clear recent searches")) {
                        context.clearRecentSearches()
                        cacheStatus = L10n.text("Recent searches cleared")
                    }
                    .accessibilityIdentifier("settings.clearSearches")
                    if let cacheStatus {
                        Text(L10n.key(cacheStatus)).font(.footnote).foregroundStyle(Theme.muted).accessibilityIdentifier("settings.status")
                    }
                } header: {
                    Text(L10n.text("Storage"))
                } footer: {
                    Text(L10n.text("Clearing removes cached covers, Home and library metadata. Downloaded audio is kept; manage it in Downloads. Your server music and playlists are unchanged."))
                }
                .listRowBackground(Theme.ink2)

                Section {
                    Button(siriStatus == .authorized ? L10n.text("Siri enabled") : L10n.text("Enable Siri")) {
                        if siriStatus == .denied || siriStatus == .restricted {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        } else {
                            INPreferences.requestSiriAuthorization { @Sendable status in
                                Task { @MainActor in siriStatus = status }
                            }
                        }
                    }.disabled(siriStatus == .authorized).accessibilityIdentifier("settings.siri")
                } header: { Text(L10n.text("Siri")) } footer: {
                    Text(L10n.text("Ask Siri to play a song, artist, album or playlist on Ephyrio, including in CarPlay."))
                }.listRowBackground(Theme.ink2)

                Section(L10n.text("About")) {
                    row(L10n.text("Version"), context.appVersion, id: "settings.version")
                    WhatsNewButton()
                    RateAppButton()
                    SupportButton()
                    PrivacyPolicyButton()
                    LicensesButton()
                }
                .listRowBackground(Theme.ink2)

                Section {
                    Button(L10n.text("Sign out"), role: .destructive) { confirmsSignOut = true }
                        .accessibilityIdentifier("settings.signOut")
                }
                .listRowBackground(Theme.ink2)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ink)
            .navigationTitle(L10n.text("Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L10n.text("Done"), action: close).accessibilityIdentifier("settings.done") } }
            .confirmationDialog(L10n.text("Clear cached covers and the Home feed?"), isPresented: $confirmsClear, titleVisibility: .visible) {
                Button(L10n.text("Clear cached data"), role: .destructive) {
                    Task {
                        let before = context.cacheBytes()
                        await context.clearCaches()
                        // The system removes the cached files a moment after being told to: read the size again until
                        // it has dropped (or a couple of seconds have passed) instead of showing the old number.
                        var after = context.cacheBytes()
                        for _ in 0..<15 where after >= before && before > 0 {
                            try? await Task.sleep(for: .milliseconds(200))
                            after = context.cacheBytes()
                        }
                        cacheByteCount = after
                        cacheStatus = L10n.text("Cache cleared")
                    }
                }
            }
            .confirmationDialog(L10n.text("Sign out of Ephyrio?"), isPresented: $confirmsSignOut, titleVisibility: .visible) {
                Button(L10n.text("Sign out now"), role: .destructive) { close(); signOut() }
            } message: {
                Text(L10n.text("Playback stops and the queue is cleared on this device."))
            }
        }
        .onAppear { cacheByteCount = context.cacheBytes() }
        .sheet(isPresented: $showsEqualizer) {
            EqualizerSheetView(streaming: context.streaming) { showsEqualizer = false }
                .ephyrioTheme()
        }
        .sheet(isPresented: $showsAddAccount) {
            if let auth = context.auth {
                NavigationStack {
                    OnboardingView(auth: auth, activateOnSignIn: false) { newSession in
                        showsAddAccount = false
                        Task {
                            await context.switchAccount?(newSession)
                            close()
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(L10n.text("Cancel")) { showsAddAccount = false }
                        }
                    }
                }
                .ephyrioTheme()
            }
        }
        .accessibilityIdentifier("settings")
    }

    private func selectedLibraryName(_ filter: MusicLibraryFilterModel) -> String {
        guard let id = filter.selectedLibraryID, let library = filter.libraries.first(where: { $0.id == id }) else {
            return L10n.text("All music libraries")
        }
        return library.name
    }

    private func qualityPicker(_ title: String, network: NetworkKind, id: String) -> some View {
        menuRow(title, value: context.streaming.quality(for: network).displayName, selection: Binding(get: { context.streaming.quality(for: network) },
                                          set: { context.streaming.setQuality($0, for: network) }), id: id) {
            ForEach(StreamQuality.allCases, id: \.self) { Text($0.displayName).tag($0) }
        }
    }

    private func menuRow<SelectionValue: Hashable, Content: View>(
        _ title: String,
        value: String,
        selection: Binding<SelectionValue>,
        id: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .foregroundStyle(Theme.text)
                .lineLimit(1)
            Spacer(minLength: 8)
            Menu {
                Picker(title, selection: selection) {
                    content()
                }
            } label: {
                HStack(spacing: 4) {
                    Text(value)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                }
                .foregroundStyle(Theme.accent)
            }
            .layoutPriority(1)
            .accessibilityLabel("\(title), \(value)")
            .accessibilityIdentifier(id)
        }
    }

    private func row(_ title: String, _ value: String, id: String) -> some View {
        LabeledContent(title) { Text(value).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(value)
            .accessibilityIdentifier(id)
    }

    private static func size(_ bytes: Int) -> String {
        Int64(bytes).formatted(.byteCount(style: .file).locale(AppLanguageSettings.shared.locale))
    }
}
