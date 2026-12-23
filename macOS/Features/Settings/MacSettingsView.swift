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
                                signOut: { await env.signOut() }, librarySync: env.librarySync, synchronize: { await env.synchronizeLibrary(full: true) })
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
    @State private var confirmsSignOut = false
    @State private var confirmsClear = false
    @State private var busy = false
    @State private var bytes = 0
    @State private var status: String?

    var body: some View {
        Form {
            Section(L10n.text("Language")) { AppLanguagePicker() }
            Section(L10n.text("Account")) {
                LabeledContent(L10n.text("Server"), value: server).textSelection(.enabled)
                LabeledContent(L10n.text("Account"), value: account)
                Button(L10n.text("Sign out…"), role: .destructive) { confirmsSignOut = true }
                    .accessibilityIdentifier("mac.settings.signOut")
            }
            Section(L10n.text("Streaming quality")) {
                quality(L10n.text("Wi-Fi / Ethernet"), network: .wifi)
                                Text(L10n.text("Changes apply to the next song that starts."))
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
            }
            if let sync = librarySync, let synchronize {
                Section(L10n.text("Library sync")) {
                    if sync.isSyncing { ProgressView(L10n.text("Syncing library…")) }
                    if let date = sync.lastSynced { Text(L10n.text("Last synced \(date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(AppLanguageSettings.shared.locale)))")).font(.caption) }
                    if let error = sync.error { Text(L10n.key(error)).foregroundStyle(.secondary) }
                    Button(L10n.text("Sync library now")) { Task { await synchronize() } }.disabled(sync.isSyncing)
                }
            }
            Section(L10n.text("About")) { RateAppButton(); SupportButton(); PrivacyPolicyButton(); LicensesButton() }
            Section(L10n.text("Storage")) {
                LabeledContent(L10n.text("Cached covers"), value: Int64(bytes).formatted(.byteCount(style: .file).locale(AppLanguageSettings.shared.locale)))
                Button(L10n.text("Clear cached covers and library…")) { confirmsClear = true }
                Button(L10n.text("Clear recent searches")) { clearRecents(); status = L10n.text("Recent searches cleared") }
                if let status { Text(status).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped).frame(width: 540, height: 620).disabled(busy)
        .onAppear { bytes = cacheBytes() }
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
