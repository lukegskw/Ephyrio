import CarPlay
import JellyCore
import Observation
import UIKit

/// The car's Now Playing screen for one connected display. The system draws it from what `NowPlayingService` publishes
/// (title, cover, progress, play/pause/next/previous); this adds three buttons (Shuffle, Repeat, Favorite) that follow the
/// one `PlayerEngine`, and the "Up Next" list bound to its queue. It never owns the player: disconnecting only removes the
/// observer and the buttons.
@MainActor
final class CarPlayNowPlayingController: NSObject, CPNowPlayingTemplateObserver {
    private let template: CPNowPlayingTemplate
    private let player: PlayerEngine
    private let session: @MainActor () -> UserSession?
    private let setFavorite: @MainActor (String, Bool) async -> Bool
    private let refreshFavorite: @MainActor (String) async -> Void
    private let artwork: @MainActor (UserSession, ImageRef, Int) async -> UIImage?
    private let push: @MainActor (CPTemplate) -> Void
    private let pop: @MainActor () -> Void
    private let isVisible: @MainActor () -> Bool
    private let maximumItems: Int
    private let imageWidth: Int
    private var active = false
    private var generation = 0
    private var artworkTasks: [Task<Void, Never>] = []
    private var favoriteTask: Task<Void, Never>?
    private var favoriteMetadataTask: Task<Void, Never>?
    private var favoriteTrackID: String?

    init(template: CPNowPlayingTemplate = .shared, player: PlayerEngine, scale: CGFloat = 1,
         maximumItems: Int = CPListTemplate.maximumItemCount,
         session: @escaping @MainActor () -> UserSession?,
         setFavorite: @escaping @MainActor (String, Bool) async -> Bool,
         artwork: @escaping @MainActor (UserSession, ImageRef, Int) async -> UIImage?,
         push: @escaping @MainActor (CPTemplate) -> Void, pop: @escaping @MainActor () -> Void,
         isVisible: @escaping @MainActor () -> Bool,
         refreshFavorite: @escaping @MainActor (String) async -> Void = { _ in }) {
        self.template = template
        self.player = player
        self.session = session
        self.setFavorite = setFavorite
        self.refreshFavorite = refreshFavorite
        self.artwork = artwork
        self.push = push
        self.pop = pop
        self.isVisible = isVisible
        self.maximumItems = max(1, min(maximumItems, CPListTemplate.maximumItemCount))
        imageWidth = min(1_600, max(1, Int(ceil(CPListItem.maximumImageSize.width * max(scale, 1)))))
        super.init()
    }

    static func live(interfaceController: CPInterfaceController) -> CarPlayNowPlayingController {
        let environment = AppEnvironment.shared
        return Self(player: environment.player, scale: interfaceController.carTraitCollection.displayScale,
                    session: { environment.auth.session },
                    setFavorite: { await environment.setFavorite(id: $0, wanted: $1) },
                    artwork: { session, image, width in
                        await environment.artworkStore(for: session).uiImage(for: image, width: width)
                    },
                    push: { [weak interfaceController] in interfaceController?.pushTemplate($0, animated: true, completion: nil) },
                    pop: { [weak interfaceController] in interfaceController?.popTemplate(animated: true, completion: nil) },
                    isVisible: { [weak interfaceController] in interfaceController?.topTemplate === CPNowPlayingTemplate.shared },
                    refreshFavorite: { id in
                        if let session = environment.auth.session { await environment.refreshFavorite(id: id, for: session) }
                    })
    }

    // MARK: Lifetime

    func start() {
        guard !active else { return }
        active = true
        template.upNextTitle = L10n.text("Up Next")
        template.isUpNextButtonEnabled = true
        template.add(self)
        observePlayer()
    }

    func stop() {
        active = false
        generation += 1
        template.remove(self)
        template.isUpNextButtonEnabled = false
        template.updateNowPlayingButtons([])
        artworkTasks.forEach { $0.cancel() }
        artworkTasks.removeAll()
        favoriteTask?.cancel()
        favoriteTask = nil
        favoriteMetadataTask?.cancel(); favoriteMetadataTask = nil; favoriteTrackID = nil
    }

    /// Shows Now Playing when music starts from the car (and not again if it is already showing).
    func present() {
        guard active else { return }
        refreshFavoriteMetadata(track: player.currentTrack, force: true)
        guard !isVisible() else { return }
        push(template)
    }

    // MARK: Buttons

    private func observePlayer() {
        guard active else { return }
        let lifetime = generation
        withObservationTracking {
            applyButtons(shuffled: player.isShuffled, repeatMode: player.repeatMode, track: player.currentTrack)
        } onChange: { @Sendable [weak self] in
            Task { @MainActor in
                guard let self, self.active, self.generation == lifetime else { return }
                self.observePlayer()
            }
        }
    }

    private func refreshFavoriteMetadata(track: Track?, force: Bool = false) {
        if force || favoriteTrackID != track?.id {
            favoriteTrackID = track?.id
            favoriteMetadataTask?.cancel()
            if let id = track?.id { favoriteMetadataTask = Task { [refreshFavorite] in await refreshFavorite(id) } }
        }
    }

    private func applyButtons(shuffled: Bool, repeatMode: RepeatMode, track: Track?) {
        refreshFavoriteMetadata(track: track)
        let shuffle = CPNowPlayingImageButton(image: Self.symbol("shuffle")) { @Sendable [weak self] _ in
            Task { @MainActor in self?.toggleShuffle() }
        }
        shuffle.isSelected = shuffled
        let repeatButton = CPNowPlayingImageButton(image: Self.symbol(repeatMode == .one ? "repeat.1" : "repeat")) { @Sendable [weak self] _ in
            Task { @MainActor in self?.cycleRepeat() }
        }
        repeatButton.isSelected = repeatMode != .off
        let favorite = track?.isFavorite == true
        let heart = CPNowPlayingImageButton(image: Self.symbol(favorite ? "heart.fill" : "heart")) { @Sendable [weak self] _ in
            Task { @MainActor in self?.toggleFavorite() }
        }
        heart.isSelected = favorite
        heart.isEnabled = track != nil
        template.updateNowPlayingButtons([shuffle, repeatButton, heart])
    }

    func toggleShuffle() { player.setShuffle(!player.isShuffled) }

    func cycleRepeat() { player.setRepeat(player.repeatMode.cycled) }

    /// Asks the server first; the queue (and so the heart) changes only once it accepted.
    func toggleFavorite() {
        guard active, let track = player.currentTrack, session() != nil else { return }
        let wanted = !track.isFavorite
        favoriteTask?.cancel()
        favoriteTask = Task { [setFavorite] in _ = await setFavorite(track.id, wanted) }
    }

    private static func symbol(_ name: String) -> UIImage {
        UIImage(systemName: name)?.withTintColor(.black, renderingMode: .alwaysOriginal) ?? UIImage()
    }

    // MARK: Up Next

    /// The system calls its observers from its own context: hop to the main actor.
    nonisolated func nowPlayingTemplateUpNextButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {
        Task { @MainActor in self.showUpNext() }
    }

    func showUpNext() {
        guard active, let account = session() else { return }
        artworkTasks.forEach { $0.cancel() }
        artworkTasks.removeAll()
        let queue = player.queueItems
        let rows = CarPlayUpNext.rows(queue: queue, currentIndex: player.currentIndex, limit: maximumItems)
        let list = CPListTemplate(title: L10n.text("Up Next"), sections: [])
        list.emptyViewTitleVariants = [L10n.text("Nothing is queued after this song")]
        let lifetime = generation
        let items = rows.map { row -> CPListItem in
            let item = CPListItem(text: row.title, detailText: row.subtitle, image: CarPlayArtwork.placeholder(),
                                  accessoryImage: nil, accessoryType: .none)
            let entry = queue[row.index].id            // the entry itself, not its position: the queue may change meanwhile
            item.handler = { @Sendable [weak self] _, completion in
                let completion = CarPlaySelectionCompletion(completion)
                Task { @MainActor in
                    self?.jump(toEntry: entry, lifetime: lifetime)
                    completion.finish()
                }
            }
            if let image = row.image {
                artworkTasks.append(Task { [weak self, weak item, artwork, imageWidth] in
                    guard let cover = await artwork(account, image, imageWidth), !Task.isCancelled,
                          let self, let item, self.active, self.generation == lifetime else { return }
                    item.setImage(cover)
                })
            }
            return item
        }
        list.updateSections(items.isEmpty ? [] : [CPListSection(items: items)])
        push(list)
    }

    /// Starts the chosen entry and goes back to Now Playing. An entry that is no longer queued is ignored.
    func jump(toEntry id: UUID, lifetime: Int) {
        guard active, generation == lifetime, let index = player.queueItems.firstIndex(where: { $0.id == id }) else { return }
        player.jump(to: index)
        pop()
    }
}
