import Foundation
import CryptoKit

public enum AccountScope {
    public static func key(_ session: UserSession) -> String {
        let value = session.serverURL.absoluteString + "\n" + session.serverID + "\n" + session.userID
        return SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

public enum DownloadState: String, Codable, Sendable { case queued, downloading, complete, cancelled, failed }

public enum CollectionDownloadState: Equatable, Sendable {
    case notDownloaded
    case downloading(completed: Int, total: Int)
    case partial(completed: Int, total: Int)
    case downloaded
}

/// A render-safe snapshot. Playback still checks the actual file immediately before using it.
public struct DownloadAvailability: Sendable, Equatable {
    public let tracks: [Track]
    public let trackIDs: Set<String>
    public let bytes: Int64
    public init(tracks: [Track] = [], bytes: Int64 = 0) {
        self.tracks = tracks; self.trackIDs = Set(tracks.map(\.id)); self.bytes = bytes
    }
}

public struct DownloadRecord: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let track: Track
    public var attempt: UUID
    public var state: DownloadState
    public var received: Int64
    public var expected: Int64
    public var filename: String?
    /// The container extension requested for this attempt. Kept so a quality change cannot mismatch an in-flight file.
    public var targetExtension: String?
    public var message: String?
    public let created: Date
    public init(track: Track) {
        id = UUID(); self.track = track; attempt = UUID(); state = .queued
        received = 0; expected = 0; filename = nil; targetExtension = nil; message = nil; created = Date()
    }
    public var progress: Double? { expected > 0 ? min(1, max(0, Double(received) / Double(expected))) : nil }
}

public struct DownloadCollection: Codable, Sendable, Identifiable, Equatable {
    public enum Source: Codable, Sendable, Equatable {
        case album(Album)
        case playlist(Playlist)
        case artist(Artist)
    }
    public let source: Source
    public let tracks: [Track]
    public var id: String {
        switch source {
        case .album(let a): "album-" + a.id
        case .playlist(let p): "playlist-" + p.id
        case .artist(let a): "artist-" + a.id
        }
    }
    public var title: String {
        switch source {
        case .album(let a): a.title
        case .playlist(let p): p.name
        case .artist(let a): a.name
        }
    }
    public init(source: Source, tracks: [Track]) { self.source = source; self.tracks = tracks }
}

struct DownloadManifest: Codable, Sendable {
    var version = 1
    var records: [DownloadRecord] = []
    var collections: [DownloadCollection] = []
}

public enum DownloadEvent: Sendable {
    case progress(UUID, received: Int64, expected: Int64)
    case staged(UUID, URL, bytes: Int64)
    case failed(UUID, unauthorized: Bool, retryable: Bool = false, retryAfter: String? = nil)
    case finishedBackgroundEvents
}

public struct DownloadTaskInfo: Sendable {
    public let attempt: UUID?
    public init(attempt: UUID?) { self.attempt = attempt }
}

public protocol DownloadTransport: Sendable {
    func setEvents(_ callback: @escaping @Sendable (DownloadEvent) -> Void)
    func start(_ request: URLRequest, attempt: UUID)
    func resume(_ attempt: UUID)
    func cancel(_ attempt: UUID)
    func tasks() async -> [DownloadTaskInfo]
}

/// Original files when AVPlayer supports the container; otherwise a finite progressive MP3, never an HLS playlist.
public enum DownloadRequest {
    static let supportedExtensions = ["mp3", "aac", "m4a", "m4b", "flac", "alac", "wav"]

    /// Transcoded downloads are always MP3; original downloads keep a supported container or fall back to MP3.
    public static func fileExtension(for track: Track, quality: StreamQuality = .original) -> String {
        guard quality == .original else { return "mp3" }
        let container = (track.container ?? "").lowercased()
        return supportedExtensions.contains(container) ? container : "mp3"
    }
    public static func make(track: Track, session: UserSession, client: ClientInfo, quality: StreamQuality = .original) -> URLRequest? {
        guard !track.id.isEmpty else { return nil }
        let reader = AuthenticatedRequester(session: session, client: client, urlSession: .shared)
        let ext = fileExtension(for: track, quality: quality)
        let original = quality == .original && (track.container ?? "").lowercased() == ext
        let path = original ? "/Items/\(URLEncoding.component(track.id))/Download" : "/Audio/\(URLEncoding.component(track.id))/stream.mp3"
        let bitrate = quality.maxBitrate ?? 320_000
        let query: [(String, String)] = original ? [] : [
            ("UserId", session.userID), ("DeviceId", client.deviceId), ("AudioCodec", "mp3"),
            ("AudioBitRate", String(bitrate)), ("Static", "false")]
        guard let url = reader.url(path: path, query: query) else { return nil }
        var request = reader.request(url: url, method: "GET")
        request.setValue("audio/*, application/octet-stream", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 60
        return request
    }
}
