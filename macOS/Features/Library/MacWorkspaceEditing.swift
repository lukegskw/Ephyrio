import SwiftUI
import JellyCore

extension MacWorkspace {
    func select(_ selection: MacTrackSelection?, item: LibraryEntry?) {
        selectedMusic = selection; selectedItem = item
    }
    func dragTransfer(_ selection: MacTrackSelection) -> MacMusicTransfer {
        context.transferStore.register(selection, scope: context.accountScope, isCurrent: context.isCurrent)
    }
    func dragPlaylistEntry(_ track: Track, playlistID: String) -> MacMusicTransfer {
        if let entryID = track.playlistItemID, !entryID.isEmpty {
            return context.transferStore.registerPlaylistEntry(track, playlistID: playlistID, entryID: entryID,
                                                               scope: context.accountScope, isCurrent: context.isCurrent)
        }
        return dragTransfer(.tracks([track]))
    }
    func takePlaylistEntry(_ id: UUID, forPlaylist playlistID: String) -> String? {
        guard context.isCurrent(),
              let handle = try? context.transferStore.takePlaylistEntry(id, scope: context.accountScope),
              handle.playlistID == playlistID else { return nil }
        return handle.entryID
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

    func downloadSelection(_ source: EnqueueSource) {
        guard let download = context.download, context.isCurrent() else { return }
        let id = UUID()
        edits[id] = Task { [weak self] in
            defer { self?.edits[id] = nil }
            do {
                try await download(source)
                guard let self, self.context.isCurrent(), !Task.isCancelled else { return }
                self.notice = L10n.text("Added to downloads")
            } catch is CancellationError {} catch {
                guard let self, self.context.isCurrent(), !Task.isCancelled else { return }
                self.error = L10n.text("Couldn't download this selection. Try again when connected.")
            }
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
            case .tracks(let id), .playlistEntry(let id):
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
    func removeFromPlaylist(_ playlist: Playlist, entryIDs: [String]) async -> Bool {
        guard !entryIDs.isEmpty else { return false }
        do {
            try await context.playlists.remove(playlist, entryIDs)
            try Task.checkCancellation()
            guard context.isCurrent() else { return false }
            context.library.reloadLists(of: .playlists)
            playlistRevision += 1
            notice = L10n.text("Removed \(entryIDs.count) songs from \(playlist.name)")
            return true
        } catch {
            if context.isCurrent(), !Task.isCancelled {
                self.error = L10n.text("Couldn't remove these songs. Check the playlist before trying again.")
            }
            return false
        }
    }
    func movePlaylistItem(_ playlist: Playlist, entryID: String, toIndex newIndex: Int) async -> Bool {
        guard !entryID.isEmpty, newIndex >= 0 else { return false }
        do {
            try await context.playlists.move(playlist, entryID, newIndex)
            try Task.checkCancellation()
            guard context.isCurrent() else { return false }
            context.library.reloadLists(of: .playlists)
            playlistRevision += 1
            notice = L10n.text("Playlist order updated")
            return true
        } catch {
            if context.isCurrent(), !Task.isCancelled {
                self.error = L10n.text("Couldn't reorder this playlist. Check your connection and try again.")
            }
            return false
        }
    }
    func renamePlaylist(_ playlist: Playlist, name: String) async -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        do {
            try await context.playlists.rename(playlist, trimmed)
            try Task.checkCancellation()
            guard context.isCurrent() else { return false }
            let updated = Playlist(id: playlist.id, name: trimmed, trackCount: playlist.trackCount,
                                   duration: playlist.duration, isFavorite: playlist.isFavorite, image: playlist.image)
            path = path.map { route in
                if case .item(.playlist(let existing)) = route, existing.id == playlist.id {
                    return .item(.playlist(updated))
                }
                return route
            }
            if case .playlist(let existing)? = selectedItem, existing.id == playlist.id {
                selectedItem = .playlist(updated)
            }
            context.library.reloadLists(of: .playlists)
            playlistRevision += 1
            notice = L10n.text("Playlist renamed")
            return true
        } catch {
            if context.isCurrent(), !Task.isCancelled {
                self.error = L10n.text("Couldn't rename this playlist. Check your connection and try again.")
            }
            return false
        }
    }
    func deletePlaylist(_ playlist: Playlist) async -> Bool {
        do {
            try await context.playlists.delete(playlist)
            try Task.checkCancellation()
            guard context.isCurrent() else { return false }
            path.removeAll { route in
                if case .item(.playlist(let existing)) = route { return existing.id == playlist.id }
                return false
            }
            if case .playlist(let existing)? = selectedItem, existing.id == playlist.id { selectedItem = nil }
            context.library.reloadLists(of: .playlists)
            playlistRevision += 1
            notice = L10n.text("Deleted \(playlist.name)")
            return true
        } catch {
            if context.isCurrent(), !Task.isCancelled {
                self.error = L10n.text("Couldn't delete this playlist. Check your connection and try again.")
            }
            return false
        }
    }
    func beginRenaming(_ playlist: Playlist) {
        renamePlaylistDraft = playlist.name
        renamingPlaylist = playlist
    }
    func beginDeleting(_ playlist: Playlist) {
        deletingPlaylist = playlist
    }
}

/// Each music item exposes its menu actions to both keyboard focus and VoiceOver.
struct MacMusicAccessibility: ViewModifier {
    let item: LibraryEntry
    let selection: MacTrackSelection
    let workspace: MacWorkspace
    var activate: (() -> Void)? = nil
    var playlistActions: MacPlaylistAccessibilityActions? = nil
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
                if let playlistActions {
                    if let moveUp = playlistActions.moveUp { Button(L10n.text("Move Up")) { moveUp() } }
                    if let moveDown = playlistActions.moveDown { Button(L10n.text("Move Down")) { moveDown() } }
                    if let remove = playlistActions.remove { Button(L10n.text("Remove from Playlist")) { remove() } }
                }
            }
    }
}

/// Extra rows exposed to VoiceOver for a playlist entry: reorder and remove.
struct MacPlaylistAccessibilityActions {
    var moveUp: (() -> Void)?
    var moveDown: (() -> Void)?
    var remove: (() -> Void)?
}
