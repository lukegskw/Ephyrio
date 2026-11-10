import Foundation
import MediaPlayer
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Turns downloaded cover bytes into the system's artwork type. It lives in the app, not in `JellyCore`, because it
/// needs `UIImage`/`NSImage` and `JellyCore` must stay free of UI frameworks.
enum NowPlayingArtwork {
    @MainActor
    static func make(from data: Data) -> MPMediaItemArtwork? {
        #if canImport(UIKit)
        guard let loaded = UIImage(data: data) else { return nil }
        #elseif canImport(AppKit)
        guard let loaded = NSImage(data: data) else { return nil }
        #endif
        // The system calls the handler from its own queues; the image is immutable once created.
        nonisolated(unsafe) let image = loaded
        return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}
