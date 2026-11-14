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
}

extension StreamQuality {
    var displayName: String {
        switch self {
        case .original: "Original quality"
        default: "\(rawValue) kbps"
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
    @State private var siriStatus = INPreferences.siriAuthorizationStatus()
    @Environment(\.openURL) private var openURL
    @State private var cacheText = ""
    @State private var cacheStatus: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Account") {
                    row("User", context.userName, id: "settings.user")
                    row("Server", context.serverAddress, id: "settings.server")
                }
                .listRowBackground(Theme.ink2)

                Section {
                    qualityPicker("Wi-Fi", network: .wifi, id: "settings.quality.wifi")
                    qualityPicker("Cellular", network: .cellular, id: "settings.quality.cellular")
                } header: {
                    Text("Streaming quality")
                } footer: {
                    Text("A lower quality uses less data; the server converts the song. A change applies from the next song that starts.")
                }
                .listRowBackground(Theme.ink2)

                if let sync = context.librarySync, let synchronize = context.synchronize {
                    Section("Library cache") {
                        if sync.isSyncing { ProgressView("Syncing library…") }
                        if let date = sync.lastSynced { Text("Last synced \(date.formatted(date: .abbreviated, time: .shortened))").font(.footnote) }
                        if let error = sync.error { Text(error).foregroundStyle(Theme.gold) }
                        Button("Sync library now") { Task { await synchronize() } }.disabled(sync.isSyncing)
                            .accessibilityIdentifier("settings.syncLibrary")
                    }.listRowBackground(Theme.ink2)
                }
                Section {
                    row("Image cache", cacheText, id: "settings.cacheSize")
                    Button("Clear cache") { confirmsClear = true }
                        .accessibilityIdentifier("settings.clearCache")
                    Button("Clear recent searches") {
                        context.clearRecentSearches()
                        cacheStatus = "Recent searches cleared"
                    }
                    .accessibilityIdentifier("settings.clearSearches")
                    if let cacheStatus {
                        Text(cacheStatus).font(.footnote).foregroundStyle(Theme.muted).accessibilityIdentifier("settings.status")
                    }
                } header: {
                    Text("Storage")
                } footer: {
                    Text("Clearing removes cached covers, Home and library metadata. Downloaded audio is kept; manage it in Downloads. Your server music and playlists are unchanged.")
                }
                .listRowBackground(Theme.ink2)

                Section {
                    Button(siriStatus == .authorized ? "Siri enabled" : "Enable Siri") {
                        if siriStatus == .denied || siriStatus == .restricted {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        } else {
                            INPreferences.requestSiriAuthorization { @Sendable status in
                                Task { @MainActor in siriStatus = status }
                            }
                        }
                    }.disabled(siriStatus == .authorized).accessibilityIdentifier("settings.siri")
                } header: { Text("Siri") } footer: {
                    Text("Ask Siri to play a song, artist, album or playlist on JellyBeat, including in CarPlay.")
                }.listRowBackground(Theme.ink2)

                Section("About") {
                    row("Version", context.appVersion, id: "settings.version")
                }
                .listRowBackground(Theme.ink2)

                Section {
                    Button("Sign out", role: .destructive) { confirmsSignOut = true }
                        .accessibilityIdentifier("settings.signOut")
                }
                .listRowBackground(Theme.ink2)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ink)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close).accessibilityIdentifier("settings.done") } }
            .confirmationDialog("Clear cached covers and the Home feed?", isPresented: $confirmsClear, titleVisibility: .visible) {
                Button("Clear cached data", role: .destructive) {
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
                        cacheText = Self.size(after)
                        cacheStatus = "Cache cleared"
                    }
                }
            }
            .confirmationDialog("Sign out of JellyBeat?", isPresented: $confirmsSignOut, titleVisibility: .visible) {
                Button("Sign out now", role: .destructive) { close(); signOut() }
            } message: {
                Text("Playback stops and the queue is cleared on this device.")
            }
        }
        .onAppear { cacheText = Self.size(context.cacheBytes()) }
        .accessibilityIdentifier("settings")
    }

    private func qualityPicker(_ title: String, network: NetworkKind, id: String) -> some View {
        Picker(title, selection: Binding(get: { context.streaming.quality(for: network) },
                                         set: { context.streaming.setQuality($0, for: network) })) {
            ForEach(StreamQuality.allCases, id: \.self) { Text($0.displayName).tag($0) }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier(id)
    }

    private func row(_ title: String, _ value: String, id: String) -> some View {
        LabeledContent(title) { Text(value).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(value)
            .accessibilityIdentifier(id)
    }

    private static func size(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}
