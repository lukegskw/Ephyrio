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
                    let environment = AppEnvironment.shared
                    guard !environment.isSigningOut else { throw CancellationError() }
                    let library = LibraryClient(session: session, client: environment.client)
                    let tracks: [Track]
                    switch request {
                    case .shuffle: tracks = try await library.randomTracks(limit: 20)
                    case .track(let track): tracks = [track]
                    case .artistMix(let artist):
                        // The server's mix is "similar music" and may open with someone else; open with the artist's own song.
                        async let mix = library.instantMix(itemID: artist.id)
                        async let own = try? library.artistTopTracks(artistID: artist.id, limit: 1)
                        let seed = await own?.first
                        let rest = try await mix
                        tracks = seed.map { first in [first] + rest.filter { $0.id != first.id } } ?? rest
                    case .artistRadio(let artist, let first):
                        // The server's mix is "similar music" and may open with another artist; open with theirs.
                        tracks = [first] + (try await library.instantMix(itemID: artist.id)).filter { $0.id != first.id }
                    case .tracks(let songs, _, _), .playNext(let songs), .addToQueue(let songs): tracks = songs
                    case .enqueue(let source, _):
                        switch source {
                        case .tracks(let songs): tracks = songs
                        case .album(let album): tracks = try await library.albumTracks(albumID: album.id)
                        case .playlist(let playlist): tracks = try await library.playlistTracks(playlistID: playlist.id)
                        case .artist(let artist): tracks = try await library.artistTopTracks(artistID: artist.id, limit: 20)
                        }
                    case .libraryTrack(let list, let index):
                        // The tapped song and the ones after it, in the list's own order (a long list is not queued whole).
                        tracks = try await list.items(from: index, count: 100).compactMap(\.track)
                    }
                    try Task.checkCancellation()
                    // A request started before logout must never start music for a signed-out or different account.
                    guard auth.session == session, !environment.isSigningOut else { throw CancellationError() }
                    guard !tracks.isEmpty else { return false }
                    switch request {
                    case .shuffle: environment.player.play(tracks, shuffled: true)
                    case .tracks(_, let index, let shuffled):
                        environment.player.play(tracks, startingAt: shuffled ? nil : index, shuffled: shuffled)
                    case .playNext: environment.player.playNext(tracks)
                    case .addToQueue: environment.player.addToQueue(tracks)
                    case .enqueue(_, let next): next ? environment.player.playNext(tracks) : environment.player.addToQueue(tracks)
                    case .track, .artistMix, .artistRadio, .libraryTrack: environment.player.play(tracks)
                    }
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
