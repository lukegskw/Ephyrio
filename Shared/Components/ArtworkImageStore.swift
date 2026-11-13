import Foundation
import SwiftUI
import JellyCore
import CryptoKit
import ImageIO
#if canImport(UIKit)
import UIKit
private typealias PlatformArtwork = UIImage
#elseif canImport(AppKit)
import AppKit
private typealias PlatformArtwork = NSImage
#endif

/// A session-scoped, bounded cache of decoded images. No token is put in a URL or a cache key.
/// Concurrent views share a download. Disappearing rows do not cancel a download another row still needs.
@MainActor
final class ArtworkImageStore {
    typealias Load = @MainActor (ImageRef, Int) async -> Data?

    private struct Key: Hashable {
        let image: ImageRef
        let width: Int
    }

    private final class CacheKey: NSObject {
        let value: Key
        init(_ value: Key) { self.value = value }
        override var hash: Int { value.hashValue }
        override func isEqual(_ object: Any?) -> Bool { (object as? CacheKey)?.value == value }
    }

    private let cache = NSCache<CacheKey, PlatformArtwork>()
    private var requests: [Key: Task<PlatformArtwork?, Never>] = [:]
    private var washes: [Key: DominantColor.RGB] = [:]
    private let load: Load
    private var generation = 0
    /// The HTTP disk cache behind this account's downloads, when the store made its own (not in previews).
    private var diskCache: URLCache?

    init(load: @escaping Load) {
        self.load = load
        cache.totalCostLimit = 32 * 1_024 * 1_024
        cache.countLimit = 200
    }

    convenience init(session: UserSession, client: ClientInfo) {
        // Give the HTTP cache a large disk allowance, partitioned by server/account. The directory contains no
        // token or readable account details. Cache freshness (including the image tag) remains server-controlled.
        let identity = Data("\(session.serverURL.absoluteString)\n\(session.userID)".utf8)
        let partition = SHA256.hash(data: identity).map { String(format: "%02x", $0) }.joined()
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 16 * 1_024 * 1_024, diskCapacity: 256 * 1_024 * 1_024,
                                          diskPath: "JellyBeatArtwork/\(partition)")
        let loader = ArtworkLoader(session: session, client: client, urlSession: URLSession(configuration: configuration))
        let urlCache = configuration.urlCache
        self.init { image, width in await loader.data(for: image, width: width) }
        diskCache = urlCache
    }

    func image(for image: ImageRef, width: Int) async -> Image? {
        await decodedImage(for: image, width: width).map(Self.viewImage)
    }

    #if canImport(UIKit)
    /// CarPlay uses the same decoded covers and in-flight downloads as the phone's SwiftUI views.
    func uiImage(for image: ImageRef, width: Int) async -> UIImage? {
        await decodedImage(for: image, width: width)
    }
    #endif

    private func decodedImage(for image: ImageRef, width: Int) async -> PlatformArtwork? {
        let key = Key(image: image, width: min(max(width, 1), 1_600))
        if let cached = cache.object(forKey: CacheKey(key)) { return cached }

        let request: Task<PlatformArtwork?, Never>
        if let existing = requests[key] {
            request = existing
        } else {
            let currentGeneration = generation
            request = Task { [load] in
                guard let data = await load(key.image, key.width), !Task.isCancelled,
                      let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: key.width
                      ] as CFDictionary) else { return nil }
                #if canImport(UIKit)
                let decoded = UIImage(cgImage: thumbnail)
                #elseif canImport(AppKit)
                let decoded = NSImage(cgImage: thumbnail, size: CGSize(width: thumbnail.width, height: thumbnail.height))
                #endif
                // A late result must never refill a cache that was cleared during sign-out.
                guard generation == currentGeneration else { return nil }
                let cost = thumbnail.bytesPerRow * thumbnail.height
                cache.setObject(decoded, forKey: CacheKey(key), cost: cost)
                return decoded
            }
            requests[key] = request
        }
        let result = await request.value
        // clear() may have cancelled this request and a new request may now occupy the same key.
        if requests[key] == request { requests[key] = nil }
        return result
    }

    /// The wash colour of a cover (see `DominantColor`), computed once per cover from the already decoded image, so it
    /// costs no extra download when the cover is on screen. Nil while the cover is unavailable.
    func washColor(for image: ImageRef, width: Int) async -> DominantColor.RGB? {
        let key = Key(image: image, width: min(max(width, 1), 1_600))
        if let known = washes[key] { return known }
        let generationAtStart = generation
        guard await self.image(for: image, width: width) != nil,
              let decoded = cache.object(forKey: CacheKey(key)) else { return nil }
        #if canImport(UIKit)
        let cgImage = decoded.cgImage
        #elseif canImport(AppKit)
        let cgImage = decoded.cgImage(forProposedRect: nil, context: nil, hints: nil)
        #endif
        guard let cgImage, let average = DominantColor.average(of: cgImage), generation == generationAtStart else { return nil }
        let wash = DominantColor.wash(average)
        washes[key] = wash
        return wash
    }

    func cachedImage(for image: ImageRef, width: Int) -> Image? {
        let key = Key(image: image, width: min(max(width, 1), 1_600))
        return cache.object(forKey: CacheKey(key)).map(Self.viewImage)
    }

    /// Bytes the disk cache holds.
    var diskBytes: Int { diskCache?.currentDiskUsage ?? 0 }

    /// "Clear cache" in Settings: everything in memory and on disk. (Signing out only empties memory; the disk cache is
    /// partitioned by account.)
    func clearAll() {
        clear()
        diskCache?.removeAllCachedResponses()
    }

    func clear() {
        generation += 1
        requests.values.forEach { $0.cancel() }
        requests.removeAll()
        washes.removeAll()
        cache.removeAllObjects()
    }

    private static func viewImage(_ image: PlatformArtwork) -> Image {
        #if canImport(UIKit)
        Image(uiImage: image)
        #elseif canImport(AppKit)
        Image(nsImage: image)
        #endif
    }
}

private struct ArtworkStoreKey: EnvironmentKey {
    static let defaultValue: ArtworkImageStore? = nil
}

extension EnvironmentValues {
    var artworkStore: ArtworkImageStore? {
        get { self[ArtworkStoreKey.self] }
        set { self[ArtworkStoreKey.self] = newValue }
    }
}
