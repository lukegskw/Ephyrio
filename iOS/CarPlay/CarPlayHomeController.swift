import CarPlay
import JellyCore
import Observation
import UIKit

/// Binds one connected display to the account's shared Home model. Disconnecting releases presentation work only.
@MainActor
final class CarPlayHomeController {
    typealias Play = @MainActor (PlaybackRequest, UserSession, @escaping @MainActor () -> Bool) async throws -> Bool

    private let offlineTracks: @MainActor () -> [Track]?
    private var offlinePage = 0
    private let template: CPListTemplate
    private let session: @MainActor () -> UserSession?
    private let sessionExpired: @MainActor () -> Bool
    private let model: @MainActor (UserSession) -> HomeModel
    private let artwork: @MainActor (UserSession, ImageRef, Int) async -> UIImage?
    private let play: Play
    private let playbackError: @MainActor (String) -> Void
    private let nowPlaying: @MainActor () -> Void
    private let maximumSections: Int
    private let maximumRows: Int
    private let maximumImages: Int
    private let imageWidth: Int
    private var active = false
    private var generation = 0
    private var renderGeneration = 0
    private var observedSession: UserSession?
    private var home: HomeModel?
    private var refreshTask: Task<Void, Never>?
    private var playTask: Task<Void, Never>?
    private(set) var artworkTasks: [Task<Void, Never>] = []

    init(template: CPListTemplate, scale: CGFloat = 1,
         maximumSections: Int = CPListTemplate.maximumSectionCount,
         maximumRows: Int = CPListTemplate.maximumItemCount,
         maximumImages: Int = Int(CPMaximumNumberOfGridImages),
         session: @escaping @MainActor () -> UserSession?,
         model: @escaping @MainActor (UserSession) -> HomeModel,
         artwork: @escaping @MainActor (UserSession, ImageRef, Int) async -> UIImage?,
         play: @escaping Play, playbackError: @escaping @MainActor (String) -> Void = { _ in },
         nowPlaying: @escaping @MainActor () -> Void = {},
         sessionExpired: @escaping @MainActor () -> Bool = { false },
         offlineTracks: @escaping @MainActor () -> [Track]? = { nil }) {
        self.offlineTracks = offlineTracks
        self.sessionExpired = sessionExpired
        self.template = template
        self.session = session
        self.model = model
        self.artwork = artwork
        self.play = play
        self.playbackError = playbackError
        self.nowPlaying = nowPlaying
        self.maximumSections = min(maximumSections, CPListTemplate.maximumSectionCount)
        self.maximumRows = min(maximumRows, CPListTemplate.maximumItemCount)
        self.maximumImages = min(maximumImages, Int(CPMaximumNumberOfGridImages))
        let size: CGSize
        if #available(iOS 26.0, *) { size = CPListImageRowItemCardElement.maximumImageSize }
        else { size = CPListImageRowItem.maximumImageSize }
        imageWidth = min(1_600, max(1, Int(ceil(size.width * max(scale, 1)))))
    }

    static func live(template: CPListTemplate, interfaceController: CPInterfaceController,
                     nowPlaying: @escaping @MainActor () -> Void = {}) -> CarPlayHomeController {
        let environment = AppEnvironment.shared
        return Self(template: template, scale: interfaceController.carTraitCollection.displayScale,
                    session: { environment.auth.session },
                    model: { environment.homeModel(for: $0) },
                    artwork: { session, image, width in
                        await environment.artworkStore(for: session).uiImage(for: image, width: width)
                    }, play: { request, session, isCurrent in
                        try await environment.play(request, for: session, isCurrent: isCurrent)
                    }, playbackError: { [weak interfaceController] message in
                        let action = CPAlertAction(title: L10n.text("OK"), style: .default) { @Sendable [weak interfaceController] _ in
                            Task { @MainActor in interfaceController?.dismissTemplate(animated: true, completion: nil) }
                        }
                        interfaceController?.presentTemplate(CPAlertTemplate(titleVariants: [message], actions: [action]),
                                                             animated: true, completion: nil)
                    }, nowPlaying: nowPlaying,
                    sessionExpired: { environment.auth.sessionExpired },
                    offlineTracks: { environment.network.isConnected ? nil : environment.downloads.readyTracks })
    }

    func start() {
        guard !active else { return }
        active = true
        observeSession(force: true)
    }

    func stop() {
        active = false
        generation += 1
        cancelPresentationWork()
        home = nil
        observedSession = nil
        template.updateSections([])
        template.trailingNavigationBarButtons = []
    }

    private func cancelPresentationWork() {
        refreshTask?.cancel()
        refreshTask = nil
        playTask?.cancel()
        playTask = nil
        artworkTasks.forEach { $0.cancel() }
        artworkTasks.removeAll()
    }

    private func observeSession(force: Bool = false) {
        guard active else { return }
        let lifetime = generation
        let current = withObservationTracking { session() } onChange: { @Sendable [weak self] in
            Task { @MainActor in
                guard let self, self.active, self.generation == lifetime else { return }
                self.observeSession()
            }
        }
        guard force || current != observedSession else { return }
        generation += 1
        // Register against the new lifetime as well. The previous registration is harmless and will expire.
        observedSession = current
        cancelPresentationWork()
        home = current.map(model)
        observeHome()
        observeSession()
        if let home { refreshTask = Task { await home.loadIfNeeded() } }
    }

    private func observeHome() {
        guard active else { return }
        let lifetime = generation
        withObservationTracking {
            render(snapshot: home?.snapshot, refreshing: home?.isRefreshing ?? false,
                   failures: home?.failedSections ?? [])
        } onChange: { @Sendable [weak self] in
            Task { @MainActor in
                guard let self, self.active, self.generation == lifetime else { return }
                self.observeHome()
            }
        }
    }

    func refresh() {
        guard active, let home else { return }
        refreshTask?.cancel()
        refreshTask = Task { await home.refresh() }
    }

    private func render(snapshot: HomeSnapshot?, refreshing: Bool, failures: Set<HomeSection>) {
        renderGeneration += 1
        artworkTasks.forEach { $0.cancel() }
        artworkTasks.removeAll()
        guard let session = observedSession else {
            template.updateSections([])
            template.emptyViewTitleVariants = [sessionExpired() ? L10n.text("Your sign-in expired") : L10n.text("Sign in to Ephyrio")]
            template.emptyViewSubtitleVariants = [sessionExpired() ? L10n.text("Open Ephyrio on your iPhone to sign in again.") : L10n.text("Open Ephyrio on your iPhone to connect your server.")]
            template.trailingNavigationBarButtons = []
            if #available(iOS 18.4, *) { template.showsSpinnerWhileEmpty = false }
            return
        }
        if let tracks = offlineTracks() { renderOffline(tracks, session: session); return }
        offlinePage = 0
        let failed = !failures.isDisjoint(with: Set(HomeSection.allCases))
        let loading = refreshing || (snapshot == nil && !failed)
        template.emptyViewTitleVariants = [loading ? L10n.text("Loading Home…") : failed ? L10n.text("Couldn't load Home") : L10n.text("Your music will appear here")]
        template.emptyViewSubtitleVariants = [failed ? L10n.text("Check your connection and choose Retry.") :
            loading ? "" : L10n.text("Play music or add favorites in Jellyfin to fill your Home.")]
        if #available(iOS 18.4, *) { template.showsSpinnerWhileEmpty = loading }
        let button = CPBarButton(title: failed ? L10n.text("Retry") : L10n.text("Refresh")) { @Sendable [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        button.isEnabled = !loading
        template.trailingNavigationBarButtons = [button]
        let shelves = CarPlayHomeShelf.project(snapshot ?? HomeSnapshot(), maximumSections: maximumSections,
                                              maximumRows: maximumRows, maximumImages: maximumImages)
        template.updateSections(shelves.map { shelf in
            CPListSection(items: [makeRow(shelf, session: session)])
        })
    }

    private func renderOffline(_ tracks: [Track], session: UserSession) {
        let budget = max(1, min(maximumRows, CPListTemplate.maximumItemCount, 12))
        let pageSize = max(1, budget - 2)
        offlinePage = min(offlinePage, max(0, (tracks.count - 1) / pageSize))
        let start = offlinePage * pageSize
        var rows: [CPListItem] = []
        let lifetime = generation
        func pageRow(_ title: String, delta: Int) -> CPListItem {
            let row = CPListItem(text: title, detailText: nil)
            row.handler = { @Sendable [weak self] _, completion in
                let done = CarPlaySelectionCompletion(completion)
                Task { @MainActor in
                    defer { done.finish() }
                    guard let self, self.isCurrent(session, lifetime: lifetime) else { return }
                    self.offlinePage += delta; self.observeHome()
                }
            }
            return row
        }
        if start > 0 { rows.append(pageRow(L10n.text("Previous page"), delta: -1)) }
        for index in start..<min(start + pageSize, tracks.count) {
            let track = tracks[index]
            let row = CPListItem(text: track.title, detailText: track.artistName)
            row.handler = { @Sendable [weak self] _, completion in
                let done = CarPlaySelectionCompletion(completion)
                Task { @MainActor in
                    defer { done.finish() }
                    guard let self, self.isCurrent(session, lifetime: lifetime) else { return }
                    do {
                        let played = try await self.play(.tracks(tracks, startingAt: index, shuffled: false), session) { [weak self] in
                            self?.isCurrent(session, lifetime: lifetime) == true && !Task.isCancelled
                        }
                        guard self.isCurrent(session, lifetime: lifetime) else { return }
                        if played { self.nowPlaying() }
                    } catch is CancellationError {} catch { self.playbackError(L10n.text("Couldn't play downloaded music.")) }
                }
            }
            rows.append(row)
        }
        if start + pageSize < tracks.count { rows.append(pageRow(L10n.text("Next page"), delta: 1)) }
        template.trailingNavigationBarButtons = []
        template.emptyViewTitleVariants = [L10n.text("You're offline")]
        template.emptyViewSubtitleVariants = [L10n.text("Download music on your iPhone to listen here without a connection.")]
        if #available(iOS 18.4, *) { template.showsSpinnerWhileEmpty = false }
        template.updateSections(rows.isEmpty ? [] : [CPListSection(items: Array(rows.prefix(budget)), header: L10n.text("Downloaded music"), sectionIndexTitle: nil)])
    }

    private func makeRow(_ shelf: CarPlayHomeShelf, session: UserSession) -> CPListImageRowItem {
        let title: String
        switch shelf.kind {
        case .recentlyPlayed: title = L10n.text("Recently Played")
        case .recentlyAdded: title = L10n.text("Recently Added")
        case .favorites: title = L10n.text("Favorites")
        case .artists: title = L10n.text("Your Artists")
        case .mixes: title = L10n.text("Made for You")
        case .randomAlbums: title = L10n.text("Explore Your Albums")
        }
        let placeholder = Self.placeholder()
        let row: CPListImageRowItem
        if #available(iOS 26.0, *) {
            row = CPListImageRowItem(text: title, cardElements: shelf.items.map { item in
                let elementTitle: String
                let elementSubtitle: String?
                if case .mix(let artist) = item {
                    elementTitle = L10n.text("\(artist.name) Mix")
                    elementSubtitle = L10n.text("\(artist.name) & similar")
                } else {
                    elementTitle = item.title
                    elementSubtitle = nil
                }
                return CPListImageRowItemCardElement(image: placeholder, showsImageFullHeight: false,
                                                     title: elementTitle, subtitle: elementSubtitle, tintColor: nil)
            }, allowsMultipleLines: false)
        } else {
            row = CPListImageRowItem(text: title, images: shelf.items.map { _ in placeholder },
                                    imageTitles: shelf.items.map { item in
                                        if case .mix(let artist) = item { return L10n.text("\(artist.name) Mix") }
                                        return item.title
                                    })
        }
        let lifetime = generation
        let entries = shelf.items
        row.listImageRowHandler = { @Sendable [weak self] _, index, completion in
            let completion = CarPlaySelectionCompletion(completion)
            Task { @MainActor in
                guard let self, self.isCurrent(session, lifetime: lifetime), entries.indices.contains(index) else {
                    completion.finish()
                    return
                }
                self.playTask?.cancel()
                let play = self.play
                self.playTask = Task { [weak self] in
                    defer { completion.finish() }
                    do {
                        let played = try await play(entries[index].request, session) { [weak self] in
                            self?.isCurrent(session, lifetime: lifetime) == true && !Task.isCancelled
                        }
                        guard let self, self.isCurrent(session, lifetime: lifetime), !Task.isCancelled else { return }
                        if played { self.nowPlaying() } else { self.playbackError(L10n.text("No songs available for this selection.")) }
                    } catch is CancellationError {
                        // A newer selection, account change or disconnected display owns the player now.
                    } catch {
                        guard let self, self.isCurrent(session, lifetime: lifetime), !Task.isCancelled else { return }
                        self.playbackError(L10n.text("Couldn't play this selection. Check your connection and try again."))
                    }
                }
            }
        }
        let revision = renderGeneration
        for (index, entry) in entries.enumerated() {
            guard let image = entry.image else { continue }
            artworkTasks.append(Task { [weak self, artwork, imageWidth, weak row] in
                guard let cover = await artwork(session, image, imageWidth), !Task.isCancelled,
                      let self, isCurrent(session, lifetime: lifetime), renderGeneration == revision, let row else { return }
                if #available(iOS 26.0, *) {
                    let elements = row.elements
                    elements[index].image = cover
                    row.elements = elements
                } else {
                    var images = row.gridImages
                    images[index] = cover
                    row.update(images)
                }
            })
        }
        return row
    }

    private func isCurrent(_ expected: UserSession, lifetime: Int) -> Bool {
        active && generation == lifetime && observedSession == expected && session() == expected
    }

    private static func placeholder() -> UIImage {
        let size = CGSize(width: 128, height: 128)
        return UIGraphicsImageRenderer(size: size).image { context in
            UIColor(white: 0.18, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIImage(systemName: "music.note", withConfiguration: UIImage.SymbolConfiguration(pointSize: 48))?
                .withTintColor(.white, renderingMode: .alwaysOriginal).draw(in: CGRect(x: 40, y: 32, width: 48, height: 64))
        }
    }
}
