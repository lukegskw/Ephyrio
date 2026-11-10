import Foundation

/// Builds the URL of an item's primary image. The URL carries no token: fetch it with the `Authorization` header
/// (`ArtworkLoader`), so image URLs are safe to cache and to log.
public struct ImageURLBuilder: Sendable {
    public let serverURL: URL

    public init(serverURL: URL) {
        self.serverURL = serverURL
    }

    /// `width` is the pixel width the server should resize to (it keeps the aspect ratio); `tag` busts caches.
    public func url(for image: ImageRef, width: Int = 600, quality: Int = 90) -> URL? {
        guard !image.itemID.isEmpty, var components = URLComponents(url: serverURL, resolvingAgainstBaseURL: false) else { return nil }
        var basePath = components.percentEncodedPath
        while basePath.hasSuffix("/") { basePath.removeLast() }
        components.percentEncodedPath = "\(basePath)/Items/\(URLEncoding.component(image.itemID))/Images/Primary"

        var query = ["fillWidth=\(max(width, 1))", "quality=\(min(max(quality, 1), 100))"]
        if let tag = image.tag, !tag.isEmpty { query.append("tag=\(URLEncoding.component(tag))") }
        components.percentEncodedQuery = query.joined(separator: "&")
        return components.url
    }
}
