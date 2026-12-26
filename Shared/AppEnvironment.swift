import Foundation
import Observation
import JellyCore

@MainActor @Observable
final class SessionRefreshState {
    var revision = 0
}

/// Process-wide services shared by the phone/TV/Mac UI, CarPlay, Watch bridge and remote commands.
@MainActor
final class AppEnvironment {
    static let shared = AppEnvironment()

    let auth: AuthService
    let sessionState = SessionRefreshState()
    let client: ClientInfo
    let network: NetworkMonitor
    let player: PlayerEngine
    let sleepTimer: SleepTimer
    /// Keep these alive for the whole process: they publish "now playing" and answer the remote controls.
    let nowPlaying: NowPlayingService
    let remoteCommands: RemoteCommandService
    let remoteReceiver = RemoteControlReceiver()
    /// Tells the server what is playing (dashboard session, play counts).
    let reporter: PlaybackReporter
    /// Remembers the queue and position between launches; `RootView` flushes it when the app leaves the foreground.
    let persister: PlaybackStatePersister
    /// Continues playback with similar tracks from the library once the queue finishes.
    let autoplay: AutoplayService
    /// The streaming quality for each kind of connection, edited in Settings.
    let streaming: StreamingSettingsModel
    #if os(iOS) || os(macOS)
    let downloads: DownloadManager
    #endif
    #if os(iOS)
    let chromecast: ChromecastService
    let watchBridge: WatchCompanionBridge
    let widgetBridge: WidgetBridge
    private let routingBackend: RoutingPlaybackBackend
    #endif

    let notices = NoticeCenter()
    let librarySync = LibrarySyncStatus()
    private var repositorySession: UserSession?
    private var repositoryScope: String?
    private var repository: LibraryRepository?
    private var syncTask: Task<Void, Never>?

    private var artworkSession: UserSession?
    private var artwork: ArtworkImageStore?
    private var homeSession: UserSession?
    private var homeScope: String?
    private var home: HomeModel?
    private var librarySession: UserSession?
    private var libraryScope: String?
    private var library: LibraryModel?
    private var searchSession: UserSession?
    private var searchScope: String?
    private var search: SearchModel?
    private var lyricsSession: UserSession?
    private var lyrics: LyricsModel?
    private var libraryFilters: [String: MusicLibraryFilterModel] = [:]
    private var remoteReceiverSession: UserSession?
    #if os(iOS)
    private var remoteSessionsSession: UserSession?
    private var remoteSessionsController: RemoteSessionController?
    #endif
    private(set) var isSigningOut = false
    private var playbackRequestGeneration = 0
    private var favoriteWrites: [String: Int] = [:]
    private var favoritePending: [String: Int] = [:]
    private var favoriteReads: [String: Int] = [:]
    /// Siri snapshots this before resolving a name, so a newer phone/car selection wins during that search too.
    var playbackRequestRevision: Int { playbackRequestGeneration }

    #if os(iOS) || os(macOS)
    func prepareDownloads() async {
        if let session = auth.session { await downloads.activate(session, client: client) }
        else { await downloads.deactivate() }
    }
    func download(_ source: EnqueueSource, for session: UserSession) async throws {
        guard auth.session == session, !isSigningOut else { throw CancellationError() }
        await downloads.activate(session, client: client)
        guard auth.session == session, !isSigningOut else { throw CancellationError() }
        let reader = libraryClient(for: session)
        let tracks: [Track]
        let collection: DownloadCollection?
        switch source {
        case .tracks(let values): tracks = values; collection = nil
        case .album(let album):
            tracks = try await reader.albumTracks(albumID: album.id)
            collection = DownloadCollection(source: .album(album), tracks: tracks)
        case .playlist(let playlist):
            tracks = try await reader.playlistTracks(playlistID: playlist.id)
            collection = DownloadCollection(source: .playlist(playlist), tracks: tracks)
        case .artist(let artist):
            tracks = try await reader.artistTracks(artistID: artist.id)
            collection = DownloadCollection(source: .artist(artist), tracks: tracks)
        }
        guard auth.session == session, !isSigningOut else { throw CancellationError() }
        downloads.enqueue(tracks, collection: collection)
    }
    #endif

    /// What every authenticated client does when the server rejects its token: the sign-in expired or was revoked.
    nonisolated static let rejectionHandler: @Sendable (UserSession) -> Void = { session in
        Task { @MainActor in AppEnvironment.shared.sessionWasRejected(session) }
    }

    /// A reader of the library for this account. Every one that talks to the server is made here, so a rejected token is
    /// noticed whichever screen (phone, car, widget of the future) made the request.
    func libraryClient(for session: UserSession) -> LibraryClient {
        let scope = metadataScope(for: session)
        let libraryID = metadataLibraryID(for: session)
        let raw = LibraryClient(session: session, client: client, onUnauthorized: Self.rejectionHandler, musicLibraryID: libraryID)
        if repositorySession != session || repository == nil || repositoryScope != scope {
            if let repository { Task { await repository.deactivate() } }
            syncTask?.cancel(); syncTask = nil
            librarySync.lastSynced = nil; librarySync.error = nil; librarySync.isSyncing = false
            repositorySession = session
            repositoryScope = scope
            repository = LibraryRepository(scope: scope, connected: { [network] in await network.isConnected },
                changed: { [weak self] in
                    await MainActor.run {
                        guard let self, self.auth.session == session, self.repositoryScope == scope else { return }
                        for kind in LibraryKind.allCases { self.library?.reloadLists(of: kind) }
                    }
                }, issue: { [weak self] in
                    await MainActor.run { self?.librarySync.error = "Couldn't update the library cache. Online music remains available." }
                })
        }
        return raw.cached(using: repository!)
    }

    func musicLibraryFilter(for session: UserSession) -> MusicLibraryFilterModel {
        let key = AccountScope.key(session)
        if let existing = libraryFilters[key] { return existing }
        let model = MusicLibraryFilterModel(scope: key, store: UserDefaultsMusicLibraryFilterStore())
        model.onSelectionChanged = { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.musicLibraryFilterDidChange(for: session)
            }
        }
        libraryFilters[key] = model
        return model
    }

    private func metadataLibraryID(for session: UserSession) -> String? {
        musicLibraryFilter(for: session).selectedLibraryID.flatMap { $0.isEmpty ? nil : $0 }
    }

    private func metadataScope(for session: UserSession) -> String {
        let base = AccountScope.key(session)
        if let libraryID = metadataLibraryID(for: session) {
            return base + ":lib:" + libraryID
        }
        return base
    }

    func loadMusicLibraries(for session: UserSession) async {
        guard auth.session == session, !isSigningOut else { return }
        let raw = LibraryClient(session: session, client: client, onUnauthorized: Self.rejectionHandler)
        let model = musicLibraryFilter(for: session)
        await model.load { try await raw.musicLibraries() }
    }

    private func musicLibraryFilterDidChange(for session: UserSession) async {
        guard auth.session == session, !isSigningOut else { return }
        await resetLibraryScopedState()
        sessionState.revision &+= 1
        await synchronizeLibrary(full: false)
    }

    private func resetLibraryScopedState() async {
        syncTask?.cancel(); syncTask = nil
        if let repository { await repository.deactivate() }
        repository = nil; repositorySession = nil; repositoryScope = nil
        librarySync.isSyncing = false; librarySync.lastSynced = nil; librarySync.error = nil
        home?.invalidate(); home = nil; homeSession = nil; homeScope = nil
        library?.invalidate(); library = nil; librarySession = nil; libraryScope = nil
        search?.invalidate(); search = nil; searchSession = nil; searchScope = nil
    }

    func synchronizeLibrary(full: Bool = false) async {
        guard let session = auth.session, !isSigningOut, network.isConnected else { return }
        let scope = metadataScope(for: session)
        let libraryID = metadataLibraryID(for: session)
        _ = libraryClient(for: session)
        guard let repository, repositoryScope == scope else { return }
        if let syncTask { await syncTask.value; if !full { return } }
        guard repositoryScope == scope else { return }
        if !full, let date = librarySync.lastSynced, Date().timeIntervalSince(date) < 300 {
            if let id = player.currentTrack?.id { await refreshFavorite(id: id, for: session) }
            return
        }
        let raw = LibraryClient(session: session, client: client, onUnauthorized: Self.rejectionHandler, musicLibraryID: libraryID)
        librarySync.isSyncing = true; librarySync.error = nil
        let task = Task { @MainActor [weak self] in
            do {
                try await repository.synchronize(full: full) { kind, start, limit, since in
                    try await raw.syncPage(kind: kind, start: start, limit: limit, since: since)
                }
                guard let self, self.auth.session == session, self.repositoryScope == scope, !Task.isCancelled else { return }
                self.librarySync.lastSynced = Date()
            } catch is CancellationError {} catch {
                guard let self, self.auth.session == session, self.repositoryScope == scope else { return }
                self.librarySync.error = UserFacingError.message(error)
                self.notices.report(error, id: "library-sync") { [weak self] in await self?.synchronizeLibrary(full: true) }
            }
        }
        syncTask = task
        await task.value
        if repositorySession == session, repositoryScope == scope {
            librarySync.isSyncing = false; syncTask = nil
            if let id = player.currentTrack?.id { await refreshFavorite(id: id, for: session) }
        }
    }

    /// The server answered 401 to `session`'s token. If it is still the signed-in account, end the sign-in the way a
    /// sign-out does (the music stops, the queue and the caches go) but without asking the server, and remember why: the
    /// phone shows the sign-in screen with a message, and the car shows the same message instead of its lists.
    func sessionWasRejected(_ session: UserSession) {
        guard auth.session == session, !isSigningOut else { return }
        Task { await endSession(expired: true) }
    }

    /// Shared by the phone, TV, Mac and CarPlay: a newer play request supersedes a collection still loading elsewhere.
    func play(_ request: PlaybackRequest, for session: UserSession, expectedRevision: Int? = nil,
              isCurrent: @escaping @MainActor () -> Bool = { true }) async throws -> Bool {
        guard auth.session == session, !isSigningOut, isCurrent(),
              expectedRevision == nil || expectedRevision == playbackRequestGeneration else { throw CancellationError() }
        if request.replacesQueue { playbackRequestGeneration += 1 }
        let generation = playbackRequestGeneration
        let library = libraryClient(for: session)
        do {
            return try await request.perform(on: player, using: library) {
                self.auth.session == session && !self.isSigningOut && isCurrent()
                    && (!request.replacesQueue || self.playbackRequestGeneration == generation)
            }
        } catch {
            notices.report(error, id: "playback-request") { [weak self] in
                guard let self, self.auth.session == session, self.playbackRequestGeneration == generation else { return }
                _ = try? await self.play(request, for: session, isCurrent: isCurrent)
            }
            throw error
        }
    }

    func homeModel(for session: UserSession) -> HomeModel {
        let scope = metadataScope(for: session)
        if homeSession == session, homeScope == scope, let home { return home }
        home?.invalidate()
        let library = libraryClient(for: session)
        let model = HomeModel(store: FileHomeSnapshotStore.standard(session: session, scope: scope)) { try await library.home() }
        home = model
        homeSession = session
        homeScope = scope
        return model
    }

    /// The Library tab's lists for this server and account. Each list loads its pages on demand.
    func libraryModel(for session: UserSession) -> LibraryModel {
        let scope = metadataScope(for: session)
        if librarySession == session, libraryScope == scope, let library { return library }
        library?.invalidate()
        let reader = libraryClient(for: session)
        let model = LibraryModel(
            loadPage: { content, start, limit in try await reader.libraryPage(content, startIndex: start, limit: limit) },
            loadOffset: { content, letter in try await reader.libraryOffset(content, before: letter) })
        library = model
        librarySession = session
        libraryScope = scope
        return model
    }

    /// The Search tab's state for this server and account (recent searches are kept per account).
    func searchModel(for session: UserSession) -> SearchModel {
        let scope = metadataScope(for: session)
        if searchSession == session, searchScope == scope, let search { return search }
        search?.invalidate()
        let reader = libraryClient(for: session)
        let model = SearchModel(store: UserDefaultsRecentSearches(session: session)) { try await reader.search($0) }
        search = model
        searchSession = session
        searchScope = scope
        return model
    }

    /// Per-account lyrics loader and cache for the Now Playing views across platforms.
    func lyricsModel(for session: UserSession) -> LyricsModel {
        if lyricsSession == session, let lyrics { return lyrics }
        lyrics?.invalidate()
        let model = LyricsModel.live(client: libraryClient(for: session), session: session)
        lyrics = model
        lyricsSession = session
        return model
    }

    func startRemoteReceiver(for session: UserSession) {
        guard auth.session == session, !isSigningOut, remoteReceiverSession != session else { return }
        activateRemoteReceiver(for: session)
    }

    func ensureRemoteReceiver(for session: UserSession) {
        guard auth.session == session, !isSigningOut else { return }
        guard remoteReceiverSession != session || !remoteReceiver.isConnected else { return }
        activateRemoteReceiver(for: session)
    }

    private func activateRemoteReceiver(for session: UserSession) {
        remoteReceiverSession = session
        let remoteClient = RemoteSessionClient(session: session, client: client, onUnauthorized: Self.rejectionHandler)
        let library = libraryClient(for: session)
        remoteReceiver.start(
            reportCapabilities: { try await remoteClient.reportCapabilities() },
            webSocketRequest: { remoteClient.webSocketRequest() },
            loadTracks: { ids in try await library.tracks(ids: ids) },
            player: player
        )
    }

    #if os(iOS)
    func remoteSessionController(for session: UserSession) -> RemoteSessionController {
        if remoteSessionsSession == session, let remoteSessionsController { return remoteSessionsController }
        remoteSessionsController?.clear()
        let remoteClient = RemoteSessionClient(session: session, client: client, onUnauthorized: Self.rejectionHandler)
        let controller = RemoteSessionController.live(client: remoteClient)
        remoteSessionsController = controller
        remoteSessionsSession = session
        return controller
    }
    #endif

    /// Favorites or unfavorites an item (song, album, artist) for the signed-in account. The queue changes only once the
    /// server accepted it. Returns whether it did.
    func setFavorite(id: String, wanted: Bool) async -> Bool {
        guard let session = auth.session, !isSigningOut else { return false }
        let key = AccountScope.key(session) + ":" + id
        favoriteWrites[key, default: 0] += 1
        let revision = favoriteWrites[key]
        favoritePending[key, default: 0] += 1
        defer { favoritePending[key, default: 1] -= 1 }
        do {
            try await libraryClient(for: session).setFavorite(trackID: id, isFavorite: wanted)
            guard auth.session == session, !isSigningOut, favoriteWrites[key] == revision else { return false }
            player.setFavorite(wanted, forTrackID: id)        // a no-op for anything that is not a queued song
            if let home {
                if let track = player.queue.first(where: { $0.id == id }) { home.recordFavorite(.track(track), isFavorite: wanted) }
                else if !home.recordFavorite(id: id, isFavorite: wanted) { Task { await home.refresh() } }
            }
            return true
        } catch {
            return false
        }
    }

    /// TV/CarPlay may display a track restored from an older queue. Do not treat its stored heart as current server data.
    func refreshFavorite(id: String, for session: UserSession) async {
        let key = AccountScope.key(session) + ":" + id
        guard auth.session == session, !isSigningOut, network.isConnected, player.currentTrack?.id == id,
              favoritePending[key, default: 0] == 0 else { return }
        favoriteReads[key, default: 0] += 1
        let read = favoriteReads[key], revision = favoriteWrites[key, default: 0], playback = player.playSessionID
        do {
            let state = try await libraryClient(for: session).favoriteState(itemID: id)
            guard !Task.isCancelled, auth.session == session, !isSigningOut, player.currentTrack?.id == id,
                  player.playSessionID == playback, favoriteWrites[key, default: 0] == revision, favoriteReads[key] == read,
                  favoritePending[key, default: 0] == 0, player.currentTrack?.isFavorite != state else { return }
            player.setFavorite(state, forTrackID: id)
            if let track = player.currentTrack { home?.recordFavorite(.track(track), isFavorite: state) }
            await repository?.recordFavorite(id: id, wanted: state)
        } catch { /* Keep existing metadata offline; explicit writes still report failure. */ }
    }

    /// Settings > Clear cache: covers (memory and disk) and the saved Home feed.
    func clearCaches() async {
        let session = auth.session, clearingRepository = repository, clearingHome = home, clearingLyrics = lyrics, pendingSync = syncTask
        artwork?.clearAll()
        pendingSync?.cancel()
        do { try await clearingRepository?.clear() }
        catch { if auth.session == session { librarySync.error = "Couldn't clear the library cache. Try again." } }
        await pendingSync?.value
        guard auth.session == session else { return }
        syncTask = nil; librarySync.lastSynced = nil
        clearingHome?.clear()
        clearingLyrics?.clearCache()
        // Clearing storage finishes promptly; rebuilding it is visible background work, not a blocking Settings action.
        Task { @MainActor [weak self] in
            guard let self, self.auth.session == session else { return }
            async let home: Void? = clearingHome?.refresh()
            await self.synchronizeLibrary(full: true)
            _ = await home
        }
    }

    /// Bytes the account's cover cache holds on disk.
    var imageCacheBytes: Int { artwork?.diskBytes ?? 0 }

    /// What the "Add to playlist" sheet reads and writes.
    func playlistEditor(for session: UserSession) -> PlaylistEditor {
        .live(libraryClient(for: session))
    }

    /// What the album, artist and playlist screens read, for the signed-in account.
    func detailsProvider(for session: UserSession) -> DetailsProvider {
        .live(libraryClient(for: session))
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

    func switchAccount(to target: UserSession) async {
        guard auth.session != target, !isSigningOut else { return }
        isSigningOut = true
        defer { isSigningOut = false }
        #if os(iOS)
        chromecast.disconnect()
        #endif
        sleepTimer.cancel()
        remoteReceiver.stop()
        remoteReceiverSession = nil
        persister.flushNow()
        player.stop()
        await reporter.flush(timeout: .seconds(2))
        #if os(iOS) || os(macOS)
        await downloads.deactivate()
        #endif
        syncTask?.cancel(); syncTask = nil
        if let repository { await repository.deactivate() }
        repository = nil; repositorySession = nil; repositoryScope = nil
        librarySync.isSyncing = false; librarySync.lastSynced = nil; librarySync.error = nil
        home?.invalidate(); home = nil; homeSession = nil; homeScope = nil
        library?.invalidate(); library = nil; librarySession = nil; libraryScope = nil
        search?.invalidate(); search = nil; searchSession = nil; searchScope = nil
        lyrics?.invalidate(); lyrics = nil; lyricsSession = nil
        #if os(iOS)
        remoteSessionsController?.clear()
        remoteSessionsController = nil
        remoteSessionsSession = nil
        #endif
        artwork?.clear()
        artwork = nil
        artworkSession = nil
        libraryFilters.removeAll()
        notices.dismiss()
        auth.switchSession(to: target)
        sessionState.revision &+= 1
        #if os(iOS) || os(macOS)
        await downloads.activate(target, client: client)
        #endif
        let store = FilePlaybackStateStore.standard()
        if let saved = store.load(), saved.userID == AccountScope.key(target) {
            await player.restore(saved)
        }
        #if os(iOS)
        watchBridge.notifySessionChanged()
        widgetBridge.notifySessionChanged()
        #endif
    }

    func removeAccount(_ target: UserSession) async {
        if auth.session == target {
            await signOut()
        } else {
            await auth.removeSession(target)
        }
    }

    /// Signs out cleanly: playback stops and the server is told, and only then does the session (token) go away.
    func signOut() async { await endSession(expired: false) }

    private func endSession(expired: Bool) async {
        guard !isSigningOut else { return }
        isSigningOut = true
        #if os(iOS)
        if !expired { chromecast.disconnect() }
        #endif
        #if os(iOS) || os(macOS)
        await downloads.deactivate()
        #endif
        defer { isSigningOut = false }
        // An expired token is of no use to the server: end it at once, so the screens change without waiting for the rest.
        if expired { auth.expireSession() }
        syncTask?.cancel(); syncTask = nil
        if let repository { await repository.deactivate() }
        repository = nil; repositorySession = nil; repositoryScope = nil
        librarySync.isSyncing = false; librarySync.lastSynced = nil; librarySync.error = nil
        let endingSession = homeSession
        let endingLyricsSession = lyricsSession
        home?.invalidate()
        library?.invalidate()
        search?.invalidate()
        lyrics?.invalidate()
        sleepTimer.cancel()
        remoteReceiver.stop()
        remoteReceiverSession = nil
        #if os(iOS)
        remoteSessionsController?.clear()
        remoteSessionsController = nil
        remoteSessionsSession = nil
        #endif
        player.stop()
        #if os(iOS)
        watchBridge.notifySessionChanged()
        widgetBridge.notifySessionChanged()
        #endif
        notices.dismiss()
        await reporter.flush(timeout: .seconds(3))
        persister.flushNow()          // the queue is empty now, so this deletes the saved playback state
        artwork?.clear()
        artwork = nil
        artworkSession = nil
        if !expired { await auth.signOut() }
        if homeSession == endingSession {
            home = nil
            homeSession = nil
            homeScope = nil
        }
        if searchSession == endingSession {
            search = nil
            searchSession = nil
            searchScope = nil
        }
        if librarySession == endingSession {
            library = nil
            librarySession = nil
            libraryScope = nil
        }
        if lyricsSession == endingLyricsSession {
            lyrics = nil
            lyricsSession = nil
        }
        libraryFilters.removeAll()
        sessionState.revision &+= 1
        if let remaining = auth.session {
            #if os(iOS) || os(macOS)
            await downloads.activate(remaining, client: client)
            #endif
            #if os(iOS)
            watchBridge.notifySessionChanged()
            widgetBridge.notifySessionChanged()
            #endif
        }
    }

    /// A library reader for the signed-in user, or nil when signed out.
    func libraryClient() -> LibraryClient? {
        auth.session.map { libraryClient(for: $0) }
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
        #if os(iOS) || os(macOS)
        let downloads = DownloadManager(rejected: { AppEnvironment.shared.sessionWasRejected($0) },
                                        quality: { streaming.downloadQuality })
        #if os(iOS)
        downloads.allowsCellular = UserDefaults.standard.bool(forKey: "downloads.allowsCellular")
        #else
        downloads.allowsCellular = true
        #endif
        self.downloads = downloads
        #endif
        #if os(iOS)
        let castDriver = GoogleCastDriver()
        let chromecast = ChromecastService(driver: castDriver)
        self.chromecast = chromecast
        let routingBackend = RoutingPlaybackBackend(local: AVQueuePlayerBackend())
        self.routingBackend = routingBackend
        let backendForEngine: PlaybackBackend = routingBackend
        let localAudio: @MainActor (Track) -> URL? = { track in
            if chromecast.isConnected { return nil }
            guard let session = auth.session else { return nil }
            return downloads.localURL(for: track, session: session)
        }
        #elseif os(macOS)
        let backendForEngine: PlaybackBackend = AVQueuePlayerBackend()
        let localAudio: @MainActor (Track) -> URL? = { track in
            guard let session = auth.session else { return nil }
            return downloads.localURL(for: track, session: session)
        }
        #else
        let backendForEngine: PlaybackBackend = AVQueuePlayerBackend()
        let localAudio: @MainActor (Track) -> URL? = { _ in nil }
        #endif
        #if os(iOS) || os(tvOS)
        let audioSession: AudioSessionController? = AVAudioSessionController()
        #else
        let audioSession: AudioSessionController? = nil   // macOS has no audio session
        #endif
        let engine = PlayerEngine(
            backend: backendForEngine,
            session: audioSession,
            localURL: localAudio,
            streamInfoProvider: { track, local in
                let quality = streaming.quality(for: network.kind)
                #if os(iOS)
                let isCasting = chromecast.isConnected
                #else
                let isCasting = false
                #endif
                let transcodeCodec = (isCasting || streaming.equalizer.isEnabled) ? "MP3" : "AAC"
                return StreamInfo.baseline(track: track, localURL: local, quality: quality, transcodeCodec: transcodeCodec)
            }
        ) { track in
            guard let session = auth.session, network.isConnected else { return nil }
            let builder = StreamURLBuilder(session: session, deviceID: deviceID)
            let quality = streaming.quality(for: network.kind)
            #if os(iOS)
            if chromecast.isConnected {
                return builder.castURL(forTrack: track.id, quality: quality)
            }
            #endif
            return builder.url(for: track, quality: quality, preferProgressiveTranscode: streaming.equalizer.isEnabled)
        }
        player = engine
        streaming.onQualityChanged = { [engine, network] changedNetwork in
            guard changedNetwork == network.kind else { return }
            engine.reloadCurrentStreamForQualityChange()
        }
        engine.setReplayGainMode(streaming.replayGain)
        streaming.onReplayGainChanged = { [engine] mode in engine.setReplayGainMode(mode) }
        engine.setCrossfadeDuration(TimeInterval(streaming.crossfadeSeconds))
        engine.setEqualizerSettings(streaming.equalizer)
        streaming.onCrossfadeChanged = { [engine] seconds in engine.setCrossfadeDuration(TimeInterval(seconds)) }
        streaming.onEqualizerChanged = { [engine] eq in engine.setEqualizerSettings(eq) }
        sleepTimer = SleepTimer(engine: engine)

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
            playMethod: { [network, localAudio] track in
                if localAudio(track) != nil { return .directPlay }
                return StreamURLBuilder.playMethod(for: track, quality: streaming.quality(for: network.kind))
            },
            deliveryFailed: { [notices, auth, network] sender in
                guard let session = auth.session, network.isConnected,
                      let client = sender as? PlaybackReportClient, client.belongs(to: session) else { return }
                notices.show(id: "playback-report", message: "Couldn't update listening history. Playback can continue.")
            },
            sender: { [auth, client] in
                auth.session.map { PlaybackReportClient(session: $0, client: client, onUnauthorized: AppEnvironment.rejectionHandler,
                                                       isCurrent: { [auth] session in await auth.session == session }) }
            }
        )
        let playbackStore = FilePlaybackStateStore.standard()
        persister = PlaybackStatePersister(engine: player, store: playbackStore, userID: { [auth] in auth.session.map(AccountScope.key) })
        autoplay = AutoplayService(
            engine: player,
            isEnabled: { [streaming] in streaming.autoplay },
            canFetch: { [network, auth] in network.isConnected && auth.session != nil },
            fetchMix: { [auth, client, network] seed in
                guard let session = auth.session, network.isConnected else { return [] }
                let reader = LibraryClient(session: session, client: client, onUnauthorized: AppEnvironment.rejectionHandler)
                let tracks = try await reader.instantMix(itemID: seed.id, limit: 25)
                guard auth.session == session else { throw CancellationError() }
                return tracks
            }
        )
        remoteCommands = RemoteCommandService(engine: player) { track, wanted in
            _ = await AppEnvironment.shared.setFavorite(id: track.id, wanted: wanted)
        }

        #if os(iOS)
        watchBridge = WatchCompanionBridge(
            transport: SystemWatchSessionTransport(),
            player: player,
            chromecast: chromecast,
            isSignedIn: { auth.session != nil },
            isSigningOut: { AppEnvironment.shared.isSigningOut },
            toggleFavorite: { id, wanted in await AppEnvironment.shared.setFavorite(id: id, wanted: wanted) },
            playTrack: { track in
                guard let session = auth.session else { return }
                _ = try? await AppEnvironment.shared.play(.track(track), for: session)
            },
            playPlaylist: { playlist in
                guard let session = auth.session else { return }
                _ = try? await AppEnvironment.shared.play(.playlist(playlist), for: session)
            },
            loadBrowse: {
                guard let session = auth.session, !AppEnvironment.shared.isSigningOut else {
                    return ([], [], [])
                }
                let home = AppEnvironment.shared.homeModel(for: session)
                if home.snapshot == nil {
                    await home.refresh()
                }
                let snap = home.snapshot
                let recent = snap?.recentlyPlayed ?? []
                let favTracks: [Track] = (snap?.favorites ?? []).compactMap {
                    if case .track(let track) = $0 { return track }
                    return nil
                }
                let page = try? await AppEnvironment.shared.libraryClient(for: session)
                    .libraryPage(LibraryContent(kind: .playlists), startIndex: 0, limit: 12)
                let playlists: [Playlist] = (page?.items ?? []).compactMap {
                    if case .playlist(let playlist) = $0 { return playlist }
                    return nil
                }
                return (recent, favTracks, playlists)
            },
            loadArtworkData: { image in
                guard let session = auth.session else { return nil }
                return await ArtworkLoader(session: session, client: client).data(for: image, width: 240)
            }
        )
        widgetBridge = WidgetBridge(
            player: player,
            isSignedIn: { auth.session != nil },
            isSigningOut: { AppEnvironment.shared.isSigningOut },
            loadArtwork: { image in
                guard let session = auth.session else { return nil }
                return await ArtworkLoader(session: session, client: client).data(for: image, width: 480)
            }
        )
        castDriver.metadataProvider = { [weak self] in
            self?.currentCastMetadata()
        }
        chromecast.onConnected = { [weak self] _, remoteBackend in
            self?.handOffToCast(remoteBackend)
        }
        chromecast.onDisconnected = { [weak self] in
            self?.returnFromCast()
        }
        #endif

        // Bring back the last queue (paused) BEFORE the persister starts: it would otherwise see the empty queue and
        // delete the very state we are about to restore. A saved state of another user (or with nobody signed in)
        // is dropped, never restored.
        Task { @MainActor [auth, player, persister, playbackStore] in
            #if os(iOS) || os(macOS)
            if let session = auth.session { await downloads.activate(session, client: client) }
            else { await downloads.deactivate() }
            #endif
            if let saved = playbackStore.load() {
                if let userID = auth.session.map(AccountScope.key), saved.userID == userID {
                    await player.restore(saved)
                } else {
                    playbackStore.clear()
                }
            }
            persister.start()
        }
    }

    #if os(iOS)
    private func currentCastMetadata() -> CastTrackMetadata? {
        guard let track = player.currentTrack else { return nil }
        let artworkURL: URL? = if let session = auth.session, let image = track.image {
            ImageURLBuilder(serverURL: session.serverURL).url(for: image, width: 600)
        } else {
            nil
        }
        return CastTrackMetadata(
            title: track.title,
            artist: track.artistName,
            album: track.album?.name,
            artworkURL: artworkURL,
            duration: track.duration
        )
    }

    private func handOffToCast(_ remoteBackend: any PlaybackBackend) {
        guard let session = auth.session, network.isConnected, let current = player.currentTrack else {
            routingBackend.activateRemote(remoteBackend, currentURL: nil, nextURL: nil, position: 0, shouldPlay: false)
            return
        }
        let builder = StreamURLBuilder(session: session, deviceID: client.deviceId)
        let quality = streaming.quality(for: network.kind)
        let currentURL = builder.castURL(forTrack: current.id, quality: quality)
        let nextIndex = player.queueState.indexAfterCurrent(automatic: true)
        let nextURL = nextIndex.flatMap { index in
            player.queueItems.indices.contains(index)
                ? builder.castURL(forTrack: player.queueItems[index].track.id, quality: quality)
                : nil
        }
        routingBackend.activateRemote(
            remoteBackend,
            currentURL: currentURL,
            nextURL: nextURL,
            position: player.elapsed,
            shouldPlay: player.isPlaying
        )
        player.refreshStreamInfo()
    }

    private func returnFromCast() {
        let position = player.elapsed
        let current = player.currentTrack
        let nextIndex = player.queueState.indexAfterCurrent(automatic: true)
        let nextTrack = nextIndex.flatMap { player.queueItems.indices.contains($0) ? player.queueItems[$0].track : nil }
        player.pause()
        let resumeURL = current.flatMap { localOrStreamURL(for: $0) }
        let nextURL = nextTrack.flatMap { localOrStreamURL(for: $0) }
        routingBackend.deactivateRemote(resumeURL: resumeURL, nextURL: nextURL, position: position)
        player.refreshStreamInfo()
    }

    private func localOrStreamURL(for track: Track) -> URL? {
        guard let session = auth.session else { return nil }
        if let local = downloads.localURL(for: track, session: session) {
            return local
        }
        guard network.isConnected else { return nil }
        return StreamURLBuilder(session: session, deviceID: client.deviceId)
            .url(forTrack: track.id, quality: streaming.quality(for: network.kind))
    }
    #endif
}
