import Foundation

/// Builds the audio stream URL for a track using Jellyfin's *universal* endpoint, which direct-plays what the
/// player supports and otherwise transcodes (HLS/AAC) at the requested bitrate.
///
/// The access token travels in the URL because `AVPlayer` cannot easily send headers. The parameter is named
/// `ApiKey`, not `api_key`: a real Jellyfin 12.4.0 server answers 401 to `api_key` on `/Audio/{id}/universal`
/// (while `ApiKey` and the `Authorization` header work), found by the live diagnostic in P2.2.
/// **Never log or display these URLs**; use `redacted(_:)` when a URL must appear in a log.
public struct StreamURLBuilder: Sendable {
    /// Containers `AVPlayer` plays directly. Opus and WebM are deliberately absent: `AVPlayer` support is not
    /// reliable, so the server transcodes those files to AAC. Revisit with a real-device test (P2.2).
    static let directPlayContainers = ["mp3", "aac", "m4a", "m4b", "flac", "alac", "wav"]
    /// Cast Default Media Receiver audio containers; fallback transcodes to progressive MP3 over HTTP.
    static let castDirectPlayContainers = ["mp3", "aac", "m4a", "flac", "wav"]

    public let serverURL: URL
    public let userID: String
    public let deviceID: String
    private let accessToken: String

    public init(serverURL: URL, userID: String, deviceID: String, accessToken: String) {
        self.serverURL = serverURL
        self.userID = userID
        self.deviceID = deviceID
        self.accessToken = accessToken
    }

    public init(session: UserSession, deviceID: String) {
        self.init(serverURL: session.serverURL, userID: session.userID, deviceID: deviceID, accessToken: session.accessToken)
    }

    /// `nil` only if `trackID` is empty or the server URL cannot be turned into a request URL.
    /// `preferProgressiveTranscode` swaps the HLS/TS/AAC fallback for progressive MP3 over HTTP, which `AVFoundation`
    /// can attach a `MTAudioProcessingTap` to (used when the equalizer is on).
    public func url(forTrack trackID: String, quality: StreamQuality = .original,
                    preferProgressiveTranscode: Bool = false) -> URL? {
        buildUniversalURL(
            trackID: trackID,
            containers: Self.directPlayContainers,
            transcodingContainer: preferProgressiveTranscode ? "mp3" : "ts",
            transcodingProtocol: preferProgressiveTranscode ? "http" : "hls",
            audioCodec: preferProgressiveTranscode ? "mp3" : "aac",
            quality: quality
        )
    }

    /// Builds a Chromecast-compatible stream URL using progressive MP3 fallback instead of HLS/TS.
    public func castURL(forTrack trackID: String, quality: StreamQuality = .original) -> URL? {
        buildUniversalURL(
            trackID: trackID,
            containers: Self.castDirectPlayContainers,
            transcodingContainer: "mp3",
            transcodingProtocol: "http",
            audioCodec: "mp3",
            quality: quality
        )
    }

    private func buildUniversalURL(
        trackID: String,
        containers: [String],
        transcodingContainer: String,
        transcodingProtocol: String,
        audioCodec: String,
        quality: StreamQuality
    ) -> URL? {
        guard !trackID.isEmpty, var components = URLComponents(url: serverURL, resolvingAgainstBaseURL: false) else { return nil }

        var basePath = components.percentEncodedPath
        while basePath.hasSuffix("/") { basePath.removeLast() }
        // A "/" inside an id must not add path segments.
        components.percentEncodedPath = "\(basePath)/Audio/\(URLEncoding.component(trackID))/universal"

        var query: [(String, String)] = [
            ("UserId", userID),
            ("DeviceId", deviceID),
            ("Container", containers.joined(separator: ",")),
            ("TranscodingContainer", transcodingContainer),
            ("TranscodingProtocol", transcodingProtocol),
            ("AudioCodec", audioCodec),
        ]
        if let bitrate = quality.maxBitrate { query.append(("MaxStreamingBitrate", String(bitrate))) }
        query.append(("ApiKey", accessToken))

        // Encoded by hand: URLQueryItem leaves "+" and "&" in values untouched, which would corrupt such a token.
        components.percentEncodedQuery = query
            .map { "\($0.0)=\(URLEncoding.component($0.1, keeping: $0.0 == "Container" ? "," : ""))" }
            .joined(separator: "&")
        return components.url
    }

    /// What the dashboard should say about this track: untouched file in a format the player takes as is, or a
    /// transcode. An estimate (the server decides in the end): a capped bitrate is reported as a transcode.
    public static func playMethod(for track: Track, quality: StreamQuality) -> ReportedPlayMethod {
        guard quality == .original, let container = track.container?.lowercased() else { return .transcode }
        return directPlayContainers.contains(container) ? .directPlay : .transcode
    }

    /// The URL as text with the access token hidden, safe for logs.
    public static func redacted(_ url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return "<invalid url>" }
        components.queryItems = components.queryItems?.map {
            ["api_key", "apikey"].contains($0.name.lowercased()) ? URLQueryItem(name: $0.name, value: "REDACTED") : $0
        }
        return components.string ?? "<invalid url>"
    }
}
