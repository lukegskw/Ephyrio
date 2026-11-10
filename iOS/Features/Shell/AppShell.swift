import SwiftUI
import JellyCore

/// The iOS navigation shell. Each tab keeps its own stack; all of them observe the same player.
struct AppShell: View {
    let player: PlayerEngine
    let home: HomeModel
    /// Returns false for an empty selection. Authentication and queue changes belong to the caller.
    let play: @MainActor (HomePlaybackRequest) async throws -> Bool
    let signOut: @MainActor () async -> Void

    private enum AppTab: Hashable { case home, search, library, downloads }
    @State private var selection: AppTab = .home
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var loadTask: Task<Void, Never>?
    @State private var isSigningOut = false

    var body: some View {
        TabView(selection: $selection) {
            tab(title: "Home") {
                HomeView(model: home, player: player, isStartingPlayback: isLoading, playbackError: loadError, play: startPlayback)
            }
                .tabItem { Label("Home", systemImage: "house.fill") }
                .tag(AppTab.home)
            tab(title: "Search") {
                comingSoon("Search your music", symbol: "magnifyingglass",
                           description: "Find songs, albums and artists. Search is coming soon.")
            }
            .tabItem { Label("Search", systemImage: "magnifyingglass") }
            .tag(AppTab.search)
            tab(title: "Library") {
                comingSoon("Your collection", symbol: "square.stack.fill",
                           description: "Browse your albums, artists and playlists here. Coming soon.")
            }
            .tabItem { Label("Library", systemImage: "square.stack.fill") }
            .tag(AppTab.library)
            tab(title: "Downloads") {
                comingSoon("Listen offline", symbol: "arrow.down.circle",
                           description: "Keep your music close, wherever you go. Downloads are coming soon.")
            }
            .tabItem { Label("Downloads", systemImage: "arrow.down.circle.fill") }
            .tag(AppTab.downloads)
        }
        .tabViewStyle(.tabBarOnly)
        .jellyBeatTheme()
        .disabled(isSigningOut)
        .onDisappear { loadTask?.cancel() }
    }

    private func tab<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        // A sibling footer reserves real layout space for every pushed destination. Insetting the whole
        // NavigationStack left the final Home shelf behind the player on the current iOS runtime.
        VStack(spacing: 0) {
            NavigationStack {
                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.ink.ignoresSafeArea())
                    .navigationTitle(title)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Menu {
                                Button("Sign out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                                    isSigningOut = true
                                    loadTask?.cancel()
                                    Task { await signOut() }
                                }
                            } label: {
                                Image(systemName: "person.crop.circle")
                                    .font(.title3)
                                    .foregroundStyle(Theme.text)
                            }
                            .accessibilityLabel("Account")
                        }
                    }
            }
            if player.currentTrack != nil {
                MiniPlayer(player: player)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 6)
                    .background(Theme.ink)
            }
        }
        .toolbarBackground(Theme.ink2, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
    }

    private func comingSoon(_ title: String, symbol: String, description: String) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol).foregroundStyle(Theme.text)
        } description: {
            Text(description).foregroundStyle(Theme.muted)
        }
    }

    private func startPlayback(_ request: HomePlaybackRequest) {
        guard !isLoading else { return }
        isLoading = true
        loadError = nil
        loadTask = Task { @MainActor in
            defer { isLoading = false; loadTask = nil }
            do {
                let hasMusic = try await play(request)
                guard !Task.isCancelled else { return }
                if !hasMusic { loadError = "No tracks found for this selection. Try another album or mix." }
            } catch is CancellationError {
                // Leaving the signed-in shell cancels the request without surfacing an error.
            } catch {
                guard !Task.isCancelled else { return }
                loadError = "Couldn't load your music. Check your connection and try again."
            }
        }
    }
}

#if DEBUG
#Preview("iOS shell · playing") { ShellPreview(queued: true) }
#Preview("iOS shell · empty") { ShellPreview(queued: false) }
#endif
