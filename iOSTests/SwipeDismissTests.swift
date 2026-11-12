import Testing
import CoreGraphics
@testable import JellyBeat

@Suite struct SwipeDismissTests {
    @Test(arguments: [
        (CGSize(width: -150, height: 5), CGSize(width: -200, height: 5), true),     // a long swipe left
        (CGSize(width: 150, height: -5), CGSize(width: 200, height: -5), true),     // a long swipe right
        (CGSize(width: -40, height: 2), CGSize(width: -320, height: 2), true),      // a short but fast fling
        (CGSize(width: -40, height: 2), CGSize(width: -90, height: 2), false),      // short and slow: springs back
        (CGSize(width: 0, height: 0), CGSize(width: 0, height: 0), false),          // a tap
        (CGSize(width: -130, height: 200), CGSize(width: -150, height: 400), false), // mostly vertical: not ours
        (CGSize(width: 111, height: 0), CGSize(width: 111, height: 0), true),       // just past the distance
        (CGSize(width: 109, height: 0), CGSize(width: 109, height: 0), false),      // just short of it
    ])
    func decidesFromDistanceAndSpeedButOnlyForSidewaysMoves(translation: CGSize, predicted: CGSize, expected: Bool) {
        #expect(SwipeDismiss.shouldDismiss(translation: translation, predictedEnd: predicted) == expected)
    }
}
