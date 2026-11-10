import SwiftUI
import JellyCore

/// Decides between onboarding and the app. The signed-in side is a placeholder until the tab shell (P3.1).
struct RootView: View {
    let auth: AuthService
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if let session = auth.session {
                SignedInPlaceholder(auth: auth, session: session)
            } else {
                OnboardingView(auth: auth)
            }
        }
        .preferredColorScheme(.dark)   // ADR-001: the dark appearance is the designed one
        .onChange(of: scenePhase) { _, phase in
            // Leaving the foreground may be the last chance to save the position before the system ends the app.
            if phase != .active { AppEnvironment.shared.persister.flushNow() }
        }
    }
}

private struct SignedInPlaceholder: View {
    let auth: AuthService
    let session: UserSession

    var body: some View {
        VStack(spacing: 20) {
            Text("Signed in").font(.largeTitle.bold())
            Text("\(session.userName) on \(session.serverURL.host() ?? session.serverURL.absoluteString)")
                .foregroundStyle(.secondary)
            Text("The library arrives with the tab shell (P3.1).")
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
