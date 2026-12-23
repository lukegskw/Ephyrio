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
    static func placeholder(symbol: String = "music.note", circular: Bool = false) -> UIImage {
        let size = CGSize(width: 128, height: 128)
        let format = UIGraphicsImageRendererFormat()
        format.opaque = !circular
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            if circular {
                UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).addClip()
            }
            UIColor(white: 0.18, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let icon = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 48))?
                .withTintColor(.white, renderingMode: .alwaysOriginal)
            if let icon {
                let scale = min(64 / max(icon.size.width, 1), 64 / max(icon.size.height, 1))
                let fitted = CGSize(width: icon.size.width * scale, height: icon.size.height * scale)
                icon.draw(in: CGRect(x: (size.width - fitted.width) / 2, y: (size.height - fitted.height) / 2,
                                     width: fitted.width, height: fitted.height))
            }
        }
    }

    @MainActor
    static func circular(_ image: UIImage) -> UIImage {
        let side = max(1, min(image.size.width, image.size.height))
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: side, height: side)).addClip()
            let scale = max(side / max(image.size.width, 1), side / max(image.size.height, 1))
            let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            image.draw(in: CGRect(x: (side - drawn.width) / 2, y: (side - drawn.height) / 2,
                                  width: drawn.width, height: drawn.height))
        }
    }
}
