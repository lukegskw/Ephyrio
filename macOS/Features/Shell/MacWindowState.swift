import Foundation
import JellyCore

/// Persist only browsing metadata. Queue/audio restoration belongs to the existing process-wide persister.
struct MacWindowState: Codable {
    enum Route: Codable {
        case album(Album), artist(Artist), playlist(Playlist), genre(Genre)
        case library(LibraryKind, LibrarySort, Bool, String?, String)
        @MainActor init?(_ route: MacRoute) {
            switch route {
            case .item(.album(let value)): self = .album(value)
            case .item(.artist(let value)): self = .artist(value)
            case .item(.playlist(let value)): self = .playlist(value)
            case .item(.genre(let value)): self = .genre(value)
            case .item(.track): return nil
            case .library(let content, let title): self = .library(content.kind, content.sort, content.favoritesOnly, content.genreID, title)
            }
        }
        @MainActor var route: MacRoute {
            switch self {
            case .album(let value): .item(.album(value))
            case .artist(let value): .item(.artist(value))
            case .playlist(let value): .item(.playlist(value))
            case .genre(let value): .item(.genre(value))
            case .library(let kind, let sort, let favorites, let genre, let title):
                .library(LibraryContent(kind: kind, sort: sort, favoritesOnly: favorites, genreID: genre), title: title)
            }
        }
    }
    let version: Int
    let account: String
    let destination: String
    let path: [Route]
    let showsQueue: Bool
    let showsSidebar: Bool
    let sorts: [LibraryKind: LibrarySort]

    @MainActor init(workspace: MacWorkspace, showsSidebar: Bool) {
        version = 1; account = workspace.context.accountScope
        destination = (workspace.selection ?? .home).rawValue
        path = workspace.path.suffix(20).compactMap(Route.init)
        showsQueue = workspace.showsQueue
        self.showsSidebar = showsSidebar
        sorts = workspace.sorts
    }
    func encoded() -> String { (try? JSONEncoder().encode(self).base64EncodedString()) ?? "" }
    static func decode(_ value: String, account: String) -> Self? {
        guard value.utf8.count <= 262_144, let data = Data(base64Encoded: value),
              let state = try? JSONDecoder().decode(Self.self, from: data),
              state.version == 1, state.account == account, state.path.count <= 20,
              MacDestination(rawValue: state.destination) != nil else { return nil }
        return state
    }
    @MainActor func restore(to workspace: MacWorkspace) {
        workspace.selection = MacDestination(rawValue: destination) ?? .home
        workspace.path = path.map(\.route)
        workspace.showsQueue = showsQueue
        workspace.sorts = sorts
    }
}
