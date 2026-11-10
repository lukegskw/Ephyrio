import Foundation
import JellyfinAPI
import Testing
@testable import JellyCore

/// Plays real tracks from your server through the real engine. Opt-in: runs only when `JELLYBEAT_LIVE_URL` is set.
/// It signs in with Quick Connect (approve the printed code in Jellyfin), fetches 3 random tracks, plays them (direct play,
/// then a forced 128 kbps transcode) and then signs out. Nothing is stored in the repo; the URL comes from your shell.
@MainActor @Suite struct PlayerLiveTests {
    @Test(.enabled(if: liveServerAddress != nil, "set JELLYBEAT_LIVE_URL to run against a real server"),
          .timeLimit(.minutes(5)))
    func playsRealTracksFromTheServer() async throws {
        let address = try #require(liveServerAddress)
        let discovered = try await ServerDiscovery().discover(address)
        print("\n[live] Server: \(discovered.info.serverName) \(discovered.info.version)")

        let store = InMemorySecretStore()
        let client = try DeviceIdentity.clientInfo(store: store, deviceName: "JellyBeat live test")
        let auth = AuthService(store: store, client: client)

        let challenge = try await auth.startQuickConnect(on: discovered.url)
        print("[live] Quick Connect code: \(challenge.code)  (Jellyfin > user menu > Quick Connect; 2 minutes)\n")
        let session = try await auth.completeQuickConnect(challenge, pollInterval: .seconds(2), timeout: .seconds(120))
        defer { Task { await auth.signOut() } }

        // Three random tracks, mapped with the real mapper, so this also checks the models against real data.
        var components = try #require(URLComponents(
            url: session.serverURL.appendingPathComponent("Items"), resolvingAgainstBaseURL: false))
        components.queryItems = [
            URLQueryItem(name: "IncludeItemTypes", value: "Audio"),
            URLQueryItem(name: "Recursive", value: "true"),
            URLQueryItem(name: "SortBy", value: "Random"),
            URLQueryItem(name: "Limit", value: "3"),
            URLQueryItem(name: "UserId", value: session.userID),
        ]
        var request = URLRequest(url: try #require(components.url))
        request.setValue(client.authorizationHeader(token: session.accessToken), forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        let page = try jellyfinDecoder().decode(BaseItemDtoQueryResult.self, from: data)
        let tracks = (page.items ?? []).tracks
        try #require(tracks.count >= 2, "the library needs at least 2 audio tracks for this test")
        for track in tracks { print("[live] queued: \(track.artistName) - \(track.title) (\(Int(track.duration)) s, \(track.container ?? "?"))") }

        let builder = StreamURLBuilder(session: session, deviceID: client.deviceId)
        let engine = PlayerEngine(backend: AVQueuePlayerBackend()) { track in
            builder.url(forTrack: track.id, quality: .original)
        }
        if let first = tracks.first, let url = builder.url(forTrack: first.id) {
            print("[live] stream URL (token hidden): \(StreamURLBuilder.redacted(url))")
        }

        engine.play(tracks)
        try await Task.sleep(for: .seconds(0.1))
        var heard = false
        for _ in 0..<400 where !heard {            // up to ~20 s for the stream to start
            heard = engine.elapsed > 2
            if engine.error != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        print("[live] now playing: \(engine.currentTrack?.title ?? "-") at \(String(format: "%.1f", engine.elapsed)) s of \(String(format: "%.0f", engine.duration)) s")
        #expect(engine.error == nil, "playback error: \(engine.error?.message ?? "")")
        #expect(heard, "the track never got past 2 seconds")

        let firstID = engine.currentTrack?.id
        engine.next()
        try await Task.sleep(for: .seconds(4))
        print("[live] after next: \(engine.currentTrack?.title ?? "-") at \(String(format: "%.1f", engine.elapsed)) s")
        #expect(engine.currentTrack?.id != firstID)
        #expect(engine.elapsed > 1)
        #expect(engine.error == nil)

        engine.stop()

        // Forced transcode (what a cellular connection would use): the server must answer with an HLS/AAC stream.
        let transcoding = PlayerEngine(backend: AVQueuePlayerBackend()) { track in
            builder.url(forTrack: track.id, quality: .kbps128)
        }
        transcoding.play([tracks[0]])
        var transcodedHeard = false
        for _ in 0..<600 where !transcodedHeard {   // transcoding can take a while to start: up to ~30 s
            transcodedHeard = transcoding.elapsed > 2
            if transcoding.error != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        print("[live] transcoded at 128 kbps: \(transcoding.currentTrack?.title ?? "-") at \(String(format: "%.1f", transcoding.elapsed)) s")
        #expect(transcoding.error == nil, "transcoded playback error: \(transcoding.error?.message ?? "")")
        #expect(transcodedHeard, "the transcoded stream never got past 2 seconds")
        transcoding.stop()
        print("[live] done; signing out.")
    }
}
