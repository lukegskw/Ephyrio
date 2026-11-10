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

/// Opt-in, like the other live tests: sends real playback reports to your server (no audio is played) and then asks the
/// server which sessions exist, to prove it registered "playing", "paused" and "stopped". Approve the printed Quick
/// Connect code in Jellyfin. Run: `JELLYBEAT_LIVE_URL=http://your-server:8096 swift test --package-path Packages/JellyCore
/// --filter serverRegistersPlaybackReports`.
@MainActor @Suite struct PlaybackReportLiveTests {
    @Test(.enabled(if: liveServerAddress != nil, "set JELLYBEAT_LIVE_URL to run against a real server"),
          .timeLimit(.minutes(5)))
    func serverRegistersPlaybackReports() async throws {
        let address = try #require(liveServerAddress)
        let discovered = try await ServerDiscovery().discover(address)
        print("\n[live] Server: \(discovered.info.serverName) \(discovered.info.version)")

        let store = InMemorySecretStore()
        let client = try DeviceIdentity.clientInfo(store: store, deviceName: "JellyBeat report test")
        let auth = AuthService(store: store, client: client)
        let challenge = try await auth.startQuickConnect(on: discovered.url)
        print("[live] Quick Connect code: \(challenge.code)  (approve it in Jellyfin; 2 minutes)\n")
        let session = try await auth.completeQuickConnect(challenge, pollInterval: .seconds(2), timeout: .seconds(120))
        defer { Task { await auth.signOut() } }

        let track = try #require(try await LibraryClient(session: session, client: client).randomTracks(limit: 1).first)
        print("[live] reporting playback of: \(track.artistName) - \(track.title)")

        let reporter = PlaybackReportClient(session: session, client: client)
        let requester = AuthenticatedRequester(session: session, client: client, urlSession: .shared)
        let playSession = UUID().uuidString
        func info(position: Double, paused: Bool) -> PlaybackReportInfo {
            PlaybackReportInfo(itemID: track.id, playSessionID: playSession, positionTicks: PlaybackReportInfo.ticks(fromSeconds: position),
                               isPaused: paused, playMethod: .directPlay, repeatMode: .off, isShuffled: false)
        }
        /// Our own session as the server sees it right now.
        func mySession() async throws -> SessionInfoDto? {
            let url = try #require(requester.url(path: "/Sessions", query: [("deviceId", client.deviceId)]))
            let data = try await requester.send(requester.request(url: url, method: "GET"))
            return try JellyfinJSON.decoder().decode([SessionInfoDto].self, from: data).first { $0.deviceID == client.deviceId }
        }

        try await reporter.send(.started(info(position: 0, paused: false)))
        let playing = try await mySession()
        print("[live] after start: now playing = \(playing?.nowPlayingItem?.name ?? "nothing"), paused = \(String(describing: playing?.playState?.isPaused))")
        #expect(playing?.nowPlayingItem?.id == track.id, "the dashboard should show the track as playing")
        #expect(playing?.playState?.isPaused == false)

        try await reporter.send(.progress(info(position: 12, paused: true)))
        let paused = try await mySession()
        print("[live] after pause: paused = \(String(describing: paused?.playState?.isPaused)), position = \(String(describing: paused?.playState?.positionTicks))")
        #expect(paused?.playState?.isPaused == true)
        #expect(paused?.playState?.positionTicks == PlaybackReportInfo.ticks(fromSeconds: 12))

        try await reporter.send(.stopped(info(position: 12, paused: false)))
        let stopped = try await mySession()
        print("[live] after stop: now playing = \(stopped?.nowPlayingItem?.name ?? "nothing")")
        #expect(stopped?.nowPlayingItem == nil, "the session should no longer show a playing track")
        print("[live] done; signing out.")
    }
}
