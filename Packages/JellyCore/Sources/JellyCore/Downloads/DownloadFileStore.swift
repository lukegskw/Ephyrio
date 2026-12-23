import Foundation

/// No URL, header or credential is persisted. All filenames are generated locally and validated on read.
public struct DownloadFileStore: Sendable {
    public let root: URL
    public init(root: URL) { self.root = root }
    public static var standard: Self {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return Self(root: base.appendingPathComponent("Ephyrio/Downloads", isDirectory: true))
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
    /// The extension this download attempt asked for, falling back to the track's container for older manifests.
    private func expectedExtension(for record: DownloadRecord) -> String {
        if let target = record.targetExtension?.lowercased(), !target.isEmpty,
           DownloadRequest.supportedExtensions.contains(target) {
            return target
        }
        return DownloadRequest.fileExtension(for: record.track)
    }
    /// URLSession temporary names carry no container hint. AVURLAsset requires it even for valid WAV/M4A bytes.
    /// Keep the attempt prefix so interrupted validation remains recoverable on the next launch.
    func prepareForValidation(_ temporary: URL, record: DownloadRecord) throws -> URL {
        let ext = expectedExtension(for: record)
        guard temporary.pathExtension.lowercased() != ext else { return temporary }
        let typed = temporary.appendingPathExtension(ext)
        try FileManager.default.moveItem(at: temporary, to: typed)
        return typed
    }
    func install(_ temporary: URL, record: DownloadRecord, scope: String) throws -> String {
        let name = record.attempt.uuidString + "." + expectedExtension(for: record)
        let directory = folder(scope)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let target = directory.appendingPathComponent(name)
        if temporary.standardizedFileURL != target.standardizedFileURL {
            if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
            try FileManager.default.moveItem(at: temporary, to: target)
        }
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: target.path)
        #endif
        return name
    }
    /// Recover the short crash windows between delegate delivery, installation and manifest persistence.
    func recoveryEvents(_ records: [DownloadRecord], scope: String) -> [DownloadEvent] {
        let active = records.filter { $0.state == .queued || $0.state == .downloading }
        let incoming = (try? FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("incoming"), includingPropertiesForKeys: nil)) ?? []
        let attempts = Set(active.map { $0.attempt.uuidString })
        for url in incoming where !attempts.contains(String(url.lastPathComponent.split(separator: "_").first ?? "")) {
            try? FileManager.default.removeItem(at: url)
        }
        var result: [DownloadEvent] = []
        for record in active {
            let installed = folder(scope).appendingPathComponent(record.attempt.uuidString + "." + expectedExtension(for: record))
            let candidates = [installed] + incoming.filter { $0.lastPathComponent.hasPrefix(record.attempt.uuidString + "_") }
            for url in candidates {
                guard let values = try? FileManager.default.attributesOfItem(atPath: url.path),
                      values[.type] as? FileAttributeType == .typeRegular,
                      let bytes = (values[.size] as? NSNumber)?.int64Value, bytes > 0 else { continue }
                result.append(.staged(record.attempt, url, bytes: bytes))
            }
        }
        return result
    }
    func removeIncomplete(_ record: DownloadRecord, scope: String) {
        guard record.state != .complete else { return }
        let incoming = (try? FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("incoming"), includingPropertiesForKeys: nil)) ?? []
        for url in incoming where url.lastPathComponent.hasPrefix(record.attempt.uuidString + "_") { try? FileManager.default.removeItem(at: url) }
        let installed = folder(scope).appendingPathComponent(record.attempt.uuidString + "." + expectedExtension(for: record))
        try? FileManager.default.removeItem(at: installed)
    }
    /// Published audio is removed only by explicit storage actions, never by an obsolete delivery callback.
    func discardStaging(_ url: URL) {
        if url.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL == root.standardizedFileURL,
           valid(url.lastPathComponent) { return }
        try? FileManager.default.removeItem(at: url)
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
