import SwiftUI
import UniformTypeIdentifiers
import CoreTransferable
import JellyCore

extension UTType {
    static let ephyrioMusicSelection = UTType(exportedAs: "com.gigliodev.ephyrio.music-selection", conformingTo: .data)
}

/// The pasteboard receives only opaque, process-local handles, never credentials or library metadata.
enum MacMusicTransfer: Codable, Sendable, Hashable, Transferable {
    case tracks(UUID)
    case queue(UUID)
    case playlistEntry(UUID)
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(contentType: .ephyrioMusicSelection) { try JSONEncoder().encode($0) } importing: { data in
            guard data.count <= 256 else { throw MacTransferError.invalid }
            return try JSONDecoder().decode(Self.self, from: data)
        }
    }
    func provider() -> NSItemProvider {
        let provider = NSItemProvider()
        let data = (try? JSONEncoder().encode(self)) ?? Data()
        provider.registerDataRepresentation(forTypeIdentifier: UTType.ephyrioMusicSelection.identifier, visibility: .ownProcess) { @Sendable completion in
            completion(data, nil)
            return nil
        }
        return provider
    }
}

enum MacTransferError: Error { case invalid, expired, noSongs, missingTarget }

@MainActor enum MacTrackSelection {
    case tracks([Track])
    case library(PagedList, indices: [Int])
    case collection(EnqueueSource)

    func resolve(using details: DetailsProvider) async throws -> [Track] {
        let songs: [Track]
        switch self {
        case .tracks(let tracks): songs = tracks
        case .collection(let source):
            switch source {
            case .tracks(let tracks): songs = tracks
            case .album(let album): songs = try await details.albumTracks(album)
            case .playlist(let playlist): songs = try await details.playlistTracks(playlist)
            case .artist(let artist): songs = try await details.artistContent(artist).topTracks
            }
        case .library(let list, let indices):
            songs = try await list.items(at: indices).compactMap(\.track)
        }
        try Task.checkCancellation()
        guard !songs.isEmpty else { throw MacTransferError.noSongs }
        return songs
    }
}

@MainActor final class MacMusicTransferStore {
    static let shared = MacMusicTransferStore()
    struct PlaylistEntryHandle {
        let playlistID: String
        let entryID: String
    }
    private struct Entry {
        let scope: String
        let selection: MacTrackSelection
        let playlistEntry: PlaylistEntryHandle?
        let expires: Date
        let isCurrent: @MainActor () -> Bool
    }
    private var entries: [UUID: Entry] = [:]
    private let now: () -> Date
    private var lastPruned = Date.distantPast
    init(now: @escaping () -> Date = Date.init) { self.now = now }

    func register(_ selection: MacTrackSelection, scope: String, isCurrent: @escaping @MainActor () -> Bool) -> MacMusicTransfer {
        .tracks(insert(selection: selection, playlistEntry: nil, scope: scope, isCurrent: isCurrent))
    }
    func registerPlaylistEntry(_ track: Track, playlistID: String, entryID: String, scope: String, isCurrent: @escaping @MainActor () -> Bool) -> MacMusicTransfer {
        .playlistEntry(insert(selection: .tracks([track]),
                              playlistEntry: PlaylistEntryHandle(playlistID: playlistID, entryID: entryID),
                              scope: scope, isCurrent: isCurrent))
    }
    private func insert(selection: MacTrackSelection, playlistEntry: PlaylistEntryHandle?, scope: String, isCurrent: @escaping @MainActor () -> Bool) -> UUID {
        let date = now()
        if date.timeIntervalSince(lastPruned) >= 1 {
            entries = entries.filter { $0.value.expires > date && $0.value.isCurrent() }
            lastPruned = date
        }
        // Native tables can provide one token per selected row. Bound retained data without silently truncating a drop.
        if entries.count >= 20_000, let oldest = entries.min(by: { $0.value.expires < $1.value.expires })?.key { entries[oldest] = nil }
        let id = UUID()
        entries[id] = Entry(scope: scope, selection: selection, playlistEntry: playlistEntry, expires: date.addingTimeInterval(300), isCurrent: isCurrent)
        return id
    }
    func take(_ id: UUID, scope: String) throws -> MacTrackSelection {
        guard let entry = entries[id], entry.scope == scope else { throw MacTransferError.invalid }
        entries[id] = nil
        guard entry.expires > now(), entry.isCurrent() else { throw MacTransferError.expired }
        return entry.selection
    }
    func takePlaylistEntry(_ id: UUID, scope: String) throws -> PlaylistEntryHandle {
        guard let entry = entries[id], entry.scope == scope, let handle = entry.playlistEntry else { throw MacTransferError.invalid }
        entries[id] = nil
        guard entry.expires > now(), entry.isCurrent() else { throw MacTransferError.expired }
        return handle
    }
    func clear() { entries = [:] }
}

struct MacTrackDragSource: ViewModifier {
    let selection: MacTrackSelection
    let workspace: MacWorkspace
    func body(content: Content) -> some View {
        content.onDrag { workspace.dragProvider(selection) }
    }
}
