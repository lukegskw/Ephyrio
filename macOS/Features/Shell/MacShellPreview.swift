#if DEBUG
import SwiftUI
import AppKit
import JellyCore

/// A separate local graph: never authenticates, opens streams or sends playback reports.
@MainActor private final class MacPreviewData {
    static let shared = MacPreviewData()
    let player: PlayerEngine
    let context: MacLibraryContext
    private init() {
        player = PlayerEngine(backend: MacSilentBackend()) { URL(string: "https://audio.invalid/\($0.id)") }
        let args = ProcessInfo.processInfo.arguments
        if !args.contains("--empty-queue") {
            player.play(ComponentPreviewData.tracks, startingAt: args.contains("--long-title") ? 2 : 0)
            player.pause()
        }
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
        context = MacLibraryContext(player: engine, home: home, library: library, search: search,
            details: DetailsProvider(albumTracks: { _ in songs }, artistContent: { _ in ArtistContent(topTracks: songs, albums: albums) },
                                     playlistTracks: { _ in songs }),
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
            lyrics: Self.makePreviewLyrics())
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
    }
}

#Preview("Mac shell") { MacShellPreview().frame(width: 1100, height: 720) }
#endif
