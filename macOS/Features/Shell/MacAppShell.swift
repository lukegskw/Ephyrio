import SwiftUI
import JellyCore

enum MacDestination: String, CaseIterable, Identifiable {
    case home, search, albums, artists, tracks, genres, favorites, playlists
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .home: "house.fill"
        case .search: "magnifyingglass"
        case .albums: "square.stack.fill"
        case .artists: "person.2.fill"
        case .tracks: "music.note.list"
        case .genres: "guitars.fill"
        case .favorites: "heart.fill"
        case .playlists: "list.bullet.rectangle"
        }
    }
}

struct MacRootView: View {
    private let environment = AppEnvironment.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        #if DEBUG
        let _ = StartupTrace.rootBody()
        #endif
        Group {
            if let session = environment.auth.session {
                MacAppShell(player: environment.player).id(session.serverID + "/" + session.userID)
            } else {
                OnboardingView(auth: environment.auth)
                    .frame(minWidth: 900, minHeight: 600)
            }
        }
            .environment(\.artworkStore, environment.auth.session.map { environment.artworkStore(for: $0) })
            .jellyBeatTheme()
            .launchAnimation()
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { environment.persister.flushNow() }
            }
    }
}

struct MacAppShell: View {
    let player: PlayerEngine
    @State private var selection: MacDestination? = .home

    var body: some View {
        VStack(spacing: 0) {
            NavigationSplitView {
                List(selection: $selection) {
                    link(.home)
                    link(.search)
                    Section("Library") {
                        ForEach([MacDestination.albums, .artists, .tracks, .genres, .favorites]) { link($0) }
                    }
                    Section { link(.playlists) }
                }
                .listStyle(.sidebar)
                .navigationTitle("JellyBeat")
                .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 280)
            } detail: {
                if let selection {
                    MacDestinationView(destination: selection)
                        .id(selection)
                } else {
                    ContentUnavailableView("Choose your music", systemImage: "music.note")
                }
            }
            .navigationSplitViewStyle(.balanced)
            MacPlayerBar(player: player)
        }
        .frame(minWidth: 900, minHeight: 600)
    }

    private func link(_ destination: MacDestination) -> some View {
        NavigationLink(value: destination) {
            Label(destination.title, systemImage: destination.symbol)
                .accessibilityIdentifier("mac.nav.\(destination.rawValue)")
        }
        .listItemTint(Theme.accent)
    }
}

/// Browsing content is added in P8.2; route identity and the persistent footer are established here.
private struct MacDestinationView: View {
    let destination: MacDestination
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: destination.symbol).font(.system(size: 44)).foregroundStyle(Theme.accent)
            Text(destination.title).font(.largeTitle.bold()).accessibilityIdentifier("mac.destination.title")
            Text("Your music will appear here when your library is connected.")
                .foregroundStyle(Theme.muted).multilineTextAlignment(.center)
        }
        .padding(32)
        .accessibilityElement(children: .contain)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.ink)
        .navigationTitle(destination.title)
    }
}
