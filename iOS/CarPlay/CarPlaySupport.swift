import UIKit

/// CarPlay's imported completion block is not Sendable. Transfer its sole invocation to the main-actor selection task;
/// the lock consumes the block exactly once, including rejection/cancellation paths.
final class CarPlaySelectionCompletion: @unchecked Sendable {
    private let lock = NSLock()
    private var action: (() -> Void)?
    init(_ action: @escaping () -> Void) { self.action = action }
    func finish() {
        let callback = lock.withLock {
            let callback = action
            action = nil
            return callback
        }
        callback?()
    }
}

enum CarPlayArtwork {
    /// A neutral square with a symbol, shown until a cover arrives (or for rows that have no cover).
    @MainActor
    static func placeholder(symbol: String = "music.note") -> UIImage {
        let size = CGSize(width: 128, height: 128)
        return UIGraphicsImageRenderer(size: size).image { context in
            UIColor(white: 0.18, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let icon = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 48))?
                .withTintColor(.white, renderingMode: .alwaysOriginal)
            if let icon {
                let side = min(64, icon.size.width * 64 / max(icon.size.height, 1))
                icon.draw(in: CGRect(x: (size.width - side) / 2, y: 32, width: side, height: 64))
            }
        }
    }
}
