#if DEBUG
import SwiftUI
import JellyCore

/// Local, silent fixtures for previews and opt-in UI tests. Never signs in or creates AppEnvironment.
struct ShellPreview: View {
    @State private var player: PlayerEngine
    @State private var sleepTimer: SleepTimer
    @State private var lyrics: LyricsModel
    @State private var chromecast: ChromecastService
    @State private var autoplay: AutoplayService?
    @State private var home: HomeModel
    @State private var library: LibraryModel
    @State private var search: SearchModel
    @State private var remoteSessions: RemoteSessionController
    @State private var editor = PlaylistPreviewData.editor()
    @State private var streaming: StreamingSettingsModel
    @State private var cacheBytes = 38_000_000
    @State private var signedOut = false
    @State private var downloads = DownloadManager(
        store: DownloadFileStore(root: FileManager.default.temporaryDirectory.appendingPathComponent("download-preview-" + UUID().uuidString)),
        transport: PreviewDownloadTransport(finishes: ProcessInfo.processInfo.arguments.contains("--downloads-ready")), validate: { _ in true })
    private static var session: UserSession {
        try! JSONDecoder().decode(UserSession.self, from: Data("{\"serverURL\":\"https://preview.invalid\",\"serverID\":\"preview\",\"userID\":\"fixture\",\"userName\":\"Preview\",\"accessToken\":\"fictional\"}".utf8))
    }

    init(queued: Bool) {
        let streaming = StreamingSettingsModel(store: InMemoryStreamingSettings())
        if StoreCaptureMode.isActive {
            streaming.setCrossfadeSeconds(6)
            streaming.setEqualizer(EqualizerSettings(isEnabled: true, preset: .bassBoost, preampDB: -1))
        }
        let player = Self.player(queued: queued)
        _streaming = State(initialValue: streaming)
        _player = State(initialValue: player)
        _sleepTimer = State(initialValue: SleepTimer(engine: player))
        _lyrics = State(initialValue: Self.previewLyrics())
        let chromecast = ChromecastService(driver: PreviewChromecastDriver())
        chromecast.startDiscovery()
        _chromecast = State(initialValue: chromecast)
        if ProcessInfo.processInfo.arguments.contains("--autoplay-fixture") {
            _autoplay = State(initialValue: AutoplayService(engine: player, isEnabled: { streaming.autoplay }) { seed in
                ComponentPreviewData.tracks.filter { $0.id != seed.id }
            })
        } else {
            _autoplay = State(initialValue: nil)
        }
        _home = State(initialValue: HomePreviewData.model())
        _library = State(initialValue: LibraryPreviewData.model())
        _search = State(initialValue: SearchPreviewData.model())
        _remoteSessions = State(initialValue: Self.remoteSessionsStub())
    }

    /// The launch animation is off in the preview shell (UI tests would wait for it) unless a test asks for it.
    private static var showsLaunchAnimation: Bool { ProcessInfo.processInfo.arguments.contains("--show-launch-animation") }

    var body: some View {
        content.launchAnimation(enabled: Self.showsLaunchAnimation)
            .environment(\.dynamicTypeSize, ProcessInfo.processInfo.arguments.contains("--accessibility-large-text") ? .accessibility5 : .large)
            .task {
                await downloads.activate(Self.session, client: ClientInfo(deviceName: "Preview", deviceId: "fixture", version: "1"))
                if ProcessInfo.processInfo.arguments.contains("--downloads-ready") { downloads.enqueue(ComponentPreviewData.tracks) }
            }
    }

    @ViewBuilder
    private var content: some View {
        if signedOut {
            Text(L10n.text("Signed out")).ephyrioTheme()
        } else {
            AppShell(player: player, sleepTimer: sleepTimer, lyrics: lyrics, chromecast: chromecast, isOnline: true, remoteSessions: remoteSessions, home: home, library: library, search: search, details: DetailPreviewData.provider, editor: editor,
                     settings: SettingsContext(streaming: streaming, userName: "lucas", serverAddress: "https://jellyfin.example",
                                               appVersion: "1.0 (1)", cacheBytes: { cacheBytes },
                                               clearCaches: { cacheBytes = 0; lyrics.clearCache(); await home.clearAndReload() }, clearRecentSearches: {}),
                     favorite: { id, wanted in player.setFavorite(wanted, forTrackID: id); return true }, play: { request in
                switch request {
                case .track(let track): player.play([track])
                case .album(let album): player.play(try await DetailPreviewData.provider.albumTracks(album))
                case .playlist(let playlist): player.play(try await DetailPreviewData.provider.playlistTracks(playlist))
                case .artist(let artist): player.play(try await DetailPreviewData.provider.artistContent(artist).topTracks)
                case .artistMix(let artist):
                    // Like the real one: the artist's own song first, interleaved with similar tracks.
                    let own = try await DetailPreviewData.provider.artistContent(artist).topTracks
                    player.play(PlaybackRequest.blendArtistMix(own: own, mix: [ComponentPreviewData.tracks[1], ComponentPreviewData.tracks[0]]))
                case .artistRadio(_, let first): player.play([first, ComponentPreviewData.tracks[1]])
                case .tracks(let songs, let index, let shuffled):
                    player.play(songs, startingAt: shuffled ? nil : index, shuffled: shuffled)
                case .playNext(let songs): player.playNext(songs)
                case .addToQueue(let songs): player.addToQueue(songs)
                case .enqueue(let source, _), .shuffledCollection(let source):
                    let provider = DetailPreviewData.provider
                    let songs: [Track]
                    switch source {
                    case .tracks(let tracks): songs = tracks
                    case .album(let album): songs = try await provider.albumTracks(album)
                    case .playlist(let playlist): songs = try await provider.playlistTracks(playlist)
                    case .artist(let artist): songs = try await provider.artistContent(artist).topTracks
                    }
                    if case .shuffledCollection = request { player.play(songs, shuffled: true) }
                    else if case .enqueue(_, let next) = request {
                        if next { player.playNext(songs) } else { player.addToQueue(songs) }
                    }
                case .librarySelection(let list, let indices, let shuffled):
                    let songs = try await list.items(at: indices).compactMap(\.track)
                    player.play(songs, startingAt: shuffled ? nil : 0, shuffled: shuffled)
                case .libraryTrack(let list, let index):
                    let tracks = try await list.items(from: index, count: 100).compactMap(\.track)
                    player.play(tracks)
                }
                return true
            }, signOut: {
                player.stop()
                chromecast.disconnect()
                lyrics.invalidate()
                home.clear()
                library.invalidate()
                search.invalidate()
                await downloads.deactivate()
                signedOut = true
            }, downloads: downloads, download: { source in
                let tracks: [Track]
                let collection: DownloadCollection?
                switch source {
                case .tracks(let songs): tracks = songs; collection = nil
                case .album(let album): tracks = try await DetailPreviewData.provider.albumTracks(album); collection = DownloadCollection(source: .album(album), tracks: tracks)
                case .playlist(let playlist): tracks = try await DetailPreviewData.provider.playlistTracks(playlist); collection = DownloadCollection(source: .playlist(playlist), tracks: tracks)
                case .artist(let artist):
                    tracks = try await DetailPreviewData.provider.artistContent(artist).topTracks
                    collection = DownloadCollection(source: .artist(artist), tracks: tracks)
                }
                downloads.enqueue(tracks, collection: collection)
            })
            .environment(\.artworkStore, ComponentPreviewData.artwork)
        }
    }

    static func player(queued: Bool) -> PlayerEngine {
        let backend = PreviewPlaybackBackend()
        let player = PlayerEngine(backend: backend) { _ in URL(string: "https://preview.invalid/audio") }
        if queued {
            player.play(ComponentPreviewData.tracks)
            backend.onEvent?(.timeChanged(elapsed: 94, duration: 222))
            if StoreCaptureMode.isActive {
                backend.onEvent?(.streamMetricsChanged(StreamMetrics(codec: "FLAC", bitrateKbps: 2_304, sampleRateHz: 96_000, bitDepth: 24)))
                player.pause()
            }
        }
        return player
    }

    static func remoteSessionsStub() -> RemoteSessionController {
        let session = RemoteSession(
            id: "preview-living-room",
            deviceID: "preview-apple-tv",
            deviceName: "Living Room Apple TV",
            clientName: "Ephyrio",
            userName: "lucas",
            supportsMediaControl: true
        )
        return RemoteSessionController(
            fetchSessions: { [session] in [session] },
            sendPlay: { _, _, _, _, _ in },
            sendPlaystate: { _, _, _ in }
        )
    }

    static func previewLyrics() -> LyricsModel {
        LyricsModel { trackID in
            switch trackID {
            case "low-tide":
                return TrackLyrics(lines: [
                    LyricsLine(id: 0, startTime: 12, text: "Salt on the pier as the evening slows"),
                    LyricsLine(id: 1, startTime: 34, text: "Harbor lights flicker in tidal rows"),
                    LyricsLine(id: 2, startTime: 60, text: "Drift past the buoys where the currents bend"),
                    LyricsLine(id: 3, startTime: 88, text: "Hold onto the echo before it ends"),
                    LyricsLine(id: 4, startTime: 112, text: "Low tide draws a quiet line in sand"),
                    LyricsLine(id: 5, startTime: 135, text: "Moonlight settles on an open hand"),
                    LyricsLine(id: 6, startTime: 158, text: "Stay till the morning turns the silver blue"),
                    LyricsLine(id: 7, startTime: 178, text: "Every wave carries what we used to know"),
                    LyricsLine(id: 8, startTime: 195, text: "Out beyond the breakwater, soft and slow"),
                ])
            case "glass-tides":
                return TrackLyrics(lines: [
                    LyricsLine(id: 0, text: "Glass tides rise beneath the northern sky"),
                    LyricsLine(id: 1, text: "Reflections shimmer as the boats drift by"),
                    LyricsLine(id: 2, text: "No clock can measure how the waters gleam"),
                    LyricsLine(id: 3, text: "Stillness lingers like an autumn dream"),
                ])
            default:
                return nil
            }
        }
    }
}

@MainActor
private final class PreviewPlaybackBackend: PlaybackBackend {
    var volume: Float = 1
    var onEvent: (@MainActor (PlaybackEvent) -> Void)?
    func load(current: URL, next: URL?, autoplay: Bool) {}
    func setNext(_ url: URL?) {}
    func play() {}
    func pause() {}
    func seek(to seconds: TimeInterval) async {}
    func stop() {}
}

@MainActor
private final class PreviewChromecastDriver: ChromecastDriver {
    var onDevicesChanged: (@MainActor ([CastDevice]) -> Void)?
    var onSessionConnected: (@MainActor (CastDevice, any PlaybackBackend) -> Void)?
    var onSessionDisconnected: (@MainActor (String?) -> Void)?
    var onVolumeChanged: (@MainActor (Double) -> Void)?

    private let previewDevices = [
        CastDevice(id: "cast-living", name: "Living Room Speaker", modelName: "Nest Audio"),
        CastDevice(id: "cast-bedroom", name: "Bedroom TV", modelName: "Chromecast"),
    ]

    func startDiscovery() {
        onDevicesChanged?(previewDevices)
    }

    func connect(deviceID: String) {
        guard let device = previewDevices.first(where: { $0.id == deviceID }) else { return }
        onSessionConnected?(device, PreviewPlaybackBackend())
    }

    func disconnect() {
        onSessionDisconnected?(nil)
    }

    func setVolume(_ volume: Double) {
        onVolumeChanged?(volume)
    }
}
#endif
