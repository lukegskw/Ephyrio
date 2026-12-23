import Foundation
import CryptoKit

public protocol HomeSnapshotStore: Sendable {
    func load() -> HomeSnapshot?
    func save(_ snapshot: HomeSnapshot)
    func clear()
}

/// Disposable, per-server/account Home metadata. The full SwiftData library cache remains P6.3.
public struct FileHomeSnapshotStore: HomeSnapshotStore {
    public let fileURL: URL
    private struct Envelope: Codable {
        let version: Int
        let snapshot: HomeSnapshot
    }

    public init(fileURL: URL) { self.fileURL = fileURL }

    public static func standard(session: UserSession) -> Self {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return Self(fileURL: fileURL(serverURL: session.serverURL, userID: session.userID, directory: base))
    }

    public static func standard(session: UserSession, scope: String) -> Self {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let partition = SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
        return Self(fileURL: base.appendingPathComponent("Ephyrio/Home", isDirectory: true)
            .appendingPathComponent("\(partition).json"))
    }

    public static func fileURL(serverURL: URL, userID: String, directory: URL) -> URL {
        // Length-delimited identity: two different server/account pairs cannot alias at a separator.
        let address = serverURL.absoluteString
        let identity = Data("\(address.utf8.count):\(address)\(userID)".utf8)
        let partition = SHA256.hash(data: identity).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent("Ephyrio/Home", isDirectory: true)
            .appendingPathComponent("\(partition).json")
    }

    public func load() -> HomeSnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        guard let value = try? JSONDecoder().decode(Envelope.self, from: data), value.version == 2 else {
            clear()
            return nil
        }
        return value.snapshot
    }

    public func save(_ snapshot: HomeSnapshot) {
        guard let data = try? JSONEncoder().encode(Envelope(version: 2, snapshot: snapshot)) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS) || os(tvOS)
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        try? data.write(to: fileURL, options: options)
    }

    public func clear() { try? FileManager.default.removeItem(at: fileURL) }
}
