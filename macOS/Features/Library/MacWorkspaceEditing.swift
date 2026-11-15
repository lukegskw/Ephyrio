import SwiftUI
import JellyCore

extension MacWorkspace {
    func select(_ selection: MacTrackSelection?, item: LibraryEntry?) {
        selectedMusic = selection; selectedItem = item
    }
    func dragTransfer(_ selection: MacTrackSelection) -> MacMusicTransfer {
        context.transferStore.register(selection, scope: context.accountScope, isCurrent: context.isCurrent)
    }
    func dragProvider(_ selection: MacTrackSelection) -> NSItemProvider {
        context.transferStore.register(selection, scope: context.accountScope, isCurrent: context.isCurrent).provider()
    }
    private func runEdit(_ action: @escaping @MainActor () async throws -> Void) {
        let id = UUID()
        edits[id] = Task { [weak self] in
            defer { self?.edits[id] = nil }
            do { try await action() }
            catch is CancellationError {} catch {
                guard let self, self.context.isCurrent(), !Task.isCancelled else { return }
                self.error = L10n.text("Couldn't complete this action. Check your connection and try again.")
            }
        }
    }
    func playSelection(_ selection: MacTrackSelection, shuffled: Bool = false) {
        switch selection {
        case .tracks(let tracks): start(.tracks(tracks, startingAt: shuffled ? nil : 0, shuffled: shuffled))
        case .library(let list, let indices): start(.librarySelection(list, indices: indices, shuffled: shuffled))
        case .collection(let source): start(shuffled ? .shuffledCollection(source) : .enqueuePlay(source))
        }
    }

    func enqueueSelection(_ selection: MacTrackSelection, next: Bool) {
        runEdit { [self] in
            let tracks = try await selection.resolve(using: context.details)
            guard context.isCurrent() else { throw CancellationError() }
            _ = try await context.play(next ? .playNext(tracks) : .addToQueue(tracks))
            if context.isCurrent(), !Task.isCancelled { notice = L10n.text("Added \(tracks.count) songs to the queue") }
        }
    }
    private func resolveTransfers(_ values: [MacMusicTransfer]) async throws -> [Track] {
        guard context.isCurrent(), !values.isEmpty else { throw MacTransferError.invalid }
        var songs: [Track] = []
        var seen = Set<MacMusicTransfer>()
        for value in values where seen.insert(value).inserted {
            switch value {
            case .queue(let id):
                guard let entry = player.queueItems.first(where: { $0.id == id }) else { throw MacTransferError.expired }
                songs.append(entry.track)
            case .tracks(let id):
                let selection = try context.transferStore.take(id, scope: context.accountScope)
                songs += try await selection.resolve(using: context.details)
            }
            try Task.checkCancellation()
            guard context.isCurrent() else { throw CancellationError() }
        }
        guard !songs.isEmpty else { throw MacTransferError.noSongs }
        return songs
    }
    @discardableResult func dropIntoQueue(_ values: [MacMusicTransfer], before target: UUID?) -> Bool {
        guard context.isCurrent(), !values.isEmpty else { return false }
        if values.count == 1, case .queue(let id) = values[0] {
            return MacQueueEditor(player: player).drop([MacQueueEditor.dragPrefix + id.uuidString], before: target)
        }
        runEdit { [self] in
            let tracks = try await resolveTransfers(values)
            try Task.checkCancellation()
            guard context.isCurrent() else { throw CancellationError() }
            if let target, !player.queueItems.contains(where: { $0.id == target }) { throw MacTransferError.missingTarget }
            let old = Set(player.queueItems.map(\.id))
            player.addToQueue(tracks)
            let added = player.queueItems.filter { !old.contains($0.id) }.map(\.id)
            if let target {
                for id in added {
                    let editor = MacQueueEditor(player: player)
                    _ = editor.drop([MacQueueEditor.dragPrefix + id.uuidString], before: target)
                }
            }
            notice = L10n.text("Added \(tracks.count) songs to the queue")
        }
        return true
    }
    @discardableResult func choosePlaylistForDrop(_ values: [MacMusicTransfer]) -> Bool {
        guard context.isCurrent(), !values.isEmpty else { return false }
        runEdit { [self] in
            let tracks = try await resolveTransfers(values)
            guard context.isCurrent(), !Task.isCancelled else { return }
            playlistSelection = .tracks(tracks)
        }
        return true
    }
    @discardableResult func dropIntoPlaylist(_ values: [MacMusicTransfer], playlist: Playlist) -> Bool {
        guard context.isCurrent(), !values.isEmpty else { return false }
        runEdit { [self] in
            let tracks = try await resolveTransfers(values)
            _ = await addToPlaylist(.tracks(tracks), playlist: playlist)
        }
        return true
    }
    func addToPlaylist(_ selection: MacTrackSelection, playlist: Playlist) async -> Bool {
        do {
            let tracks = try await selection.resolve(using: context.details)
            try Task.checkCancellation()
            guard context.isCurrent() else { return false }
            try await context.playlists.add(playlist, tracks)
            try Task.checkCancellation()
            guard context.isCurrent() else { return false }
            context.library.reloadLists(of: .playlists)
            playlistRevision += 1
            notice = L10n.text("Added \(tracks.count) songs to \(playlist.name)")
            return true
        } catch {
            if context.isCurrent(), !Task.isCancelled { self.error = L10n.text("Couldn't finish adding songs. Check the playlist before trying again.") }
            return false
        }
    }
    func createPlaylist(_ selection: MacTrackSelection, name: String) async -> Bool {
        do {
            let tracks = try await selection.resolve(using: context.details)
            try Task.checkCancellation()
            guard context.isCurrent() else { return false }
            let playlist = try await context.playlists.create(name, tracks)
            try Task.checkCancellation()
            guard context.isCurrent() else { return false }
            context.library.reloadLists(of: .playlists)
            playlistRevision += 1
            notice = L10n.text("Created \(playlist.name)")
            return true
        } catch {
            if context.isCurrent(), !Task.isCancelled { self.error = L10n.text("Couldn't create this playlist. Check your playlists before trying again.") }
            return false
        }
    }
}

/// Each music item exposes its menu actions to both keyboard focus and VoiceOver.
struct MacMusicAccessibility: ViewModifier {
    let item: LibraryEntry
    let selection: MacTrackSelection
    let workspace: MacWorkspace
    var activate: (() -> Void)? = nil
    @FocusState private var focused: Bool
    func body(content: Content) -> some View {
        content
            .focusable(interactions: .activate)
            .focused($focused)
            .onChange(of: focused) { _, now in if now { workspace.select(selection, item: item) } }
            .onKeyPress(.return, phases: .down) { _ in
                if let activate { activate() } else { workspace.open(item) }
                return .handled
            }
            .onKeyPress(.space, phases: .down) { press in
                guard press.modifiers.isEmpty else { return .ignored }
                workspace.handleSpace(modifiers: press.modifiers)
                return .handled
            }
            .accessibilityLabel(item.title + ", " + item.subtitle)
            .accessibilityValue(item.canFavorite && workspace.favorites.isFavorite(item.entityID, fallback: item.isFavorite) ? L10n.text("Favorite") : "")
            .accessibilityActions {
                if item.source != nil {
                    Button(L10n.text("Play Next")) { workspace.enqueueSelection(selection, next: true) }
                    Button(L10n.text("Add to Queue")) { workspace.enqueueSelection(selection, next: false) }
                    Button(L10n.text("Add to Playlist")) { workspace.playlistSelection = selection }
                }
                if item.canFavorite {
                    Button(workspace.favorites.isFavorite(item.entityID, fallback: item.isFavorite) ? L10n.text("Unfavorite") : L10n.text("Favorite")) {
                        workspace.toggleFavorite(item)
                    }
                }
            }
    }
}
