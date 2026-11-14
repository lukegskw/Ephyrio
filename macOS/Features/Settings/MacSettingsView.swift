import SwiftUI
import JellyCore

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
                ContentUnavailableView("Sign in to manage your account", systemImage: "person.crop.circle")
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
            Section("Account") {
                LabeledContent("Server", value: server).textSelection(.enabled)
                LabeledContent("Account", value: account)
                Button("Sign out…", role: .destructive) { confirmsSignOut = true }
                    .accessibilityIdentifier("mac.settings.signOut")
            }
            Section("Streaming quality") {
                quality("Wi-Fi / Ethernet", network: .wifi)
                                Text("Changes apply to the next song that starts.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let sync = librarySync, let synchronize {
                Section("Library cache") {
                    if sync.isSyncing { ProgressView("Syncing library…") }
                    if let date = sync.lastSynced { Text("Last synced \(date.formatted(date: .abbreviated, time: .shortened))").font(.caption) }
                    if let error = sync.error { Text(error).foregroundStyle(.secondary) }
                    Button("Sync library now") { Task { await synchronize() } }.disabled(sync.isSyncing)
                }
            }
            Section("Storage") {
                LabeledContent("Cached covers", value: ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
                Button("Clear cached covers and library…") { confirmsClear = true }
                Button("Clear recent searches") { clearRecents(); status = "Recent searches cleared" }
                if let status { Text(status).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped).frame(width: 540, height: 620).disabled(busy)
        .onAppear { bytes = cacheBytes() }
        .confirmationDialog("Sign out and stop playback?", isPresented: $confirmsSignOut) {
            Button("Sign out", role: .destructive) { Task { busy = true; await signOut(); busy = false } }
        }
        .confirmationDialog("Clear cached covers, Home and library metadata?", isPresented: $confirmsClear) {
            Button("Clear cache", role: .destructive) {
                Task { busy = true; await clearCache(); bytes = cacheBytes(); status = "Cache cleared"; busy = false }
            }
        }
    }

    private func quality(_ title: String, network: NetworkKind) -> some View {
        Picker(title, selection: Binding(get: { streaming.quality(for: network) },
                                         set: { streaming.setQuality($0, for: network) })) {
            ForEach(StreamQuality.allCases, id: \.self) { value in
                Text(value == .original ? "Original" : "\(value.rawValue) kbps").tag(value)
            }
        }
    }
}
