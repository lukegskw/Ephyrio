import Foundation
import Observation

public struct MusicLibrary: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public protocol MusicLibraryFilterStore: Sendable {
    func selectedLibraryID(forScope scope: String) -> String?
    func setSelectedLibraryID(_ libraryID: String?, forScope scope: String)
}

public struct UserDefaultsMusicLibraryFilterStore: MusicLibraryFilterStore {
    private nonisolated(unsafe) let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private func key(forScope scope: String) -> String {
        "musicLibraryFilter.v1." + scope
    }

    public func selectedLibraryID(forScope scope: String) -> String? {
        defaults.string(forKey: key(forScope: scope))
    }

    public func setSelectedLibraryID(_ libraryID: String?, forScope scope: String) {
        let key = key(forScope: scope)
        if let libraryID, !libraryID.isEmpty {
            defaults.set(libraryID, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}

public final class InMemoryMusicLibraryFilterStore: MusicLibraryFilterStore, @unchecked Sendable {
    private let lock = NSLock()
    private var selections: [String: String] = [:]

    public init() {}

    public func selectedLibraryID(forScope scope: String) -> String? {
        lock.withLock { selections[scope] }
    }

    public func setSelectedLibraryID(_ libraryID: String?, forScope scope: String) {
        lock.withLock {
            if let libraryID, !libraryID.isEmpty {
                selections[scope] = libraryID
            } else {
                selections[scope] = nil
            }
        }
    }
}

@MainActor @Observable
public final class MusicLibraryFilterModel {
    public private(set) var libraries: [MusicLibrary] = []
    public private(set) var selectedLibraryID: String?
    public private(set) var isLoading = false
    @ObservationIgnored public var onSelectionChanged: (@MainActor (String?) -> Void)?

    @ObservationIgnored private let scope: String
    @ObservationIgnored private let store: any MusicLibraryFilterStore

    public init(scope: String, store: any MusicLibraryFilterStore) {
        self.scope = scope
        self.store = store
        self.selectedLibraryID = Self.normalized(store.selectedLibraryID(forScope: scope))
    }

    private static func normalized(_ libraryID: String?) -> String? {
        guard let libraryID, !libraryID.isEmpty else { return nil }
        return libraryID
    }

    public func load(using fetch: @Sendable () async throws -> [MusicLibrary]) async {
        isLoading = true
        defer { isLoading = false }
        guard let loaded = try? await fetch() else { return }
        libraries = loaded
        guard let current = selectedLibraryID, !loaded.isEmpty, !loaded.contains(where: { $0.id == current }) else { return }
        selectedLibraryID = nil
        store.setSelectedLibraryID(nil, forScope: scope)
        onSelectionChanged?(nil)
    }

    public func select(_ libraryID: String?) {
        let normalized = Self.normalized(libraryID)
        guard normalized != selectedLibraryID else { return }
        selectedLibraryID = normalized
        store.setSelectedLibraryID(normalized, forScope: scope)
        onSelectionChanged?(normalized)
    }
}
