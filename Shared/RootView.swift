import SwiftUI
import JellyCore

/// Decides between onboarding and the platform UI, preserving the single process-wide player.
struct RootView: View {
    let auth: AuthService

    /// "1.0 (1)" from the app's Info.plist.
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
        let sessionRevision = AppEnvironment.shared.sessionState.revision
        Group {
            if let session = auth.session {
                #if os(iOS)
                AppShell(player: AppEnvironment.shared.player,
                         sleepTimer: AppEnvironment.shared.sleepTimer,
                         lyrics: AppEnvironment.shared.lyricsModel(for: session),
                         chromecast: AppEnvironment.shared.chromecast,
                         isOnline: AppEnvironment.shared.network.isConnected,
                         remoteSessions: AppEnvironment.shared.remoteSessionController(for: session),
                         home: AppEnvironment.shared.homeModel(for: session),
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
                            clearRecentSearches: {}, librarySync: AppEnvironment.shared.librarySync,
                            synchronize: { await AppEnvironment.shared.synchronizeLibrary(full: true) },
                            savedSessions: AppEnvironment.shared.auth.sessions,
                            activeSession: session,
                            switchAccount: { await AppEnvironment.shared.switchAccount(to: $0) },
                            removeAccount: { await AppEnvironment.shared.removeAccount($0) },
                            auth: AppEnvironment.shared.auth,
                            libraryFilter: AppEnvironment.shared.musicLibraryFilter(for: session),
                            loadLibraries: { await AppEnvironment.shared.loadMusicLibraries(for: session) }),
                         favorite: { id, wanted in await AppEnvironment.shared.setFavorite(id: id, wanted: wanted) }, play: { request in
                    try await AppEnvironment.shared.play(request, for: session)
                }, signOut: { await AppEnvironment.shared.signOut() },
                         downloads: AppEnvironment.shared.downloads,
                         download: { try await AppEnvironment.shared.download($0, for: session) })
                    .id(AccountScope.key(session) + ":\(sessionRevision)")
                    .environment(\.artworkStore, AppEnvironment.shared.artworkStore(for: session))
                #elseif os(tvOS)
                TVAppShell(context: .live(session: session))
                    .id(session.serverID + ":" + session.userID + ":\(sessionRevision)")
                    .environment(\.artworkStore, AppEnvironment.shared.artworkStore(for: session))
                #endif
            } else {
                OnboardingView(auth: auth)
            }
        }
        .task(id: auth.session) {
            #if os(iOS)
            await AppEnvironment.shared.prepareDownloads()
            #endif
            if let session = auth.session {
                AppEnvironment.shared.startRemoteReceiver(for: session)
            }
            await AppEnvironment.shared.synchronizeLibrary()
        }
        .onChange(of: AppEnvironment.shared.network.isConnected) { _, connected in
            if connected {
                if let session = auth.session {
                    AppEnvironment.shared.ensureRemoteReceiver(for: session)
                }
                Task { await AppEnvironment.shared.synchronizeLibrary() }
            }
        }
        .ephyrioTheme()
        .launchAnimation()
        .serviceNotices(AppEnvironment.shared)
        .whatsNewPrompt(isSignedIn: auth.session != nil)
        .reviewPrompt(player: AppEnvironment.shared.player, isSignedIn: auth.session != nil)
        .onChange(of: scenePhase) { _, phase in
            // Leaving the foreground may be the last chance to save the position before the system ends the app.
            if phase != .active { AppEnvironment.shared.persister.flushNow() }
            else {
                if let session = auth.session {
                    AppEnvironment.shared.ensureRemoteReceiver(for: session)
                }
                Task { await AppEnvironment.shared.synchronizeLibrary() }
            }
        }
    }
}
