import Foundation
import CryptoKit

public protocol LyricsCacheStore: Sendable {
    func load(trackID: String) -> TrackLyrics?
    func save(_ lyrics: TrackLyrics, for trackID: String)
    func clearAll()
}

/// Per-server/account disk cache for track lyrics under Caches, enabling offline lyrics viewing.
public struct FileLyricsCacheStore: LyricsCacheStore {
    public static let currentVersion = 1

    public let directoryURL: URL

    private struct Envelope: Codable {
        let version: Int
        let lyrics: TrackLyrics
    }

    public init(directoryURL: URL) {
        self.directoryURL = directoryURL
    }

    public static func standard(session: UserSession) -> Self {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return Self(directoryURL: directoryURL(serverURL: session.serverURL, userID: session.userID, baseDirectory: base))
    }

    public static func directoryURL(serverURL: URL, userID: String, baseDirectory: URL) -> URL {
        // Length-delimited identity prevents two server/account pairs from aliasing at a separator.
        let address = serverURL.absoluteString
        let identity = Data("\(address.utf8.count):\(address)\(userID)".utf8)
        let partition = SHA256.hash(data: identity).map { String(format: "%02x", $0) }.joined()
        return baseDirectory
            .appendingPathComponent("Ephyrio/Lyrics", isDirectory: true)
            .appendingPathComponent(partition, isDirectory: true)
    }

    public func fileURL(for trackID: String) -> URL {
        let digest = SHA256.hash(data: Data(trackID.utf8)).map { String(format: "%02x", $0) }.joined()
        return directoryURL.appendingPathComponent("\(digest).json")
    }

    public func load(trackID: String) -> TrackLyrics? {
        guard !trackID.isEmpty else { return nil }
        let url = fileURL(for: trackID)
        guard let data = try? Data(contentsOf: url) else { return nil }
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              envelope.version == Self.currentVersion else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        return envelope.lyrics
    }

    public func save(_ lyrics: TrackLyrics, for trackID: String) {
        guard !trackID.isEmpty, !lyrics.isEmpty else { return }
        let url = fileURL(for: trackID)
        guard let data = try? JSONEncoder().encode(Envelope(version: Self.currentVersion, lyrics: lyrics)) else { return }
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS) || os(tvOS)
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        try? data.write(to: url, options: options)
    }

    public func clearAll() {
        try? FileManager.default.removeItem(at: directoryURL)
    }
}
