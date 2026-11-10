import SwiftUI
import JellyCore

/// The iOS navigation shell. Each tab keeps its own stack; all of them observe the same player.
struct AppShell: View {
    let player: PlayerEngine
    /// Returns false for an empty library. The caller owns authentication and starts playback after fetching.
    let playMix: @MainActor () async throws -> Bool
    let signOut: @MainActor () async -> Void

    private enum AppTab: Hashable { case home, search, library, downloads }
    @State private var selection: AppTab = .home
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var loadTask: Task<Void, Never>?

    var body: some View {
        TabView(selection: $selection) {
            tab(title: "Home") { home }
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
        .onDisappear { loadTask?.cancel() }
    }

    private func tab<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack {
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.ink.ignoresSafeArea())
                .navigationTitle(title)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button("Sign out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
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
        // Inside the TabView's content safe area: this stays above the system tab bar, including on iOS 18.
        .safeAreaInset(edge: .bottom, spacing: 0) {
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

    private var home: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 20) {
                    Image("LogoMark")
                        .resizable().scaledToFit().frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .accessibilityHidden(true)
                    Text("Make room for your music.")
                        .font(.largeTitle.bold())
                        .foregroundStyle(Theme.text)
                    Text("A fresh mix from your library, just a tap away.")
                        .font(.body)
                        .foregroundStyle(Theme.muted)
                    Button(action: startMix) {
                        HStack(spacing: 10) {
                            if isLoading { ProgressView().tint(Theme.ink) }
                            else { Image(systemName: "shuffle") }
                            Text(isLoading ? "Loading your music…" : "Shuffle your music")
                                .fontWeight(.semibold)
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 14)
                        .foregroundStyle(Theme.ink)
                        .background(Theme.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isLoading)
                    .accessibilityIdentifier("home.playMix")
                    if let loadError {
                        Text(loadError)
                            .font(.callout)
                            .foregroundStyle(Theme.muted)
                            .accessibilityIdentifier("home.loadError")
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.ink2, in: RoundedRectangle(cornerRadius: 24))
                .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(Theme.line, lineWidth: 1) }
                Label("Your music. Your Jellyfin.", systemImage: "music.note.house")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
            .padding(20)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func comingSoon(_ title: String, symbol: String, description: String) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol).foregroundStyle(Theme.text)
        } description: {
            Text(description).foregroundStyle(Theme.muted)
        }
    }

    private func startMix() {
        guard !isLoading else { return }
        isLoading = true
        loadError = nil
        loadTask = Task { @MainActor in
            defer { isLoading = false; loadTask = nil }
            do {
                let hasMusic = try await playMix()
                guard !Task.isCancelled else { return }
                if !hasMusic { loadError = "No music found. Add some music to your Jellyfin library and try again." }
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
