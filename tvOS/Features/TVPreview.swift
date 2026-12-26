#if DEBUG
import SwiftUI
import Observation
import JellyCore

/// Local, silent fixtures. This branch never creates AppEnvironment, signs in or sends reports to a server.
@MainActor @Observable final class TVPreviewData {
    var signedIn = true
    let player: PlayerEngine
    let sleepTimer: SleepTimer
    let home: HomeModel
    let library: LibraryModel
    let search: SearchModel
    let details: DetailsProvider
    let lyrics: LyricsModel
    let streaming = StreamingSettingsModel(store: InMemoryStreamingSettings())
    private let tracks: [Track]

    init() {
        let tracks = ComponentPreviewData.tracks
        self.tracks = tracks
        let albums = ComponentPreviewData.albums
        let artists = ComponentPreviewData.artists
        let playlists = [Playlist(id: "evening", name: "Evening mix", trackCount: tracks.count)]
        let feed = HomeSnapshot(recentlyPlayed: tracks, recentlyAdded: albums, favorites: [.track(tracks[1])],
                                artists: artists, mixes: [artists[0]], randomAlbums: albums)
        home = HomeModel(store: TVPreviewStore(snapshot: feed)) { HomeLoadResult(snapshot: feed) }
        let albumEntries = albums.map(LibraryEntry.album) + (StoreCaptureMode.isActive ? 4..<4 : 4..<1200).map {
            .album(Album(id: "large-\($0)", title: String(format: "Album %04d", $0), artistName: "Fixture artist"))
        }
        library = LibraryModel(pageSize: 20, loadPage: { content, start, limit in
            let entries: [LibraryEntry]
            switch content.kind {
            case .albums: entries = albumEntries
            case .artists: entries = artists.map(LibraryEntry.artist)
            case .tracks: entries = tracks.map(LibraryEntry.track)
            case .playlists: entries = playlists.map(LibraryEntry.playlist)
            case .genres: entries = [.genre(Genre(id: "ambient", name: "Ambient"))]
            }
            let filtered = content.favoritesOnly ? entries.filter {
                switch $0 { case .track(let t): t.isFavorite; case .album(let a): a.isFavorite; case .artist(let a): a.isFavorite; default: false }
            } : entries
            return LibraryPage(items: Array(filtered.dropFirst(start).prefix(limit)), startIndex: start, totalCount: filtered.count)
        }, loadOffset: { _, _ in 0 })
        details = DetailsProvider(albumTracks: { _ in tracks }, artistContent: { _ in ArtistContent(topTracks: tracks, albums: albums) },
                                  playlistTracks: { _ in tracks })
        let recentStore = ProcessInfo.processInfo.arguments.contains("--tv-recents")
            ? InMemoryRecentSearches(["Nova", "Glass Tides"])
            : InMemoryRecentSearches()
        search = SearchModel(store: recentStore) { term in
            if term == "offline" { throw URLError(.notConnectedToInternet) }
            if term == "empty" { return SearchResults() }
            return SearchResults(tracks: tracks, albums: albums, artists: artists, playlists: playlists)
        }
        if StoreCaptureMode.isActive && StoreCaptureMode.scene == "search" { search.setQuery("Nova"); search.submit() }
        if StoreCaptureMode.isActive {
            streaming.setCrossfadeSeconds(6)
            streaming.setEqualizer(EqualizerSettings(isEnabled: true, preset: .bassBoost, preampDB: -1))
        }
        let backend = TVSilentBackend()
        let engine = PlayerEngine(backend: backend) { URL(string: "https://audio.invalid/\($0.id)") }
        player = engine
        sleepTimer = SleepTimer(engine: engine)
        lyrics = Self.makePreviewLyrics()
        if !ProcessInfo.processInfo.arguments.contains("--tv-empty-queue") {
            player.play(tracks)
            if StoreCaptureMode.isActive {
                backend.onEvent?(.timeChanged(elapsed: 94, duration: 222))
                backend.onEvent?(.streamMetricsChanged(StreamMetrics(codec: "FLAC", bitrateKbps: 2_304, sampleRateHz: 96_000, bitDepth: 24)))
            }
            player.pause()
        }
        if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "--tv-query"),
           ProcessInfo.processInfo.arguments.indices.contains(index + 1) {
            search.setQuery(ProcessInfo.processInfo.arguments[index + 1])
            search.submit()
        }
    }

    var context: TVContext {
        TVContext(player: player, sleepTimer: sleepTimer, home: home, library: library, search: search, details: details, streaming: streaming,
                  userName: "TV Preview", serverName: "Local fixture", play: { [weak self] request in
            guard let self, self.signedIn, !Task.isCancelled else { throw CancellationError() }
            switch request {
            case .track(let track): self.player.play([track])
            case .tracks(let tracks, let index, let shuffled): self.player.play(tracks, startingAt: index, shuffled: shuffled)
            case .librarySelection(let list, let indices, let shuffled):
                let songs = try await list.items(at: indices).compactMap(\.track)
                self.player.play(songs, startingAt: shuffled ? nil : 0, shuffled: shuffled)
            case .libraryTrack(let list, let index):
                let songs = try await list.items(from: index, count: 100).compactMap(\.track)
                guard self.signedIn, !Task.isCancelled else { throw CancellationError() }
                self.player.play(songs)
            default: self.player.play(self.tracks)
            }
            return self.player.currentTrack != nil
        }, favorite: { [weak self] id, wanted in self?.player.setFavorite(wanted, forTrackID: id); return true },
                  clearCaches: { [home, lyrics] in lyrics.clearCache(); await home.clearAndReload() }, signOut: { [weak self] in
            self?.player.stop(); self?.lyrics.invalidate(); self?.home.invalidate(); self?.library.invalidate(); self?.search.invalidate(); self?.signedIn = false
        }, librarySync: LibrarySyncStatus(), synchronize: {}, lyrics: lyrics)
    }

    private static func makePreviewLyrics() -> LyricsModel {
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

private struct TVPreviewStore: HomeSnapshotStore {
    let snapshot: HomeSnapshot
    func load() -> HomeSnapshot? { snapshot }
    func save(_ snapshot: HomeSnapshot) {}
    func clear() {}
}

@MainActor private final class TVSilentBackend: PlaybackBackend {
    var volume: Float = 1
    var onEvent: (@MainActor (PlaybackEvent) -> Void)?
    func load(current: URL, next: URL?, autoplay: Bool) {}
    func setNext(_ url: URL?) {}
    func play() {}
    func pause() {}
    func seek(to seconds: TimeInterval) async {}
    func stop() {}
}

struct TVPreviewView: View {
    @State private var data = TVPreviewData()
    @State private var onboardingAuth: AuthService?
    private var showsOnboarding: Bool {
        ProcessInfo.processInfo.arguments.contains("--tv-onboarding")
    }
    private var initialTab: TVTab {
        let args = ProcessInfo.processInfo.arguments
        if StoreCaptureMode.isActive {
            switch StoreCaptureMode.scene {
            case "player", "queue", "equalizer": return .nowPlaying
            case "search": return .search
            case "library": return .library
            default: return .home
            }
        }
        guard let index = args.firstIndex(of: "--tv-tab"), args.indices.contains(index + 1) else { return .home }
        return TVTab(rawValue: args[index + 1]) ?? .home
    }
    var body: some View {
        Group {
            if showsOnboarding {
                let auth = onboardingAuth ?? Self.makeOnboardingAuth()
                OnboardingView(auth: auth, addressStore: TVPreviewAddressStore(),
                               discovery: ServerDiscovery(session: Self.onboardingSession))
                    .onAppear { onboardingAuth = auth }
            } else if data.signedIn {
                TVAppShell(context: data.context, initialTab: initialTab)
                    .environment(\.artworkStore, ComponentPreviewData.artwork)
            } else { Text(L10n.text("Signed out")).font(.largeTitle).accessibilityIdentifier("tv.signedOut") }
        }.ephyrioTheme()
    }

    private static let onboardingSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TVPreviewAuthProtocol.self]
        return URLSession(configuration: config)
    }()

    private static func makeOnboardingAuth() -> AuthService {
        AuthService(store: TVPreviewSecretStore(),
                    client: ClientInfo(deviceName: "Apple TV", deviceId: "tv-preview", version: "1.0"),
                    urlSession: onboardingSession)
    }
}

private final class TVPreviewSecretStore: SecretStore, @unchecked Sendable {
    func data(for key: String) throws -> Data? { nil }
    func set(_ data: Data, for key: String) throws {}
    func remove(_ key: String) throws {}
}

private final class TVPreviewAddressStore: ServerAddressStore, @unchecked Sendable {
    private var address: String? = "http://demo.local:8096"
    func lastServerAddress() -> String? { address }
    func saveLastServerAddress(_ address: String) { self.address = address }
}

private final class TVPreviewAuthProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        let body: String
        switch url.path {
        case "/System/Info/Public":
            body = #"{"ServerName":"Demo Server","Version":"10.10.0","Id":"demo-id"}"#
        case "/QuickConnect/Enabled":
            body = "true"
        case "/QuickConnect/Initiate":
            body = #"{"Authenticated":false,"Code":"480476","Secret":"preview-secret"}"#
        case "/QuickConnect/Connect":
            body = #"{"Authenticated":false}"#
        default:
            body = "{}"
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
#endif
