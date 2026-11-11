import Foundation
import Testing
@testable import JellyCore

/// Opt-in, read-only (it changes nothing on the server): runs every query Home depends on against the real server,
/// one by one, so a contract mismatch (wrong filter, response shape, field) points at the exact query. Sign in with
/// Quick Connect: approve the printed code in Jellyfin. Run:
/// `JELLYBEAT_LIVE_URL=http://your-server:8096 swift test --package-path Packages/JellyCore --filter homeQueriesAgainstRealServer`
/// An empty shelf is normal for a library without history or favorites; what must not happen is an *error*.
@MainActor @Suite struct HomeLiveTests {
    @Test(.enabled(if: liveServerAddress != nil, "set JELLYBEAT_LIVE_URL to run against a real server"),
          .timeLimit(.minutes(5)))
    func homeQueriesAgainstRealServer() async throws {
        let address = try #require(liveServerAddress)
        let discovered = try await ServerDiscovery().discover(address)
        print("\n[live] Server: \(discovered.info.serverName) \(discovered.info.version)")

        let store = InMemorySecretStore()
        let client = try DeviceIdentity.clientInfo(store: store, deviceName: "JellyBeat Home test")
        let auth = AuthService(store: store, client: client)
        let challenge = try await auth.startQuickConnect(on: discovered.url)
        print("[live] Quick Connect code: \(challenge.code)  (approve it in Jellyfin; 2 minutes)\n")
        let session = try await auth.completeQuickConnect(challenge, pollInterval: .seconds(2), timeout: .seconds(120))
        defer { Task { await auth.signOut() } }

        let library = LibraryClient(session: session, client: client)

        /// Runs one query, prints how it went and records an issue if it threw.
        func run<T>(_ name: String, _ query: () async throws -> [T]) async -> [T] {
            let started = ContinuousClock.now
            do {
                let items = try await query()
                print("[live] \(name): \(items.count) item(s) in \(ContinuousClock.now - started)")
                return items
            } catch {
                print("[live] \(name): FAILED with \(error)")
                Issue.record("\(name) failed against the real server: \(error)")
                return []
            }
        }

        let recent = await run("recentlyPlayed") { try await library.recentlyPlayed(limit: 12) }
        let added = await run("recentlyAddedAlbums") { try await library.recentlyAddedAlbums(limit: 12) }
        let favorites = await run("favoriteMusic") { try await library.favoriteMusic(limit: 16) }
        let randomAlbums = await run("randomAlbums") { try await library.randomAlbums(limit: 12) }
        let artists = await run("frequentArtists") { try await library.frequentArtists(limit: 6) }
        if let first = recent.first { print("[live]   e.g. recently played: \(first.artistName) - \(first.title)") }
        if let first = added.first { print("[live]   e.g. latest album: \(first.artistName) - \(first.title)") }
        if let first = artists.first { print("[live]   e.g. frequent artist: \(first.name)") }

        // Everything the shelves return must be usable by the UI: an id, a name and no duplicates inside a shelf.
        #expect(Set(recent.map(\.id)).count == recent.count, "recently played has duplicates")
        #expect(Set(added.map(\.id)).count == added.count, "latest albums has duplicates")
        #expect(Set(favorites.map(\.id)).count == favorites.count, "favorites has duplicates")
        #expect(Set(randomAlbums.map(\.id)).count == randomAlbums.count, "random albums has duplicates")

        // An InstantMix needs an item to start from: prefer a frequent artist, else any album, else any track.
        if let seed = artists.first?.id ?? randomAlbums.first?.id ?? recent.first?.id {
            let mix = await run("instantMix") { try await library.instantMix(itemID: seed, limit: 50) }
            #expect(Set(mix.map(\.id)).count == mix.count, "the mix has duplicates")
        } else {
            print("[live] instantMix: skipped (no artist, album or track to start from)")
        }

        // A full album must come back complete and in disc/track order.
        if let album = randomAlbums.first ?? added.first {
            let tracks = await run("albumTracks (\(album.title))") { try await library.albumTracks(albumID: album.id) }
            let order = tracks.map { [$0.discNumber ?? 1, $0.trackNumber ?? 0] }
            #expect(order == order.sorted { ($0[0], $0[1]) < ($1[0], $1[1]) }, "album tracks are not in disc/track order")
            if let expected = album.trackCount { print("[live]   the album claims \(expected) track(s), got \(tracks.count)") }
        } else {
            print("[live] albumTracks: skipped (the library has no albums)")
        }

        // The combined call Home actually makes: every shelf at once, none may have failed.
        let started = ContinuousClock.now
        let home = try await library.home()
        print("[live] home(): \(ContinuousClock.now - started), failed shelves: \(home.failedSections.isEmpty ? "none" : home.failedSections.map(\.rawValue).sorted().joined(separator: ", "))")
        #expect(home.failedSections.isEmpty, "these Home shelves failed against the real server: \(home.failedSections)")
        print("[live] done; signing out.")
    }
}
