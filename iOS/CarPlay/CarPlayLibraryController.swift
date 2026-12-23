import CarPlay
import JellyCore
import Observation
import UIKit

/// Library or Playlists on one connected display: a category root (Artists and Albums), or a paged list root,
/// and the lists pushed from it (an artist, album or playlist). Every list is read one page at a time (`CarPlayLibrary`), shows "Previous page" and "Next page" rows
/// when it does not fit, and loads its covers afterwards. Disconnecting releases presentation work only: it never touches
/// the player.
@MainActor
final class CarPlayLibraryController {
    typealias Play = CarPlayHomeController.Play
    typealias PageButtonFactory = @MainActor (String, @escaping @MainActor () -> Void) -> CPBarButton

    /// One pushed list: its template and the work that fills it. A new request for the same list replaces the old one.
    @MainActor private final class Presenter {
        var list: CarPlayList
        let template: CPListTemplate
        let session: UserSession
        let lifetime: Int
        var revision = 0
        var page = 0
        var task: Task<Void, Never>?
        var artworkTasks: [Task<Void, Never>] = []

        init(list: CarPlayList, session: UserSession, lifetime: Int, template: CPListTemplate? = nil) {
            self.list = list
            self.session = session
            self.lifetime = lifetime
            self.template = template ?? CPListTemplate(title: list.localizedTitle, sections: [])
        }

        func cancel() {
            task?.cancel()
            task = nil
            artworkTasks.forEach { $0.cancel() }
            artworkTasks.removeAll()
        }
    }

    private let root: CPListTemplate
    private let rootList: CarPlayList?
    private let session: @MainActor () -> UserSession?
    private let sessionExpired: @MainActor () -> Bool
    private let makeLibrary: @MainActor (UserSession) -> CarPlayLibrary
    private let artwork: @MainActor (UserSession, ImageRef, Int) async -> UIImage?
    private let play: Play
    private let push: @MainActor (CPTemplate) -> Void
    private let popToRoot: @MainActor () -> Void
    private let playbackError: @MainActor (String) -> Void
    private let nowPlaying: @MainActor () -> Void
    private let maximumItemsOverride: Int?
    private let maximumItemsProvider: @MainActor () -> Int
    private let makePageButton: PageButtonFactory
    private var maximumItems: Int {
        let current = maximumItemsProvider()
        // A conservative presentation budget while driving, even if the vehicle's reported
        // maximum does not change. This is our page size, not a universal CarPlay limit.
        return max(1, min(maximumItemsOverride ?? current, current, listsLimited ? 12 : Int.max))
    }
    private var observedMaximumItems: Int?
    private var listsLimited = false
    private let imageWidth: Int
    private var active = false
    private var generation = 0
    private var observedSession: UserSession?
    private var presenters: [Presenter] = []
    private var playTask: Task<Void, Never>?
    /// For tests: the lists pushed so far, in order.
    private(set) var pushedTemplates: [CPListTemplate] = []

    init(template: CPListTemplate, rootList: CarPlayList? = nil, scale: CGFloat = 1,
         maximumItems: Int? = nil,
         maximumItemsProvider: @escaping @MainActor () -> Int = { CPListTemplate.maximumItemCount },
         makePageButton: @escaping PageButtonFactory = { title, action in
             CPBarButton(title: title) { @Sendable _ in Task { @MainActor in action() } }
         },
         session: @escaping @MainActor () -> UserSession?,
         library: @escaping @MainActor (UserSession) -> CarPlayLibrary,
         artwork: @escaping @MainActor (UserSession, ImageRef, Int) async -> UIImage?,
         play: @escaping Play,
         push: @escaping @MainActor (CPTemplate) -> Void = { _ in },
         popToRoot: @escaping @MainActor () -> Void = {},
         playbackError: @escaping @MainActor (String) -> Void = { _ in },
         nowPlaying: @escaping @MainActor () -> Void = {},
         sessionExpired: @escaping @MainActor () -> Bool = { false }) {
        self.sessionExpired = sessionExpired
        root = template
        self.rootList = rootList
        self.session = session
        makeLibrary = library
        self.artwork = artwork
        self.play = play
        self.push = push
        self.popToRoot = popToRoot
        self.playbackError = playbackError
        self.nowPlaying = nowPlaying
        maximumItemsOverride = maximumItems
        self.maximumItemsProvider = maximumItemsProvider
        self.makePageButton = makePageButton
        imageWidth = min(1_600, max(1, Int(ceil(CPListItem.maximumImageSize.width * max(scale, 1)))))
    }

    static func live(template: CPListTemplate, rootList: CarPlayList? = nil, interfaceController: CPInterfaceController,
                     nowPlaying: @escaping @MainActor () -> Void = {}) -> CarPlayLibraryController {
        let environment = AppEnvironment.shared
        return Self(template: template, rootList: rootList, scale: interfaceController.carTraitCollection.displayScale,
                    session: { environment.auth.session },
                    library: { CarPlayLibrary.live(environment.libraryClient(for: $0)) },
                    artwork: { session, image, width in
                        await environment.artworkStore(for: session).uiImage(for: image, width: width)
                    }, play: { request, session, isCurrent in
                        try await environment.play(request, for: session, isCurrent: isCurrent)
                    }, push: { [weak interfaceController] template in
                        interfaceController?.pushTemplate(template, animated: true, completion: nil)
                    }, popToRoot: { [weak interfaceController] in
                        interfaceController?.popToRootTemplate(animated: false, completion: nil)
                    }, playbackError: { [weak interfaceController] message in
                        let action = CPAlertAction(title: L10n.text("OK"), style: .default) { @Sendable [weak interfaceController] _ in
                            Task { @MainActor in interfaceController?.dismissTemplate(animated: true, completion: nil) }
                        }
                        interfaceController?.presentTemplate(CPAlertTemplate(titleVariants: [message], actions: [action]),
                                                             animated: true, completion: nil)
                    }, nowPlaying: nowPlaying,
                    sessionExpired: { environment.auth.sessionExpired })
    }

    // MARK: Lifetime

    func start() {
        guard !active else { return }
        active = true
        observedMaximumItems = maximumItems
        observeSession(force: true)
    }

    /// The vehicle may change list capacity after connection. Re-page without cancelling playback.
    func updateVehicleLimits(_ limits: CPLimitableUserInterface) {
        guard active else { return }
        let restricted = limits.contains(.lists)
        let wasLimited = listsLimited
        listsLimited = restricted
        let capacity = maximumItems
        guard capacity != observedMaximumItems || restricted != wasLimited else { return }
        observedMaximumItems = capacity
        CarPlayTemplates.configureAssistant(on: root, signedIn: observedSession != nil)
        for presenter in presenters {
            guard isCurrent(presenter.session, lifetime: presenter.lifetime) else { continue }
            // Page numbers have a different meaning at a different capacity; start at the first page.
            show(presenter, page: 0)
        }
    }

    func stop() {
        active = false
        generation += 1
        cancelAll()
        observedSession = nil
        root.updateSections([])
        root.assistantCellConfiguration = nil
    }

    private func cancelAll() {
        playTask?.cancel()
        playTask = nil
        presenters.forEach {
            $0.cancel()
            $0.template.updateSections([])
            $0.template.trailingNavigationBarButtons = []
        }
        presenters.removeAll()
    }

    /// Follows the signed-in account: a new or ended account empties the lists that were pushed and returns to the root.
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
        let hadPushed = presenters.contains { $0.template !== root }
        generation += 1
        cancelAll()
        observedSession = current
        if hadPushed { popToRoot() }
        renderRoot()
        observeSession()
    }

    private func isCurrent(_ expected: UserSession, lifetime: Int) -> Bool {
        active && generation == lifetime && observedSession == expected && session() == expected
    }

    // MARK: Root

    private func renderRoot() {
        guard let session = observedSession else {
            root.assistantCellConfiguration = nil
            root.updateSections([])
            root.emptyViewTitleVariants = [sessionExpired() ? L10n.text("Your sign-in expired") : L10n.text("Sign in to Ephyrio")]
            root.emptyViewSubtitleVariants = [sessionExpired() ? L10n.text("Open Ephyrio on your iPhone to sign in again.") : L10n.text("Open Ephyrio on your iPhone to connect your server.")]
            return
        }
        CarPlayTemplates.configureAssistant(on: root, signedIn: true)
        let lifetime = generation
        if let rootList {
            let presenter = Presenter(list: rootList, session: session, lifetime: lifetime, template: root)
            presenters.append(presenter)
            show(presenter, page: 0)
            return
        }
        let entries: [(CarPlayList, String)] = [(.artists, "music.mic"), (.albums, "square.stack.fill"),
                                                   (.index(.artists), "list.bullet"), (.index(.albums), "list.bullet")]
        let items = entries.map { list, symbol in
            let item = CPListItem(text: list.localizedTitle, detailText: nil, image: CarPlayArtwork.placeholder(symbol: symbol),
                                  accessoryImage: nil, accessoryType: .disclosureIndicator)
            item.handler = { @Sendable [weak self] _, completion in
                let completion = CarPlaySelectionCompletion(completion)
                Task { @MainActor in
                    self?.open(list, session: session, lifetime: lifetime)
                    completion.finish()
                }
            }
            return item
        }
        root.updateSections([CPListSection(items: items)])
    }

    // MARK: Pushed lists

    private func open(_ list: CarPlayList, session: UserSession, lifetime: Int) {
        guard isCurrent(session, lifetime: lifetime) else { return }
        let presenter = Presenter(list: list, session: session, lifetime: lifetime)
        presenters.append(presenter)
        pushedTemplates.append(presenter.template)
        push(presenter.template)
        show(presenter, page: 0)
    }

    private func show(_ presenter: Presenter, page: Int) {
        presenter.cancel()
        presenter.revision += 1
        presenter.page = page
        let revision = presenter.revision
        let template = presenter.template
        template.updateSections([])
        template.trailingNavigationBarButtons = []
        template.emptyViewTitleVariants = [L10n.text("Loading \(presenter.list.localizedTitle)…")]
        template.emptyViewSubtitleVariants = [""]
        if #available(iOS 18.4, *) { template.showsSpinnerWhileEmpty = true }
        presenter.task = Task { [weak self, weak presenter] in
            guard !Task.isCancelled, let self, let presenter else { return }
            do {
                let capacity = self.maximumItems
                let result = try await self.makeLibrary(presenter.session).page(presenter.list, page, capacity)
                guard !Task.isCancelled, presenter.revision == revision,
                      self.isCurrent(presenter.session, lifetime: presenter.lifetime) else { return }
                guard capacity == self.maximumItems else {
                    self.show(presenter, page: 0)
                    return
                }
                self.render(result, in: presenter)
            } catch is CancellationError {
                // Another page, the account or a disconnected display owns this list now.
            } catch {
                guard !Task.isCancelled, presenter.revision == revision,
                      self.isCurrent(presenter.session, lifetime: presenter.lifetime) else { return }
                template.updateSections([])
                template.emptyViewTitleVariants = [L10n.text("Couldn't load \(presenter.list.localizedTitle)")]
                template.emptyViewSubtitleVariants = [L10n.text("Check your connection and choose Retry.")]
                if #available(iOS 18.4, *) { template.showsSpinnerWhileEmpty = false }
                let retry = CPBarButton(title: L10n.text("Retry")) { @Sendable [weak self, weak template] _ in
                    Task { @MainActor in
                        guard let self, let template else { return }
                        self.retry(template)
                    }
                }
                template.trailingNavigationBarButtons = [retry]
            }
        }
    }

    /// Loads the page that failed again (the "Retry" button of a list that could not be read).
    func retry(_ template: CPListTemplate) {
        guard active, let presenter = presenters.first(where: { $0.template === template }),
              isCurrent(presenter.session, lifetime: presenter.lifetime) else { return }
        show(presenter, page: presenter.page)
    }

    private func render(_ result: CarPlayListPage, in presenter: Presenter) {
        let template = presenter.template
        let revision = presenter.revision
        presenter.artworkTasks.forEach { $0.cancel() }
        presenter.artworkTasks.removeAll()
        template.trailingNavigationBarButtons = []
        if #available(iOS 18.4, *) { template.showsSpinnerWhileEmpty = false }
        template.emptyViewTitleVariants = [L10n.text("Nothing here yet")]
        template.emptyViewSubtitleVariants = [""]
        var items: [CPListItem] = []
        if result.hasPrevious {
            items.append(pageItem(L10n.text("Previous Page"), result, symbol: "chevron.left", target: result.page - 1, presenter: presenter))
        }
        if listsLimited, result.hasNext {
            items.append(pageItem(L10n.text("Next Page"), result, symbol: "chevron.right", target: result.page + 1, presenter: presenter))
        }
        // While limited, keep paging controls before content so vehicle truncation cannot hide Next.
        for row in result.rows { items.append(item(for: row, presenter: presenter, revision: revision)) }
        if !listsLimited, result.hasNext {
            items.append(pageItem(L10n.text("Next Page"), result, symbol: "chevron.right", target: result.page + 1, presenter: presenter))
        }
        template.updateSections(items.isEmpty ? [] : [CPListSection(items: items)])
        // These controls stay outside the list's row allowance, like the system's own More navigation.
        var buttons: [CPBarButton] = []
        if result.hasPrevious { buttons.append(navigationButton(L10n.text("Previous"), target: result.page - 1, presenter: presenter)) }
        if result.hasNext { buttons.append(navigationButton(L10n.text("Next"), target: result.page + 1, presenter: presenter)) }
        template.trailingNavigationBarButtons = buttons
    }

    private func navigationButton(_ title: String, target: Int, presenter: Presenter) -> CPBarButton {
        let revision = presenter.revision
        return makePageButton(title) { [weak self, weak presenter] in
            guard let self, let presenter, presenter.revision == revision,
                  self.isCurrent(presenter.session, lifetime: presenter.lifetime) else { return }
            self.show(presenter, page: target)
        }
    }

    private func pageItem(_ title: String, _ result: CarPlayListPage, symbol: String, target: Int, presenter: Presenter) -> CPListItem {
        let item = CPListItem(text: title, detailText: L10n.text("Page \(result.page + 1) of \(result.pageCount)"),
                              image: CarPlayArtwork.placeholder(symbol: symbol))
        let revision = presenter.revision
        item.handler = { @Sendable [weak self, weak presenter] _, completion in
            let completion = CarPlaySelectionCompletion(completion)
            Task { @MainActor in
                if let self, let presenter, presenter.revision == revision,
                   self.isCurrent(presenter.session, lifetime: presenter.lifetime) {
                    self.show(presenter, page: target)
                }
                completion.finish()
            }
        }
        return item
    }

    private func item(for row: CarPlayRow, presenter: Presenter, revision: Int) -> CPListItem {
        let opens: Bool
        switch row.action { case .open, .replace: opens = true; case .play: opens = false }
        let item = CPListItem(text: row.localizedTitle, detailText: row.localizedSubtitle,
                              image: CarPlayArtwork.placeholder(symbol: row.symbol ?? (row.isCircular ? "person.fill" : "music.note"),
                                                                circular: row.isCircular),
                              accessoryImage: nil, accessoryType: opens ? .disclosureIndicator : .none)
        let session = presenter.session
        let lifetime = presenter.lifetime
        let action = row.action
        item.handler = { @Sendable [weak self, weak presenter] _, completion in
            let completion = CarPlaySelectionCompletion(completion)
            Task { @MainActor in
                guard let self, let presenter, presenter.revision == revision, self.isCurrent(session, lifetime: lifetime) else {
                    completion.finish()
                    return
                }
                switch action {
                case .open(let list):
                    self.open(list, session: session, lifetime: lifetime)
                    completion.finish()
                case .replace(let list):
                    presenter.list = list
                    self.show(presenter, page: 0)
                    completion.finish()
                case .play(let request):
                    self.select(request, session: session, lifetime: lifetime, completion: completion)
                }
            }
        }
        if let image = row.image {
            presenter.artworkTasks.append(Task { [weak self, weak presenter, weak item, artwork, imageWidth] in
                guard let cover = await artwork(session, image, imageWidth), !Task.isCancelled,
                      let self, let presenter, let item,
                      presenter.revision == revision, self.isCurrent(session, lifetime: lifetime) else { return }
                item.setImage(row.isCircular ? CarPlayArtwork.circular(cover) : cover)
            })
        }
        return item
    }

    private func select(_ request: PlaybackRequest, session: UserSession, lifetime: Int, completion: CarPlaySelectionCompletion) {
        playTask?.cancel()
        let play = self.play
        playTask = Task { [weak self] in
            defer { completion.finish() }
            do {
                let played = try await play(request, session) { [weak self] in
                    self?.isCurrent(session, lifetime: lifetime) == true && !Task.isCancelled
                }
                guard let self, self.isCurrent(session, lifetime: lifetime), !Task.isCancelled else { return }
                if played { self.nowPlaying() } else { self.playbackError(L10n.text("No songs available for this selection.")) }
            } catch is CancellationError {
                // A newer selection, an account change or a disconnected display owns the player now.
            } catch {
                guard let self, self.isCurrent(session, lifetime: lifetime), !Task.isCancelled else { return }
                self.playbackError(L10n.text("Couldn't play this selection. Check your connection and try again."))
            }
        }
    }
}
