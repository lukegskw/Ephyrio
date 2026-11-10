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
        // The system calls this handler from its own background queues. It MUST be `@Sendable`: a closure formed in
        // this `@MainActor` function would otherwise be bound to the main actor, and the Swift 6 runtime kills the app
        // (`_dispatch_assert_queue_fail`) the moment the lock screen asks for the image. The image is immutable.
        nonisolated(unsafe) let image = loaded
        return MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
    }
}
