import SwiftUI
import JellyCore
#if os(iOS) || os(macOS)
import StoreKit
#endif

/// Observes successful playback sessions and asks the system for an App Store rating once the listener has
/// enjoyed the app across multiple days without errors. Never triggers during UI tests or store captures.
extension View {
    func reviewPrompt(player: PlayerEngine, isSignedIn: Bool) -> some View {
        #if os(iOS) || os(macOS)
        modifier(ReviewPromptModifier(player: player, isSignedIn: isSignedIn))
        #else
        self
        #endif
    }
}

#if os(iOS) || os(macOS)
private struct ReviewPromptModifier: ViewModifier {
    let player: PlayerEngine
    let isSignedIn: Bool

    @Environment(\.requestReview) private var requestReview
    @Environment(\.scenePhase) private var scenePhase
    @State private var policy = ReviewPromptPolicy()
    @State private var pendingPrompt: Task<Void, Never>?

    private static var isAutomatedRun: Bool {
        ProcessInfo.processInfo.arguments.contains { arg in
            arg.hasPrefix("--ui-testing") || arg == "--store-capture"
        }
    }

    private static var shortVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: player.playSessionID) { _, sessionID in
                guard !Self.isAutomatedRun, isSignedIn, let sessionID else { return }
                policy.recordTrackPlay(playSessionID: sessionID)
                schedulePromptIfEligible()
            }
            .onChange(of: scenePhase) { _, phase in
                guard !Self.isAutomatedRun else { return }
                if phase == .active {
                    schedulePromptIfEligible()
                } else {
                    pendingPrompt?.cancel()
                    pendingPrompt = nil
                }
            }
            .onDisappear {
                pendingPrompt?.cancel()
                pendingPrompt = nil
            }
    }

    private func schedulePromptIfEligible() {
        let version = Self.shortVersion
        guard isSignedIn,
              scenePhase == .active,
              pendingPrompt == nil,
              policy.shouldPrompt(appVersion: version, hasPlaybackError: player.error != nil)
        else { return }

        pendingPrompt = Task { @MainActor in
            // Let any navigation transition settle so the review sheet never fights a button tap.
            try? await Task.sleep(for: .seconds(2))
            defer { pendingPrompt = nil }
            guard !Task.isCancelled,
                  isSignedIn,
                  scenePhase == .active,
                  policy.shouldPrompt(appVersion: version, hasPlaybackError: player.error != nil)
            else { return }
            policy.markPrompted(appVersion: version)
            requestReview()
        }
    }
}
#endif
