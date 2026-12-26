#if DEBUG
import SwiftUI
import AppKit
import JellyCore

/// A separate local graph: never authenticates, opens streams or sends playback reports.
@MainActor private final class MacPreviewData {
    static let shared = MacPreviewData()
    let player: PlayerEngine
    let context: MacLibraryContext
    let downloads: DownloadManager
    let streaming: StreamingSettingsModel
    private init() {
        let backend = MacSilentBackend()
        player = PlayerEngine(backend: backend) { URL(string: "https://audio.invalid/\($0.id)") }
        let args = ProcessInfo.processInfo.arguments
        if !args.contains("--empty-queue") {
            player.play(ComponentPreviewData.tracks, startingAt: args.contains("--long-title") ? 2 : 0)
            if StoreCaptureMode.isActive {
                backend.onEvent?(.timeChanged(elapsed: 94, duration: 222))
                backend.onEvent?(.streamMetricsChanged(StreamMetrics(codec: "FLAC", bitrateKbps: 2_304, sampleRateHz: 96_000, bitDepth: 24)))
            }
            player.pause()
        }
        let streaming = StreamingSettingsModel(store: InMemoryStreamingSettings())
        if StoreCaptureMode.isActive {
            streaming.setCrossfadeSeconds(6)
            streaming.setEqualizer(EqualizerSettings(isEnabled: true, preset: .bassBoost, preampDB: -1))
        }
        let downloads = DownloadManager(
            store: DownloadFileStore(root: FileManager.default.temporaryDirectory.appendingPathComponent("mac-download-preview-" + UUID().uuidString)),
            transport: MacPreviewDownloadTransport(), validate: { _ in true }, quality: { streaming.downloadQuality })
        self.streaming = streaming
        self.downloads = downloads
        let albums = ComponentPreviewData.albums
        let artists = ComponentPreviewData.artists
        let songs = ComponentPreviewData.tracks
        let playlistStore = MacPreviewPlaylists([Playlist(id: "coast", name: "Coastal evenings", trackCount: songs.count)])
        let catalog = (0..<12_000).map { index in
            Track(id: "catalog-\(index)", title: String(format: "Song %05d", index),
                  artistName: artists[index % artists.count].name,
                  album: EntityRef(id: albums[index % albums.count].id, name: albums[index % albums.count].title),
                  duration: Double(120 + index % 240), isFavorite: index.isMultiple(of: 5))
        }
        let home = HomeModel(store: MacPreviewHomeStore()) {
            HomeLoadResult(snapshot: HomeSnapshot(recentlyPlayed: songs, recentlyAdded: albums,
                favorites: [.track(songs[1]), .album(albums[0])], artists: artists, mixes: [artists[0]], randomAlbums: albums))
        }
        let library = LibraryModel(loadPage: { content, start, limit in
            var items: [LibraryEntry]
            switch content.kind {
            case .albums: items = albums.map(LibraryEntry.album)
            case .artists: items = artists.map(LibraryEntry.artist)
            case .tracks: items = catalog.map(LibraryEntry.track)
            case .playlists: items = playlistStore.all().map(LibraryEntry.playlist)
            case .genres: items = [LibraryEntry.genre(Genre(id: "ambient", name: "Ambient"))]
            }
            if content.favoritesOnly { items = items.filter(\.isFavorite) }
            items.sort { left, right in
                let order: Bool
                switch content.sort.field {
                case .artist: order = (left.track?.artistName ?? "") == (right.track?.artistName ?? "") ? left.title < right.title : (left.track?.artistName ?? "") < (right.track?.artistName ?? "")
                case .album: order = (left.track?.album?.name ?? "") == (right.track?.album?.name ?? "") ? left.title < right.title : (left.track?.album?.name ?? "") < (right.track?.album?.name ?? "")
                case .duration: order = (left.track?.duration ?? 0) == (right.track?.duration ?? 0) ? left.title < right.title : (left.track?.duration ?? 0) < (right.track?.duration ?? 0)
                case .favorite: order = left.isFavorite == right.isFavorite ? left.title < right.title : !left.isFavorite
                default: order = left.title < right.title
                }
                return order
            }
            if content.sort.descending { items.reverse() }
            return LibraryPage(items: Array(items.dropFirst(start).prefix(limit)), startIndex: start, totalCount: items.count)
        }, loadOffset: { _, _ in 0 })
        let search = SearchModel(store: InMemoryRecentSearches(["Nova", "Glass"])) { query in
            SearchResults(tracks: songs.filter { $0.title.localizedCaseInsensitiveContains(query) || $0.artistName.localizedCaseInsensitiveContains(query) },
                albums: albums.filter { $0.title.localizedCaseInsensitiveContains(query) },
                artists: artists.filter { $0.name.localizedCaseInsensitiveContains(query) }, playlists: playlistStore.all())
        }
        if StoreCaptureMode.isActive && StoreCaptureMode.scene == "search" { search.setQuery("Nova"); search.submit() }
        let engine = player
        let sleepTimer = SleepTimer(engine: engine)
        let details = DetailsProvider(albumTracks: { _ in songs }, artistContent: { _ in ArtistContent(topTracks: songs, albums: albums) },
                                      playlistTracks: { _ in songs })
        context = MacLibraryContext(player: engine, sleepTimer: sleepTimer, home: home, library: library, search: search,
            details: details,
            play: { request in
                let selected: [Track]
                var index: Int? = 0
                var shuffle = false
                switch request {
                case .track(let song): selected = [song]
                case .tracks(let values, let start, let shuffled): selected = values; index = start; shuffle = shuffled
                case .libraryTrack(let list, let start): selected = try await list.items(from: start, count: 100).compactMap(\.track)
                case .librarySelection(let list, let indices, let shuffled): selected = try await list.items(at: indices).compactMap(\.track); shuffle = shuffled; index = shuffled ? nil : 0
                case .playNext(let values): engine.playNext(values); return !values.isEmpty
                case .addToQueue(let values): engine.addToQueue(values); return !values.isEmpty
                case .enqueue(_, let next): next ? engine.playNext(songs) : engine.addToQueue(songs); return true
                case .shuffledCollection: selected = songs; shuffle = true; index = nil
                default: selected = songs
                }
                try Task.checkCancellation()
                guard !selected.isEmpty else { return false }
                engine.play(selected, startingAt: index, shuffled: shuffle)
                return true
            }, favorite: { id, wanted in engine.setFavorite(wanted, forTrackID: id); return true },
            accountScope: "preview", restoresWindow: args.contains("--restore-mac-state"),
            playlists: PlaylistEditor(
                playlists: { playlistStore.all() },
                add: { _, _ in },
                create: { name, tracks in Playlist(id: UUID().uuidString, name: name, trackCount: tracks.count) },
                remove: { playlist, entryIDs in playlistStore.remove(playlist, entryIDs: entryIDs) },
                move: { playlist, entryID, index in playlistStore.move(playlist, entryID: entryID, toIndex: index) },
                rename: { playlist, name in playlistStore.rename(playlist, to: name) },
                delete: { playlist in playlistStore.delete(playlist) }),
            lyrics: Self.makePreviewLyrics(),
            downloads: downloads, streaming: streaming,
            download: { source in
                let tracks: [Track]
                let collection: DownloadCollection?
                switch source {
                case .tracks(let values): tracks = values; collection = nil
                case .album(let album):
                    tracks = try await details.albumTracks(album)
                    collection = DownloadCollection(source: .album(album), tracks: tracks)
                case .playlist(let playlist):
                    tracks = try await details.playlistTracks(playlist)
                    collection = DownloadCollection(source: .playlist(playlist), tracks: tracks)
                case .artist(let artist):
                    tracks = try await details.artistContent(artist).topTracks
                    collection = DownloadCollection(source: .artist(artist), tracks: tracks)
                }
                downloads.enqueue(tracks, collection: collection)
            })
    }

    private static var session: UserSession {
        try! JSONDecoder().decode(UserSession.self, from: Data("{\"serverURL\":\"https://preview.invalid\",\"serverID\":\"preview\",\"userID\":\"fixture\",\"userName\":\"Preview\",\"accessToken\":\"fictional\"}".utf8))
    }

    func activateDownloads() async {
        await downloads.activate(Self.session, client: ClientInfo(deviceName: "Preview", deviceId: "fixture", version: "1"))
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

private final class MacPreviewPlaylists: @unchecked Sendable {
    private let lock = NSLock()
    private var playlists: [Playlist]
    init(_ playlists: [Playlist]) { self.playlists = playlists }
    func all() -> [Playlist] { lock.withLock { playlists } }
    func remove(_ playlist: Playlist, entryIDs: [String]) {
        lock.withLock {
            guard let index = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
            let old = playlists[index]
            playlists[index] = Playlist(id: old.id, name: old.name, trackCount: max((old.trackCount ?? 0) - entryIDs.count, 0),
                                        duration: old.duration, isFavorite: old.isFavorite, image: old.image)
        }
    }
    func move(_ playlist: Playlist, entryID: String, toIndex: Int) {}
    func rename(_ playlist: Playlist, to name: String) {
        lock.withLock {
            guard let index = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
            let old = playlists[index]
            playlists[index] = Playlist(id: old.id, name: name, trackCount: old.trackCount,
                                        duration: old.duration, isFavorite: old.isFavorite, image: old.image)
        }
    }
    func delete(_ playlist: Playlist) {
        lock.withLock { playlists.removeAll { $0.id == playlist.id } }
    }
}

private final class MacPreviewDownloadTransport: DownloadTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var event: (@Sendable (DownloadEvent) -> Void)?

    func setEvents(_ callback: @escaping @Sendable (DownloadEvent) -> Void) { lock.withLock { event = callback } }
    func start(_ request: URLRequest, attempt: UUID) {
        let callback = lock.withLock { event }
        callback?(.progress(attempt, received: 50, expected: 100))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
            try Data([1, 2, 3]).write(to: file)
            callback?(.staged(attempt, file, bytes: 3))
        } catch { callback?(.failed(attempt, unauthorized: false)) }
    }
    func cancel(_ attempt: UUID) {}
    func resume(_ attempt: UUID) {}
    func tasks() async -> [DownloadTaskInfo] { [] }
}

private struct MacPreviewHomeStore: HomeSnapshotStore {
    func load() -> HomeSnapshot? { nil }
    func save(_ snapshot: HomeSnapshot) {}
    func clear() {}
}

@MainActor private final class MacSilentBackend: PlaybackBackend {
    var onEvent: (@MainActor (PlaybackEvent) -> Void)?
    var volume: Float = 1
    func load(current: URL, next: URL?, autoplay: Bool) {}
    func setNext(_ url: URL?) {}
    func play() {}
    func pause() {}
    func seek(to seconds: TimeInterval) async {}
    func stop() {}
}

struct MacShellPreview: View {
    @State private var data = MacPreviewData.shared
    var body: some View {
        MacAppShell(context: data.context)
            .environment(\.artworkStore, ComponentPreviewData.artwork)
            .ephyrioTheme()
            .background(MacPreviewWindowProbe().frame(width: 0, height: 0))
            .task { await data.activateDownloads() }
    }
}

/// A minimum-size fixture survives macOS window restoration; optional diagnostics contain geometry only.
private struct MacPreviewWindowProbe: NSViewRepresentable {
    func makeNSView(context: Context) -> ProbeView { ProbeView() }
    func updateNSView(_ view: ProbeView, context: Context) {}
    final class ProbeView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            Task { @MainActor [weak self] in
                guard let window = self?.window else { return }
                let arguments = ProcessInfo.processInfo.arguments
                if StoreCaptureMode.isActive {
                    var frame = window.frame
                    frame.size = NSSize(width: 1280, height: 800)
                    window.setFrame(frame, display: true)
                    window.makeKeyAndOrderFront(nil)
                    NSApplication.shared.activate()
                    if let outIndex = arguments.firstIndex(of: "--store-output"), arguments.indices.contains(outIndex + 1) {
                        let outArg = arguments[outIndex + 1]
                        try? await Task.sleep(for: .milliseconds(1600))
                        if let png = Self.captureWindowPNG(window) {
                            if outArg == "-" {
                                let line = "EPHYRIO_PNG_B64:" + png.base64EncodedString() + "\n"
                                FileHandle.standardOutput.write(Data(line.utf8))
                                try? FileHandle.standardOutput.synchronize()
                            } else {
                                let outURL = URL(fileURLWithPath: outArg)
                                try? FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                                try? png.write(to: outURL)
                            }
                        }
                        exit(0)
                    }
                } else if arguments.contains("--minimum-window") {
                    var frame = window.frame
                    frame.size = window.minSize
                    window.setFrame(frame, display: true)
                }
                if arguments.contains("--window-diagnostics") {
                    StartupTrace.log("Mac fixture window frame \(window.frame), minimum \(window.minSize)")
                }
            }
        }

        private static func flattenVisualEffects(in view: NSView) {
            if let vev = view as? NSVisualEffectView {
                vev.state = .inactive
                vev.wantsLayer = true
                vev.layer?.backgroundColor = CGColor(red: 0.086, green: 0.102, blue: 0.094, alpha: 1.0)
                if let sublayers = vev.layer?.sublayers {
                    for sub in sublayers where String(describing: type(of: sub)).contains("Backdrop") || String(describing: type(of: sub)).contains("Material") {
                        sub.isHidden = true
                    }
                }
            }
            for child in view.subviews {
                flattenVisualEffects(in: child)
            }
        }

        private static func captureWindowPNG(_ window: NSWindow) -> Data? {
            guard let rootView = window.contentView?.superview ?? window.contentView else { return nil }
            let size = rootView.bounds.size
            let width = max(Int(size.width.rounded()), 1)
            let height = max(Int(size.height.rounded()), 1)
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(
                data: nil, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }

            // Fill with the app's graphite ink background and flatten WindowServer-only backdrop layers so the
            // native sidebar items remain crisp in offscreen renders.
            ctx.setFillColor(red: 0.051, green: 0.063, blue: 0.055, alpha: 1.0)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

            flattenVisualEffects(in: rootView)
            rootView.layoutSubtreeIfNeeded()
            if let baseRep = rootView.bitmapImageRepForCachingDisplay(in: rootView.bounds) {
                rootView.cacheDisplay(in: rootView.bounds, to: baseRep)
                if let cg = baseRep.cgImage {
                    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
                }
            }

            if let sheet = window.attachedSheet,
               let sheetView = sheet.contentView?.superview ?? sheet.contentView {
                sheetView.layoutSubtreeIfNeeded()
                ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 0.42)
                ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
                let ox = sheet.frame.origin.x - window.frame.origin.x
                let oy = sheet.frame.origin.y - window.frame.origin.y
                ctx.saveGState()
                ctx.translateBy(x: ox, y: oy)
                if let sheetLayer = sheetView.layer {
                    sheetLayer.render(in: ctx)
                } else if let sheetRep = sheetView.bitmapImageRepForCachingDisplay(in: sheetView.bounds),
                          let cg = sheetRep.cgImage {
                    ctx.draw(cg, in: CGRect(origin: .zero, size: sheet.frame.size))
                }
                ctx.restoreGState()
            }

            guard let cgImage = ctx.makeImage() else { return nil }
            let bitmap = NSBitmapImageRep(cgImage: cgImage)
            return bitmap.representation(using: .png, properties: [:])
        }
    }
}

#Preview("Mac shell") { MacShellPreview().frame(width: 1100, height: 720) }
#endif
