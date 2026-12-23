import SwiftUI
import JellyCore

/// Account-scoped services; previews supply the same interface without authentication or audio.
@MainActor
struct MacLibraryContext {
    let player: PlayerEngine
    var sleepTimer: SleepTimer
    let home: HomeModel
    let library: LibraryModel
    let search: SearchModel
    var details: DetailsProvider
    let play: @MainActor (PlaybackRequest) async throws -> Bool
    let favorite: @MainActor (String, Bool) async -> Bool
    var accountScope = "fixture"
    var isCurrent: @MainActor () -> Bool = { true }
    var transferStore = MacMusicTransferStore.shared
    var restoresWindow = false
    var playlists = PlaylistEditor(playlists: { [] }, add: { _, _ in }, create: { name, tracks in
        Playlist(id: UUID().uuidString, name: name, trackCount: tracks.count)
    }, remove: { _, _ in throw LibraryError.invalidResponse },
       move: { _, _, _ in throw LibraryError.invalidResponse },
       rename: { _, _ in throw LibraryError.invalidResponse },
       delete: { _ in throw LibraryError.invalidResponse })
    var lyrics: LyricsModel = LyricsModel { _ in nil }
    var downloads: DownloadManager? = nil
    var streaming: StreamingSettingsModel? = nil
    var download: (@MainActor (EnqueueSource) async throws -> Void)? = nil

    static func live(_ session: UserSession) -> Self {
        let env = AppEnvironment.shared
        return Self(player: env.player, sleepTimer: env.sleepTimer, home: env.homeModel(for: session), library: env.libraryModel(for: session),
                    search: env.searchModel(for: session), details: env.detailsProvider(for: session),
                    play: { try await env.play($0, for: session) },
                    favorite: { id, wanted in
                        guard env.auth.session == session else { return false }
                        return await env.setFavorite(id: id, wanted: wanted)
                    }, accountScope: session.serverID + "/" + session.userID,
                    isCurrent: { env.auth.session == session && !env.isSigningOut },
                    restoresWindow: true,
                    playlists: env.playlistEditor(for: session),
                    lyrics: env.lyricsModel(for: session),
                    downloads: env.downloads,
                    streaming: env.streaming,
                    download: { try await env.download($0, for: session) })
    }
}

enum MacRoute: Hashable {
    case item(LibraryEntry)
    case library(LibraryContent, title: String)
}

@MainActor @Observable
final class MacWorkspace {
    let context: MacLibraryContext
    var selection: MacDestination? = .home
    var path: [MacRoute] = []
    var error: String?
    var isLoadingPlayback = false
    var showsQueue = false { didSet { if showsQueue { showsLyrics = false } } }
    var showsLyrics = false { didSet { if showsLyrics { showsQueue = false } } }
    var showsInspector: Bool { showsQueue || showsLyrics }
    var showsExpanded = false
    var isEditingText = false
    var searchFocusRequest = 0
    var sorts: [LibraryKind: LibrarySort] = [:]
    var selectedMusic: MacTrackSelection?
    var selectedItem: LibraryEntry?
    var selectedQueueID: UUID?
    var playlistSelection: MacTrackSelection?
    var renamingPlaylist: Playlist?
    var deletingPlaylist: Playlist?
    var renamePlaylistDraft = ""
    var notice: String?
    var playlistRevision = 0
    @ObservationIgnored var edits: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored var bringWindowToFront: () -> Void = {}
    let favorites = FavoriteStore()
    @ObservationIgnored private var playTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    init(context: MacLibraryContext) { self.context = context }
    var player: PlayerEngine { context.player }
    var lyrics: LyricsModel { context.lyrics }

    func seekToLyricLine(_ line: LyricsLine) {
        guard let start = line.startTime else { return }
        Task { await player.seek(to: start) }
    }

    func focusSearch() {
        path = []
        selection = .search
        searchFocusRequest &+= 1
    }

    @discardableResult func handleSpace(modifiers: EventModifiers) -> Bool {
        guard modifiers.isEmpty, !isEditingText, player.currentTrack != nil else { return false }
        MacPlaybackAction.playPause.perform(on: player)
        return true
    }

    func open(_ item: LibraryEntry, rememberSearch: Bool = false) {
        if rememberSearch { context.search.rememberCurrentQuery() }
        if case .track(let track) = item { start(.track(track)) }
        else { path.append(.item(item)) }
    }

    func start(_ request: PlaybackRequest) {
        generation += 1
        let revision = generation
        playTask?.cancel()
        isLoadingPlayback = true
        playTask = Task { [weak self, context] in
            do {
                let played = try await context.play(request)
                guard let self, self.generation == revision, !Task.isCancelled else { return }
                if !played { self.error = L10n.text("This selection has no playable songs.") }
            } catch is CancellationError {} catch {
                guard let self, self.generation == revision, !Task.isCancelled else { return }
                self.error = L10n.text("Couldn't load this music. Check your connection and try again.")
            }
            if let self, self.generation == revision { self.isLoadingPlayback = false }
        }
    }

    func cancelPlaybackRequest() {
        generation += 1
        playTask?.cancel()
        playTask = nil
        isLoadingPlayback = false
        edits.values.forEach { $0.cancel() }; edits = [:]
    }

    func toggleFavorite(_ item: LibraryEntry) {
        guard item.canFavorite else { return }
        let wanted = !favorites.isFavorite(item.entityID, fallback: item.isFavorite)
        Task {
            if await context.favorite(item.entityID, wanted) {
                guard context.isCurrent() else { return }
                favorites.record(item.entityID, isFavorite: wanted)
                switch item {
                case .track(let track): context.home.recordFavorite(.track(track), isFavorite: wanted)
                case .album(let album): context.home.recordFavorite(.album(album), isFavorite: wanted)
                case .artist(let artist): context.home.recordFavorite(.artist(artist), isFavorite: wanted)
                default: break
                }
            }
            else { error = L10n.text("Couldn't change this favorite. Try again.") }
        }
    }
}

extension LibraryEntry {
    var title: String {
        switch self {
        case .track(let v): v.title
        case .album(let v): v.title
        case .artist(let v): v.name
        case .playlist(let v): v.name
        case .genre(let v): v.name
        }
    }
    @MainActor var subtitle: String {
        switch self {
        case .track(let v): v.artistName
        case .album(let v): v.artistName
        case .artist(let v): v.albumCount.map { L10n.text("\($0) albums") } ?? L10n.text("Artist")
        case .playlist(let v): v.trackCount.map { L10n.text("\($0) songs") } ?? L10n.text("Playlist")
        case .genre: L10n.text("Genre")
        }
    }
    var image: ImageRef? {
        switch self {
        case .track(let v): v.image
        case .album(let v): v.image
        case .artist(let v): v.image
        case .playlist(let v): v.image
        case .genre(let v): v.image
        }
    }
    var entityID: String {
        switch self {
        case .track(let v): v.id
        case .album(let v): v.id
        case .artist(let v): v.id
        case .playlist(let v): v.id
        case .genre(let v): v.id
        }
    }
    var isFavorite: Bool {
        switch self {
        case .track(let v): v.isFavorite
        case .album(let v): v.isFavorite
        case .artist(let v): v.isFavorite
        case .playlist(let v): v.isFavorite
        case .genre: false
        }
    }
    var canFavorite: Bool { if case .genre = self { false } else { true } }
    var source: EnqueueSource? {
        switch self {
        case .track(let v): .tracks([v])
        case .album(let v): .album(v)
        case .artist(let v): .artist(v)
        case .playlist(let v): .playlist(v)
        case .genre: nil
        }
    }
}

struct MacMusicMenu: View {
    let item: LibraryEntry
    let workspace: MacWorkspace
    var selection: MacTrackSelection? = nil
    var body: some View {
        if let source = item.source {
            let music = selection ?? .collection(source)
            Button(L10n.text("Play"), systemImage: "play.fill") { workspace.playSelection(music) }
            Button(L10n.text("Shuffle"), systemImage: "shuffle") { workspace.playSelection(music, shuffled: true) }
            Button(L10n.text("Play Next"), systemImage: "text.line.first.and.arrowtriangle.forward") { workspace.enqueueSelection(music, next: true) }
            Button(L10n.text("Add to Queue"), systemImage: "text.badge.plus") { workspace.enqueueSelection(music, next: false) }
            Button(L10n.text("Add to Playlist…"), systemImage: "text.badge.plus") { workspace.playlistSelection = music }
            if workspace.context.download != nil {
                let state: CollectionDownloadState = {
                    guard let downloads = workspace.context.downloads else { return .notDownloaded }
                    switch source {
                    case .tracks(let tracks): return downloads.collectionDownloadState(for: tracks)
                    case .album(let album): return downloads.collectionDownloadState(collectionID: "album-" + album.id)
                    case .playlist(let playlist): return downloads.collectionDownloadState(collectionID: "playlist-" + playlist.id)
                    case .artist(let artist): return downloads.collectionDownloadState(collectionID: "artist-" + artist.id)
                    }
                }()
                switch state {
                case .downloaded:
                    Button(L10n.text("Downloaded"), systemImage: "checkmark.circle.fill") {}.disabled(true)
                case .downloading(let completed, let total):
                    Button(L10n.text("Downloading (\(completed)/\(total))"), systemImage: "arrow.down.circle") {}.disabled(true)
                case .partial, .notDownloaded:
                    Button(L10n.text("Download"), systemImage: "arrow.down.circle") { workspace.downloadSelection(source) }
                }
            }
        }
        if item.canFavorite {
            Button(workspace.favorites.isFavorite(item.entityID, fallback: item.isFavorite) ? L10n.text("Unfavorite") : L10n.text("Favorite"),
                   systemImage: "heart") { workspace.toggleFavorite(item) }
        }
        if case .playlist(let playlist) = item {
            Divider()
            Button(L10n.text("Rename Playlist…"), systemImage: "pencil") { workspace.beginRenaming(playlist) }
            Button(L10n.text("Delete Playlist…"), systemImage: "trash", role: .destructive) { workspace.beginDeleting(playlist) }
        }
        if case .track(let track) = item {
            if let album = track.albumForNavigation {
                Button(L10n.text("Go to Album")) { workspace.open(.album(album)) }
            }
            ForEach(track.artistsForNavigation) { artist in
                Button(L10n.text("Go to \(artist.name)")) { workspace.open(.artist(artist)) }
            }
        } else {
            Button(L10n.text("Open")) { workspace.open(item) }
        }
    }
}

extension PlaybackRequest {
    static func enqueuePlay(_ source: EnqueueSource) -> Self {
        switch source {
        case .tracks(let tracks): .tracks(tracks, startingAt: 0, shuffled: false)
        case .album(let album): .album(album)
        case .playlist(let playlist): .playlist(playlist)
        case .artist(let artist): .artist(artist)
        }
    }
}
