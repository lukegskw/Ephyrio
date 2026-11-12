import SwiftUI

/// When a horizontal swipe on the mini-player counts as "put it away": it has to be mostly sideways, and either go far
/// enough or be flung. A small or mostly vertical movement springs back.
enum SwipeDismiss {
    static let distance: CGFloat = 110
    static let flung: CGFloat = 280

    static func shouldDismiss(translation: CGSize, predictedEnd: CGSize) -> Bool {
        guard abs(translation.width) > abs(translation.height) else { return false }
        return abs(translation.width) > distance || abs(predictedEnd.width) > flung
    }
}
