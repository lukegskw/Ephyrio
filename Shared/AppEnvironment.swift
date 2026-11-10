import Foundation
import JellyCore

/// Process-wide services, shared by the phone/TV UI, CarPlay and remote commands (CLAUDE.md: one instance per process).
@MainActor
final class AppEnvironment {
    static let shared = AppEnvironment()

    let auth: AuthService
    let client: ClientInfo
    let network: NetworkMonitor
    let player: PlayerEngine
    /// Keep these alive for the whole process: they publish "now playing" and answer the remote controls.
    let nowPlaying: NowPlayingService
    let remoteCommands: RemoteCommandService
    /// Tells the server what is playing (dashboard session, play counts).
    let reporter: PlaybackReporter

    /// Signs out cleanly: playback stops and the server is told, and only then does the session (token) go away.
    func signOut() async {
        player.stop()
        await reporter.flush()
        await auth.signOut()
    }

    /// A library reader for the signed-in user, or nil when signed out.
    func libraryClient() -> LibraryClient? {
        auth.session.map { LibraryClient(session: $0, client: client) }
    }

    private init() {
        let store = KeychainSecretStore()
        // If the Keychain cannot supply a persisted device id, fall back to a temporary one so the app still runs.
        let client = (try? DeviceIdentity.clientInfo(store: store))
            ?? ClientInfo(deviceName: DeviceIdentity.modelIdentifier, deviceId: UUID().uuidString.lowercased(), version: "0.0.0")
        let auth = AuthService(store: store, client: client)
        let network = NetworkMonitor()
        let deviceID = client.deviceId
        let settings = StreamingSettings()   // persisted and editable in P3.9

        self.auth = auth
        self.client = client
        self.network = network
        #if os(iOS) || os(tvOS)
        let audioSession: AudioSessionController? = AVAudioSessionController()
        #else
        let audioSession: AudioSessionController? = nil   // macOS has no audio session
        #endif
        player = PlayerEngine(backend: AVQueuePlayerBackend(), session: audioSession) { track in
            guard let session = auth.session else { return nil }
            return StreamURLBuilder(session: session, deviceID: deviceID)
                .url(forTrack: track.id, quality: settings.quality(for: network.kind))
        }

        nowPlaying = NowPlayingService(
            engine: player,
            publisher: SystemNowPlayingPublisher(),
            loadArtwork: { [auth, client] image in
                guard let session = await auth.session else { return nil }
                return await ArtworkLoader(session: session, client: client).data(for: image)
            },
            makeArtwork: NowPlayingArtwork.make
        )
        reporter = PlaybackReporter(
            engine: player,
            playMethod: { [network] track in
                StreamURLBuilder.playMethod(for: track, quality: settings.quality(for: network.kind))
            },
            sender: { [auth, client] in
                auth.session.map { PlaybackReportClient(session: $0, client: client) }
            }
        )
        remoteCommands = RemoteCommandService(engine: player) { [auth, client, player] track, wanted in
            guard let session = auth.session else { return }
            // Only mirror the change locally once the server accepted it.
            do {
                try await LibraryClient(session: session, client: client).setFavorite(trackID: track.id, isFavorite: wanted)
                player.setFavorite(wanted, forTrackID: track.id)
            } catch {}
        }
    }
}
