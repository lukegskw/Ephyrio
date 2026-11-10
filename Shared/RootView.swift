import SwiftUI
import JellyCore

/// Decides between onboarding and the platform UI, preserving the single process-wide player.
struct RootView: View {
    let auth: AuthService
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if let session = auth.session {
                #if os(iOS)
                AppShell(player: AppEnvironment.shared.player, playMix: {
                    let environment = AppEnvironment.shared
                    let tracks = try await LibraryClient(session: session, client: environment.client).randomTracks(limit: 20)
                    try Task.checkCancellation()
                    // A request started before logout must never start music for a signed-out or different account.
                    guard auth.session == session else { throw CancellationError() }
                    guard !tracks.isEmpty else { return false }
                    environment.player.play(tracks, shuffled: true)
                    return true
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
