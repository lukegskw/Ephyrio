import SwiftUI
import JellyCore

/// Decides between onboarding and the platform UI, preserving the single process-wide player.
struct RootView: View {
    let auth: AuthService

    /// "0.1.0 (1)" from the app's Info.plist.
    static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        #if DEBUG
        let _ = StartupTrace.rootBody()
        #endif
        Group {
            if let session = auth.session {
                #if os(iOS)
                AppShell(player: AppEnvironment.shared.player, home: AppEnvironment.shared.homeModel(for: session),
                         library: AppEnvironment.shared.libraryModel(for: session),
                         search: AppEnvironment.shared.searchModel(for: session),
                         details: AppEnvironment.shared.detailsProvider(for: session),
                         editor: AppEnvironment.shared.playlistEditor(for: session),
                         settings: SettingsContext(
                            streaming: AppEnvironment.shared.streaming, userName: session.userName,
                            serverAddress: session.serverURL.absoluteString,
                            appVersion: Self.versionText,
                            cacheBytes: { AppEnvironment.shared.imageCacheBytes },
                            clearCaches: { await AppEnvironment.shared.clearCaches() },
                            clearRecentSearches: {}),
                         favorite: { id, wanted in await AppEnvironment.shared.setFavorite(id: id, wanted: wanted) }, play: { request in
                    try await AppEnvironment.shared.play(request, for: session)
                }, signOut: { await AppEnvironment.shared.signOut() })
                    .environment(\.artworkStore, AppEnvironment.shared.artworkStore(for: session))
                #elseif os(tvOS)
                SignedInPlaceholder(auth: auth, session: session)
                    .environment(\.artworkStore, AppEnvironment.shared.artworkStore(for: session))
                #endif
            } else {
                OnboardingView(auth: auth)
            }
        }
        .jellyBeatTheme()
        .launchAnimation()
        .onChange(of: scenePhase) { _, phase in
            // Leaving the foreground may be the last chance to save the position before the system ends the app.
            if phase != .active { AppEnvironment.shared.persister.flushNow() }
        }
    }
}

#if os(tvOS)
private struct SignedInPlaceholder: View {
    let auth: AuthService
    let session: UserSession

    var body: some View {
        VStack(spacing: 20) {
            Text("Signed in").font(.largeTitle.bold())
            Text("\(session.userName) on \(session.serverURL.host() ?? session.serverURL.absoluteString)")
                .foregroundStyle(.secondary)
            Text("Your TV music library is coming soon.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Sign out") { Task { await AppEnvironment.shared.signOut() } }
                .buttonStyle(.bordered)
            #if DEBUG
            DebugPlayerPanel()
            #endif
        }
        .padding()
    }
}
#endif
