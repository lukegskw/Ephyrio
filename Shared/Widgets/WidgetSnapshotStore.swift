#if os(iOS)
import CryptoKit
import Foundation

struct WidgetSnapshotStore: Sendable {
    static let standard = WidgetSnapshotStore()

    let root: URL

    init(root: URL? = nil) {
        self.root = root ?? Self.defaultRoot()
    }

    func load() -> WidgetNowPlayingSnapshot {
        guard let data = try? Data(contentsOf: snapshotURL),
              let snapshot = try? JSONDecoder().decode(WidgetNowPlayingSnapshot.self, from: data) else {
            return .empty(isSignedIn: false)
        }
        return snapshot
    }

    func save(_ snapshot: WidgetNowPlayingSnapshot) {
        createDirectoryIfNeeded()
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: snapshotURL, options: .atomic)
    }

    func saveArtwork(_ jpegData: Data, forTrackID trackID: String) -> String? {
        let digest = SHA256.hash(data: Data(trackID.utf8)).map { String(format: "%02x", $0) }.joined()
        let fileName = "artwork-\(digest.prefix(16)).jpg"
        createDirectoryIfNeeded()
        do {
            try jpegData.write(to: root.appendingPathComponent(fileName, isDirectory: false), options: .atomic)
        } catch {
            return nil
        }
        pruneArtwork(keeping: fileName)
        return fileName
    }

    func artworkURL(named fileName: String?) -> URL? {
        guard let fileName,
              fileName.hasPrefix("artwork-"),
              fileName.hasSuffix(".jpg"),
              !fileName.contains("/"),
              !fileName.contains("..") else {
            return nil
        }
        let url = root.appendingPathComponent(fileName, isDirectory: false)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            return nil
        }
        return url
    }

    func clear() {
        try? FileManager.default.removeItem(at: snapshotURL)
        pruneArtwork(keeping: nil)
    }

    private static func defaultRoot() -> URL {
        if let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WidgetAppGroup.identifier) {
            return container.appendingPathComponent("Widget", isDirectory: true)
        }
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("EphyrioWidgetFallback", isDirectory: true)
    }

    private var snapshotURL: URL {
        root.appendingPathComponent("snapshot.json", isDirectory: false)
    }

    private func createDirectoryIfNeeded() {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    private func pruneArtwork(keeping fileName: String?) {
        let files = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for file in files where isArtworkFile(file.lastPathComponent) && file.lastPathComponent != fileName {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func isArtworkFile(_ name: String) -> Bool {
        name.hasPrefix("artwork-") && name.hasSuffix(".jpg")
    }
}
#endif
