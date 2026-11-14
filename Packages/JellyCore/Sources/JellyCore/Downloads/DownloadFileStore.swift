import Foundation

/// No URL, header or credential is persisted. All filenames are generated locally and validated on read.
public struct DownloadFileStore: Sendable {
    public let root: URL
    public init(root: URL) { self.root = root }
    public static var standard: Self {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return Self(root: base.appendingPathComponent("JellyBeat/Downloads", isDirectory: true))
    }
    func folder(_ scope: String) -> URL { root.appendingPathComponent(scope, isDirectory: true) }
    func load(_ scope: String) throws -> DownloadManifest {
        let url = folder(scope).appendingPathComponent("manifest.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return DownloadManifest() }
        let value = try JSONDecoder().decode(DownloadManifest.self, from: Data(contentsOf: url))
        guard value.version == 1 else { throw CocoaError(.fileReadCorruptFile) }
        return value
    }
    func save(_ manifest: DownloadManifest, scope: String) throws {
        let directory = folder(scope)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var resource = URLResourceValues(); resource.isExcludedFromBackup = true
        var writable = directory; try writable.setResourceValues(resource)
        let data = try JSONEncoder().encode(manifest)
        #if os(iOS)
        try data.write(to: directory.appendingPathComponent("manifest.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: directory.appendingPathComponent("manifest.json"), options: .atomic)
        #endif
    }
    public func file(_ record: DownloadRecord, scope: String) -> URL? {
        guard record.state == .complete, let name = record.filename, valid(name) else { return nil }
        let url = folder(scope).appendingPathComponent(name)
        guard let size = try? FileManager.default.attributesOfItem(atPath: url.path),
              size[.type] as? FileAttributeType == .typeRegular, (size[.size] as? NSNumber)?.int64Value == record.received, record.received > 0 else { return nil }
        return url
    }
    func install(_ temporary: URL, record: DownloadRecord, scope: String) throws -> String {
        let name = record.attempt.uuidString + "." + DownloadRequest.fileExtension(for: record.track)
        let directory = folder(scope)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let target = directory.appendingPathComponent(name)
        try FileManager.default.moveItem(at: temporary, to: target)
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: target.path)
        #endif
        return name
    }
    func remove(_ record: DownloadRecord, scope: String) throws {
        if let name = record.filename, valid(name) {
            let url = folder(scope).appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        }
    }
    func valid(_ filename: String) -> Bool {
        let pieces = filename.split(separator: ".")
        return pieces.count == 2 && UUID(uuidString: String(pieces[0])) != nil
            && ["mp3", "aac", "m4a", "m4b", "flac", "alac", "wav"].contains(String(pieces[1]))
    }
    public func clear(scope: String) throws {
        let directory = folder(scope)
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
    }
}
