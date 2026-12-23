import CarPlay
import JellyCore
import Observation
import UIKit

/// A Search list root opens the system keyboard, then a grouped results list. Search templates are permitted for
/// audio apps starting with iOS 27 (CarPlay Developer Guide, October 2026); never push one on earlier releases.
@MainActor
final class CarPlaySearchController: NSObject, CPSearchTemplateDelegate {
    typealias Search = @Sendable (UserSession, String) async throws -> SearchResults
    typealias Play = CarPlayHomeController.Play

    /// The delegate is main-actor isolated in the SDK. Consume each text-update completion exactly once, even when
    /// another keystroke, sign-out or disconnect supersedes the request before the server answers.
    @MainActor private final class Completion {
        private var action: (([CPListItem]) -> Void)?
        init(_ action: @escaping ([CPListItem]) -> Void) { self.action = action }
        func finish(_ items: [CPListItem]) {
            let callback = action
            action = nil
            callback?(items)
        }
    }

    private struct Selection: Sendable {
        let request: PlaybackRequest
        let session: UserSession
        let lifetime: Int
        let revision: Int
    }

    let searchTemplate = CPSearchTemplate()
    let resultsTemplate = CPListTemplate(title: L10n.text("Search Results"), sections: [])
    private let root: CPListTemplate
    private let session: @MainActor () -> UserSession?
    private let sessionExpired: @MainActor () -> Bool
    private let search: Search
    private let artwork: @MainActor (UserSession, ImageRef, Int) async -> UIImage?
    private let play: Play
    private let push: @MainActor (CPTemplate) -> Void
    private let popToRoot: @MainActor () -> Void
    private let prepareKeyboard: @MainActor () async -> Void
    private let isSelected: @MainActor () -> Bool
    private var activationTask: Task<Void, Never>?
    private let isTop: @MainActor (CPTemplate) -> Bool
    private let nowPlaying: @MainActor () -> Void
    private let playbackError: @MainActor (String) -> Void
    private let supportsSearch: Bool
    private let debounce: Duration
    private let maximumItems: Int
    private let maximumSections: Int
    private let imageWidth: Int
    private var active = false
    private var generation = 0
    private var revision = 0
    private var observedSession: UserSession?
    private var query = ""
    private var searchTask: Task<Void, Never>?
    private var playTask: Task<Void, Never>?
    private var artworkTasks: [Task<Void, Never>] = []
    private var pending: Completion?
    private var hasPushed = false
    private var keyboardLimited = false

    static var systemSupportsSearch: Bool {
        if #available(iOS 27.0, *) { return true }
        return false
    }

    init(template: CPListTemplate, scale: CGFloat = 1,
         maximumItems: Int = CPListTemplate.maximumItemCount,
         maximumSections: Int = CPListTemplate.maximumSectionCount,
         supportsSearch: Bool = CarPlaySearchController.systemSupportsSearch,
         debounce: Duration = .milliseconds(300),
         session: @escaping @MainActor () -> UserSession?,
         sessionExpired: @escaping @MainActor () -> Bool = { false },
         search: @escaping Search,
         artwork: @escaping @MainActor (UserSession, ImageRef, Int) async -> UIImage?,
         play: @escaping Play,
         push: @escaping @MainActor (CPTemplate) -> Void = { _ in },
         popToRoot: @escaping @MainActor () -> Void = {},
         prepareKeyboard: @escaping @MainActor () async -> Void = {},
         isSelected: @escaping @MainActor () -> Bool = { true },
         isTop: @escaping @MainActor (CPTemplate) -> Bool = { _ in false },
         nowPlaying: @escaping @MainActor () -> Void = {},
         playbackError: @escaping @MainActor (String) -> Void = { _ in }) {
        root = template
        self.session = session
        self.sessionExpired = sessionExpired
        self.search = search
        self.artwork = artwork
        self.play = play
        self.push = push
        self.popToRoot = popToRoot
        self.prepareKeyboard = prepareKeyboard
        self.isSelected = isSelected
        self.isTop = isTop
        self.nowPlaying = nowPlaying
        self.playbackError = playbackError
        self.supportsSearch = supportsSearch
        self.debounce = debounce
        self.maximumItems = max(1, min(maximumItems, CPListTemplate.maximumItemCount))
        self.maximumSections = max(1, min(maximumSections, CPListTemplate.maximumSectionCount))
        imageWidth = min(1_600, max(1, Int(ceil(CPListItem.maximumImageSize.width * max(scale, 1)))))
        super.init()
    }

    static func live(template: CPListTemplate, interfaceController: CPInterfaceController,
                     nowPlaying: @escaping @MainActor () -> Void) -> CarPlaySearchController {
        let environment = AppEnvironment.shared
        return Self(template: template, scale: interfaceController.carTraitCollection.displayScale,
                    session: { environment.auth.session }, sessionExpired: { environment.auth.sessionExpired },
                    search: { session, term in try await environment.libraryClient(for: session).search(term) },
                    artwork: { session, image, width in
                        await environment.artworkStore(for: session).uiImage(for: image, width: width)
                    }, play: { request, session, isCurrent in
                        try await environment.play(request, for: session, isCurrent: isCurrent)
                    }, push: { [weak interfaceController] in
                        interfaceController?.pushTemplate($0, animated: true, completion: nil)
                    }, popToRoot: { [weak interfaceController] in
                        interfaceController?.popToRootTemplate(animated: false, completion: nil)
                    }, prepareKeyboard: { [weak interfaceController] in
                        _ = try? await interfaceController?.popToRootTemplate(animated: false)
                    }, isSelected: { [weak interfaceController] in
                        guard let bar = interfaceController?.rootTemplate as? CPTabBarTemplate else { return false }
                        return (bar.selectedTemplate?.userInfo as? String) == CarPlayTab.search.rawValue
                    }, isTop: { [weak interfaceController] in interfaceController?.topTemplate === $0 },
                    nowPlaying: nowPlaying, playbackError: { [weak interfaceController] message in
                        let ok = CPAlertAction(title: L10n.text("OK"), style: .default) { @Sendable [weak interfaceController] _ in
                            Task { @MainActor in interfaceController?.dismissTemplate(animated: true, completion: nil) }
                        }
                        interfaceController?.presentTemplate(CPAlertTemplate(titleVariants: [message], actions: [ok]),
                                                             animated: true, completion: nil)
                    })
    }

    func start() {
        guard !active else { return }
        active = true
        searchTemplate.delegate = self
        observeSession(force: true)
    }

    func stop() {
        active = false
        generation += 1
        cancel()
        observedSession = nil
        hasPushed = false
        query = ""
        searchTemplate.delegate = nil
        root.updateSections([])
        root.assistantCellConfiguration = nil
        resultsTemplate.assistantCellConfiguration = nil
        resultsTemplate.updateSections([])
        resultsTemplate.trailingNavigationBarButtons = []
        if #available(iOS 18.4, *) { resultsTemplate.showsSpinnerWhileEmpty = false }
    }

    private func cancel() {
        activationTask?.cancel()
        activationTask = nil
        revision += 1
        searchTask?.cancel()
        searchTask = nil
        pending?.finish([])
        pending = nil
        playTask?.cancel()
        playTask = nil
        artworkTasks.forEach { $0.cancel() }
        artworkTasks.removeAll()
    }

    private func isCurrent(_ session: UserSession, lifetime: Int, revision: Int? = nil) -> Bool {
        active && generation == lifetime && observedSession == session && self.session() == session
            && (revision == nil || revision == self.revision)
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
        cancel()
        observedSession = current
        query = ""
        resultsTemplate.updateSections([])
        resultsTemplate.trailingNavigationBarButtons = []
        resultsTemplate.emptyViewTitleVariants = [L10n.text("Search your music")]
        if #available(iOS 18.4, *) { resultsTemplate.showsSpinnerWhileEmpty = false }
        if hasPushed { popToRoot() }
        hasPushed = false
        renderRoot()
        observeSession()
    }

    private func renderRoot() {
        CarPlayTemplates.configureAssistant(on: root, signedIn: observedSession != nil)
        CarPlayTemplates.configureAssistant(on: resultsTemplate, signedIn: observedSession != nil)
        root.updateSections([])
        guard let session = observedSession else {
            root.emptyViewTitleVariants = [sessionExpired() ? L10n.text("Your sign-in expired") : L10n.text("Sign in to Ephyrio")]
            root.emptyViewSubtitleVariants = [L10n.text("Open Ephyrio on your iPhone to sign in.")]
            return
        }
        guard supportsSearch else {
            root.emptyViewTitleVariants = [L10n.text("Search on your iPhone")]
            root.emptyViewSubtitleVariants = [L10n.text("Use Siri here, or type a search on your iPhone.")]
            showInformation(in: root, title: L10n.text("Search on your iPhone"), subtitle: root.emptyViewSubtitleVariants.first!)
            return
        }
        let lifetime = generation
        var items: [CPListItem] = []
        if !keyboardLimited {
            let item = CPListItem(text: L10n.text("Search Music"), detailText: L10n.text("Songs, albums, artists and playlists"),
                                  image: CarPlayArtwork.placeholder(symbol: "magnifyingglass"),
                                  accessoryImage: nil, accessoryType: .disclosureIndicator)
            item.handler = { @Sendable [weak self] _, completion in
                let completion = CarPlaySelectionCompletion(completion)
                Task { @MainActor in
                    defer { completion.finish() }
                    guard let self, self.isCurrent(session, lifetime: lifetime) else { return }
                    self.present(self.searchTemplate)
                }
            }
            items.append(item)
        }
        if !query.isEmpty {
            let item = CPListItem(text: L10n.text("Search Results"), detailText: query,
                                  image: CarPlayArtwork.placeholder(symbol: "music.note.list"),
                                  accessoryImage: nil, accessoryType: .disclosureIndicator)
            item.handler = { @Sendable [weak self] _, completion in
                let completion = CarPlaySelectionCompletion(completion)
                Task { @MainActor in
                    defer { completion.finish() }
                    guard let self, self.isCurrent(session, lifetime: lifetime), !self.query.isEmpty else { return }
                    self.present(self.resultsTemplate)
                }
            }
            items.append(item)
        }
        root.emptyViewTitleVariants = [keyboardLimited ? L10n.text("Keyboard unavailable") : L10n.text("Search your music")]
        root.emptyViewSubtitleVariants = [keyboardLimited
            ? L10n.text("Use Siri to choose music, or open your existing results.")
            : L10n.text("Find songs, albums, artists and playlists.")]
        if items.isEmpty {
            // An empty CPListTemplate shows its empty view instead of the assistant cell.
            showInformation(in: root, title: root.emptyViewTitleVariants.first!, subtitle: root.emptyViewSubtitleVariants.first!)
        } else {
            root.updateSections([CPListSection(items: Array(items.prefix(maximumItems)),
                                               header: keyboardLimited ? L10n.text("Keyboard unavailable") : nil, sectionIndexTitle: nil)])
        }
    }

    private func showInformation(in template: CPListTemplate, title: String, subtitle: String) {
        let info = CPListItem(text: title, detailText: subtitle)
        info.isEnabled = false
        template.updateSections([CPListSection(items: [info])])
    }

    /// Vehicle restrictions, not speed or GPS, decide whether text entry is available. iOS itself enforces keyboard
    /// and list limits. Keep existing results and playback usable when the keyboard is taken away.
    func updateVehicleLimits(_ limits: CPLimitableUserInterface) {
        guard active else { return }
        let wasLimited = keyboardLimited
        keyboardLimited = limits.contains(.keyboard)
        if keyboardLimited {
            pending?.finish([])
            pending = nil
            if !wasLimited, isTop(searchTemplate) {
                popToRoot()
                hasPushed = false
            }
        }
        renderRoot()
    }

    private func present(_ template: CPTemplate) {
        guard !(template === searchTemplate && keyboardLimited), !isTop(template) else { return }
        hasPushed = true
        push(template)
    }

    /// Selecting Search opens its keyboard immediately, including when returning from a previous results stack.
    func activate() {
        guard active, supportsSearch, !keyboardLimited, let session = observedSession,
              self.session() == session, isSelected(), !isTop(searchTemplate) else { return }
        activationTask?.cancel()
        let lifetime = generation
        let prepare = prepareKeyboard
        activationTask = Task { [weak self] in
            guard let self, !Task.isCancelled, self.isCurrent(session, lifetime: lifetime),
                  !self.keyboardLimited, self.isSelected() else { return }
            await prepare()
            guard !Task.isCancelled, self.isCurrent(session, lifetime: lifetime),
                  !self.keyboardLimited, self.isSelected() else { return }
            self.present(self.searchTemplate)
        }
    }

    // MARK: System search delegate (main actor in the SDK)

    func searchTemplate(_ searchTemplate: CPSearchTemplate, updatedSearchText text: String,
                        completionHandler: @escaping ([CPListItem]) -> Void) {
        guard searchTemplate === self.searchTemplate, supportsSearch, !keyboardLimited, active,
              let session = observedSession, self.session() == session else { completionHandler([]); return }
        load(text, session: session, after: debounce, completion: Completion(completionHandler))
    }

    func searchTemplate(_ searchTemplate: CPSearchTemplate, selectedResult item: CPListItem,
                        completionHandler: @escaping () -> Void) {
        let completion = CarPlaySelectionCompletion(completionHandler)
        guard searchTemplate === self.searchTemplate, let selection = item.userInfo as? Selection else { completion.finish(); return }
        select(selection, completion: completion)
    }

    func searchTemplateSearchButtonPressed(_ searchTemplate: CPSearchTemplate) {
        guard searchTemplate === self.searchTemplate, supportsSearch, !keyboardLimited, active,
              let session = observedSession, self.session() == session, !query.isEmpty else { return }
        // Submit immediately, including when the debounce has not elapsed. Keep the pending system completion.
        let completion = pending
        pending = nil
        load(query, session: session, after: .zero, completion: completion)
        present(resultsTemplate)
    }

    func retry() {
        guard active, let session = observedSession, self.session() == session, !query.isEmpty else { return }
        load(query, session: session, after: .zero, completion: nil)
    }

    private func load(_ text: String, session: UserSession, after delay: Duration, completion: Completion?) {
        cancel()
        query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        renderRoot()
        pending = completion
        resultsTemplate.updateSections([])
        resultsTemplate.trailingNavigationBarButtons = []
        resultsTemplate.emptyViewTitleVariants = [query.isEmpty ? L10n.text("Search your music") : L10n.text("Searching…")]
        resultsTemplate.emptyViewSubtitleVariants = [""]
        if #available(iOS 18.4, *) { resultsTemplate.showsSpinnerWhileEmpty = !query.isEmpty }
        guard !query.isEmpty else {
            pending?.finish([])
            pending = nil
            return
        }
        let lifetime = generation
        let current = revision
        let term = query
        let search = self.search
        searchTask = Task { [weak self] in
            do {
                if delay > .zero { try await Task.sleep(for: delay) }
                try Task.checkCancellation()
                let found = try await search(session, term)
                guard let self, !Task.isCancelled, self.isCurrent(session, lifetime: lifetime, revision: current) else { return }
                self.render(found, session: session, lifetime: lifetime, revision: current)
            } catch {
                guard let self, !Task.isCancelled, self.isCurrent(session, lifetime: lifetime, revision: current) else { return }
                self.failed()
            }
        }
    }

    private func render(_ results: SearchResults, session: UserSession, lifetime: Int, revision: Int) {
        let groups = CarPlaySearch.sections(results, maximumItems: maximumItems, maximumSections: maximumSections)
        let sections = groups.map { group in
            CPListSection(items: group.rows.map { item($0, session: session, lifetime: lifetime, revision: revision) },
                          header: L10n.key(group.title), sectionIndexTitle: nil)
        }
        resultsTemplate.updateSections(sections)
        if sections.isEmpty {
            showInformation(in: resultsTemplate, title: results.failedKinds > 0 ? L10n.text("Some results couldn't load") : L10n.text("No results"),
                            subtitle: results.failedKinds > 0 ? L10n.text("Choose Retry to search again.") : L10n.text("Try another search or ask Siri."))
        }
        resultsTemplate.emptyViewTitleVariants = [results.failedKinds > 0 ? L10n.text("Some results couldn't load") : L10n.text("No results")]
        resultsTemplate.emptyViewSubtitleVariants = [results.failedKinds > 0 ? L10n.text("Choose Retry to search again.") : L10n.text("Try another search.")]
        if #available(iOS 18.4, *) { resultsTemplate.showsSpinnerWhileEmpty = false }
        resultsTemplate.trailingNavigationBarButtons = results.failedKinds > 0 ? [retryButton()] : []
        // CPSearchTemplate accepts a flat list only; the Search key shows the grouped template above.
        let preview = groups.flatMap { group in
            group.rows.map { item($0, session: session, lifetime: lifetime, revision: revision, kind: L10n.key(group.title)) }
        }
        pending?.finish(preview)
        pending = nil
    }

    private func failed() {
        if #available(iOS 18.4, *) { resultsTemplate.showsSpinnerWhileEmpty = false }
        showInformation(in: resultsTemplate, title: L10n.text("Couldn't search your music"), subtitle: L10n.text("Check your connection or ask Siri."))
        resultsTemplate.emptyViewTitleVariants = [L10n.text("Couldn't search your music")]
        resultsTemplate.emptyViewSubtitleVariants = [L10n.text("Check your connection and choose Retry.")]
        resultsTemplate.trailingNavigationBarButtons = [retryButton()]
        pending?.finish([])
        pending = nil
    }

    private func retryButton() -> CPBarButton {
        CPBarButton(title: L10n.text("Retry")) { @Sendable [weak self] _ in
            Task { @MainActor in self?.retry() }
        }
    }

    private func item(_ row: CarPlayRow, session: UserSession, lifetime: Int, revision: Int, kind: String? = nil) -> CPListItem {
        let subtitle = [kind, row.subtitle].compactMap { $0 }.joined(separator: " · ")
        let item = CPListItem(text: row.title, detailText: subtitle,
                              image: CarPlayArtwork.placeholder(symbol: row.symbol ?? (row.isCircular ? "person.fill" : "music.note"),
                                                                circular: row.isCircular))
        guard case .play(let request) = row.action else { return item }
        let selection = Selection(request: request, session: session, lifetime: lifetime, revision: revision)
        item.userInfo = selection
        item.handler = { @Sendable [weak self] _, completion in
            let completion = CarPlaySelectionCompletion(completion)
            Task { @MainActor in
                guard let self else { completion.finish(); return }
                self.select(selection, completion: completion)
            }
        }
        if let image = row.image {
            artworkTasks.append(Task { [weak self, weak item, artwork, imageWidth] in
                guard let cover = await artwork(session, image, imageWidth), !Task.isCancelled,
                      let self, let item, self.isCurrent(session, lifetime: lifetime, revision: revision) else { return }
                item.setImage(row.isCircular ? CarPlayArtwork.circular(cover) : cover)
            })
        }
        return item
    }

    private func select(_ selection: Selection, completion: CarPlaySelectionCompletion) {
        guard isCurrent(selection.session, lifetime: selection.lifetime, revision: selection.revision) else { completion.finish(); return }
        playTask?.cancel()
        let play = self.play
        playTask = Task { [weak self] in
            defer { completion.finish() }
            do {
                let played = try await play(selection.request, selection.session) { [weak self] in
                    self?.isCurrent(selection.session, lifetime: selection.lifetime, revision: selection.revision) == true && !Task.isCancelled
                }
                guard let self, !Task.isCancelled,
                      self.isCurrent(selection.session, lifetime: selection.lifetime, revision: selection.revision) else { return }
                if played { self.nowPlaying() } else { self.playbackError(L10n.text("No songs available for this selection.")) }
            } catch is CancellationError {
                // A newer query or selection, sign-out or disconnect owns this presentation now.
            } catch {
                guard let self, !Task.isCancelled,
                      self.isCurrent(selection.session, lifetime: selection.lifetime, revision: selection.revision) else { return }
                self.playbackError(L10n.text("Couldn't play this selection. Check your connection and try again."))
            }
        }
    }
}
