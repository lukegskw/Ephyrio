import Foundation
import SwiftData

@Model final class LibraryCacheRow {
    @Attribute(.unique) var key: String
    var scope: String
    var category: String
    var payload: Data
    var saved: Date
    init(key: String, scope: String, category: String, payload: Data, saved: Date) {
        self.key = key; self.scope = scope; self.category = category; self.payload = payload; self.saved = saved
    }
}

struct CachedPayload: Sendable { let data: Data; let saved: Date }
public struct LibrarySyncEntry: Codable, Sendable {
    public let entry: LibraryEntry
    public let sortName: String
    public let created: Date?
    public init(entry: LibraryEntry, sortName: String? = nil, created: Date? = nil) {
        self.entry = entry; self.sortName = sortName ?? entry.name; self.created = created
    }
}
public struct LibrarySyncPage: Sendable {
    public let items: [LibrarySyncEntry]
    public let rawCount: Int
    public let total: Int
    public init(items: [LibrarySyncEntry], rawCount: Int, total: Int) { self.items = items; self.rawCount = rawCount; self.total = total }
}
struct LibrarySyncStamp: Codable, Sendable { var date: Date; var fullDate: Date; var incrementalUnsupported: Bool }

/// Created off the main actor. No SwiftData models or contexts cross its executor boundary.
@ModelActor public actor LibraryCacheStore {
    public static func open(url: URL? = nil, inMemory: Bool = false) throws -> LibraryCacheStore {
        let configuration: ModelConfiguration
        if inMemory { configuration = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none) }
        else {
            let location = url ?? standardURL
            try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            var directory = location.deletingLastPathComponent(); var values = URLResourceValues(); values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            configuration = ModelConfiguration(url: location, cloudKitDatabase: .none)
        }
        return LibraryCacheStore(modelContainer: try ModelContainer(for: LibraryCacheRow.self, configurations: configuration))
    }
    public static var standardURL: URL {
        #if os(tvOS)
        let kind: FileManager.SearchPathDirectory = .cachesDirectory
        #else
        let kind: FileManager.SearchPathDirectory = .applicationSupportDirectory
        #endif
        return FileManager.default.urls(for: kind, in: .userDomainMask)[0].appendingPathComponent("JellyBeat/Metadata/library-v1.store")
    }
    func read(scope: String, key: String) throws -> CachedPayload? {
        let fullKey = scope + ":" + key
        var query = FetchDescriptor<LibraryCacheRow>(predicate: #Predicate { $0.key == fullKey })
        query.fetchLimit = 1
        return try modelContext.fetch(query).first.map { CachedPayload(data: $0.payload, saved: $0.saved) }
    }
    func values(scope: String, category: String) throws -> [Data] {
        try modelContext.fetch(FetchDescriptor<LibraryCacheRow>(predicate: #Predicate { $0.scope == scope && $0.category == category })).map(\.payload)
    }
    private func put(scope: String, key: String, category: String, data: Data, date: Date) throws {
        let fullKey = scope + ":" + key
        var query = FetchDescriptor<LibraryCacheRow>(predicate: #Predicate { $0.key == fullKey }); query.fetchLimit = 1
        if let row = try modelContext.fetch(query).first { row.payload = data; row.saved = date }
        else { modelContext.insert(LibraryCacheRow(key: fullKey, scope: scope, category: category, payload: data, saved: date)) }
    }
    func write(scope: String, key: String, category: String = "query", data: Data, date: Date) throws {
        do {
            try put(scope: scope, key: key, category: category, data: data, date: date)
            try modelContext.save()
            var query = FetchDescriptor<LibraryCacheRow>(predicate: #Predicate { $0.scope == scope && $0.category == category }, sortBy: [SortDescriptor(\.saved, order: .reverse)])
            query.includePendingChanges = false
            query.fetchOffset = 256
            for old in try modelContext.fetch(query) { modelContext.delete(old) }
            try modelContext.save()
        }
        catch { modelContext.rollback(); throw error }
    }
    func stamp(scope: String, kind: LibraryKind) throws -> LibrarySyncStamp? {
        try read(scope: scope, key: "stamp." + kind.rawValue).map { try JSONDecoder().decode(LibrarySyncStamp.self, from: $0.data) }
    }
    /// A completed scan is committed with its watermark. Interrupted scans never prune or advance the watermark.
    func apply(scope: String, kind: LibraryKind, entries: [LibrarySyncEntry], full: Bool, stamp: LibrarySyncStamp) throws {
        let category = "catalog." + kind.rawValue
        do {
            let previous = try modelContext.fetch(FetchDescriptor<LibraryCacheRow>(predicate: #Predicate { $0.scope == scope && $0.category == category }))
            let existing = Dictionary(uniqueKeysWithValues: previous.map { ($0.key, $0) })
            if full { previous.forEach { modelContext.delete($0) } }
            for entry in entries {
                let key = scope + ":" + category + "." + entry.entry.id
                let data = try JSONEncoder().encode(entry)
                if !full, let row = existing[key] { row.payload = data; row.saved = stamp.date }
                else { modelContext.insert(LibraryCacheRow(key: key, scope: scope, category: category, payload: data, saved: stamp.date)) }
            }
            try delete(scope: scope, category: "page")
            try put(scope: scope, key: "stamp." + kind.rawValue, category: "stamp", data: JSONEncoder().encode(stamp), date: stamp.date)
            try modelContext.save()
        } catch { modelContext.rollback(); throw error }
    }
    private func delete(scope: String, category: String) throws {
        for row in try modelContext.fetch(FetchDescriptor<LibraryCacheRow>(predicate: #Predicate { $0.scope == scope && $0.category == category })) { modelContext.delete(row) }
    }
    func recordFavorite(scope: String, id: String, wanted: Bool) throws {
        do {
            for row in try modelContext.fetch(FetchDescriptor<LibraryCacheRow>(predicate: #Predicate { $0.scope == scope })) where row.category.hasPrefix("catalog.") {
                let old = try JSONDecoder().decode(LibrarySyncEntry.self, from: row.payload)
                if old.entry.rawID == id {
                    row.payload = try JSONEncoder().encode(LibrarySyncEntry(entry: old.entry.settingFavorite(wanted), sortName: old.sortName, created: old.created))
                }
            }
            try delete(scope: scope, category: "query"); try delete(scope: scope, category: "page"); try modelContext.save()
        } catch { modelContext.rollback(); throw error }
    }
    func invalidateCatalog(scope: String, kind: LibraryKind) throws {
        try delete(scope: scope, category: "catalog." + kind.rawValue)
        let key = scope + ":stamp." + kind.rawValue
        for row in try modelContext.fetch(FetchDescriptor<LibraryCacheRow>(predicate: #Predicate { $0.key == key })) { modelContext.delete(row) }
        try modelContext.save()
    }
    func invalidateQueries(scope: String) throws {
        try delete(scope: scope, category: "query"); try delete(scope: scope, category: "page"); try modelContext.save()
    }
    public func clear(scope: String) throws {
        for row in try modelContext.fetch(FetchDescriptor<LibraryCacheRow>(predicate: #Predicate { $0.scope == scope })) { modelContext.delete(row) }
        try modelContext.save()
    }
}
