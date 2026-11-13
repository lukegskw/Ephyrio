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
    /// Remembers the queue and position between launches; `RootView` flushes it when the app leaves the foreground.
    let persister: PlaybackStatePersister
    /// The streaming quality for each kind of connection, edited in Settings.
    let streaming: StreamingSettingsModel

    private var artworkSession: UserSession?
    private var artwork: ArtworkImageStore?
    private var homeSession: UserSession?
    private var home: HomeModel?
    private var librarySession: UserSession?
    private var library: LibraryModel?
    private var searchSession: UserSession?
    private var search: SearchModel?
    private(set) var isSigningOut = false
    private var playbackRequestGeneration = 0

    #if os(iOS)
    /// Shared by the phone and CarPlay: a newer play request supersedes a collection still loading elsewhere.
    func play(_ request: PlaybackRequest, for session: UserSession,
              isCurrent: @escaping @MainActor () -> Bool = { true }) async throws -> Bool {
        guard auth.session == session, !isSigningOut, isCurrent() else { throw CancellationError() }
        if request.replacesQueue { playbackRequestGeneration += 1 }
        let generation = playbackRequestGeneration
        let library = LibraryClient(session: session, client: client)
        return try await request.perform(on: player, using: library) {
            self.auth.session == session && !self.isSigningOut && isCurrent()
                && (!request.replacesQueue || self.playbackRequestGeneration == generation)
        }
    }
    #endif

    func homeModel(for session: UserSession) -> HomeModel {
        if homeSession == session, let home { return home }
        home?.invalidate()
        let library = LibraryClient(session: session, client: client)
        let model = HomeModel(store: FileHomeSnapshotStore.standard(session: session)) { try await library.home() }
        home = model
        homeSession = session
        return model
    }

    /// The Library tab's lists for this server and account. Each list loads its pages on demand.
    func libraryModel(for session: UserSession) -> LibraryModel {
        if librarySession == session, let library { return library }
        library?.invalidate()
        let reader = LibraryClient(session: session, client: client)
        let model = LibraryModel(
            loadPage: { content, start, limit in try await reader.libraryPage(content, startIndex: start, limit: limit) },
            loadOffset: { content, letter in try await reader.libraryOffset(content, before: letter) })
        library = model
        librarySession = session
        return model
    }

    /// The Search tab's state for this server and account (recent searches are kept per account).
    func searchModel(for session: UserSession) -> SearchModel {
        if searchSession == session, let search { return search }
        search?.invalidate()
        let reader = LibraryClient(session: session, client: client)
        let model = SearchModel(store: UserDefaultsRecentSearches(session: session)) { try await reader.search($0) }
        search = model
        searchSession = session
        return model
    }

    /// Favorites or unfavorites an item (song, album, artist) for the signed-in account. The queue changes only once the
    /// server accepted it. Returns whether it did.
    func setFavorite(id: String, wanted: Bool) async -> Bool {
        guard let session = auth.session else { return false }
        do {
            try await LibraryClient(session: session, client: client).setFavorite(trackID: id, isFavorite: wanted)
            player.setFavorite(wanted, forTrackID: id)        // a no-op for anything that is not a queued song
            return true
        } catch {
            return false
        }
    }

    /// Settings > Clear cache: covers (memory and disk) and the saved Home feed.
    func clearCaches() async {
        artwork?.clearAll()
        await home?.clearAndReload()
    }

    /// Bytes the account's cover cache holds on disk.
    var imageCacheBytes: Int { artwork?.diskBytes ?? 0 }

    /// What the "Add to playlist" sheet reads and writes.
    func playlistEditor(for session: UserSession) -> PlaylistEditor {
        .live(LibraryClient(session: session, client: client))
    }

    /// What the album, artist and playlist screens read, for the signed-in account.
    func detailsProvider(for session: UserSession) -> DetailsProvider {
        .live(LibraryClient(session: session, client: client))
    }

    /// Shared by every library component, scoped to the current server and account.
    func artworkStore(for session: UserSession) -> ArtworkImageStore {
        if artworkSession == session, let artwork { return artwork }
        artwork?.clear()
        let store = ArtworkImageStore(session: session, client: client)
        artwork = store
        artworkSession = session
        return store
    }

    /// Signs out cleanly: playback stops and the server is told, and only then does the session (token) go away.
    func signOut() async {
        guard !isSigningOut else { return }
        isSigningOut = true
        defer { isSigningOut = false }
        let endingSession = homeSession
        home?.invalidate()
        library?.invalidate()
        search?.invalidate()
        player.stop()
        await reporter.flush()
        persister.flushNow()          // the queue is empty now, so this deletes the saved playback state
        artwork?.clear()
        artwork = nil
        artworkSession = nil
        await auth.signOut()
        if homeSession == endingSession {
            home = nil
            homeSession = nil
        }
        if searchSession == endingSession {
            search = nil
            searchSession = nil
        }
        if librarySession == endingSession {
            library = nil
            librarySession = nil
        }
    }

    /// A library reader for the signed-in user, or nil when signed out.
    func libraryClient() -> LibraryClient? {
        auth.session.map { LibraryClient(session: $0, client: client) }
    }

    private init() {
        #if DEBUG
        StartupTrace.log("AppEnvironment init begins")
        defer { StartupTrace.log("AppEnvironment init ends") }
        #endif
        let store = KeychainSecretStore()
        // If the Keychain cannot supply a persisted device id, fall back to a temporary one so the app still runs.
        let client = (try? DeviceIdentity.clientInfo(store: store))
            ?? ClientInfo(deviceName: DeviceIdentity.modelIdentifier, deviceId: UUID().uuidString.lowercased(), version: "0.0.0")
        let auth = AuthService(store: store, client: client)
        let network = NetworkMonitor()
        let deviceID = client.deviceId
        let streaming = StreamingSettingsModel(store: UserDefaultsStreamingSettingsStore())

        self.auth = auth
        self.client = client
        self.streaming = streaming
        self.network = network
        #if os(iOS) || os(tvOS)
        let audioSession: AudioSessionController? = AVAudioSessionController()
        #else
        let audioSession: AudioSessionController? = nil   // macOS has no audio session
        #endif
        player = PlayerEngine(backend: AVQueuePlayerBackend(), session: audioSession) { track in
            guard let session = auth.session else { return nil }
            return StreamURLBuilder(session: session, deviceID: deviceID)
                .url(forTrack: track.id, quality: streaming.quality(for: network.kind))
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
                StreamURLBuilder.playMethod(for: track, quality: streaming.quality(for: network.kind))
            },
            sender: { [auth, client] in
                auth.session.map { PlaybackReportClient(session: $0, client: client) }
            }
        )
        let playbackStore = FilePlaybackStateStore.standard()
        persister = PlaybackStatePersister(engine: player, store: playbackStore, userID: { [auth] in auth.session?.userID })
        remoteCommands = RemoteCommandService(engine: player) { [auth, client, player] track, wanted in
            guard let session = auth.session else { return }
            // Only mirror the change locally once the server accepted it.
            do {
                try await LibraryClient(session: session, client: client).setFavorite(trackID: track.id, isFavorite: wanted)
                player.setFavorite(wanted, forTrackID: track.id)
            } catch {}
        }

        // Bring back the last queue (paused) BEFORE the persister starts: it would otherwise see the empty queue and
        // delete the very state we are about to restore. A saved state of another user (or with nobody signed in)
        // is dropped, never restored.
        Task { @MainActor [auth, player, persister, playbackStore] in
            if let saved = playbackStore.load() {
                if let userID = auth.session?.userID, saved.userID == userID {
                    await player.restore(saved)
                } else {
                    playbackStore.clear()
                }
            }
            persister.start()
        }
    }
}
