import Foundation

/// The time of the launch animation, counted in frames and not by the wall clock. On the first launch after an
/// installation the first frames can come late (graphics caches are built, the app is starting things), and a wall
/// clock would already be past the beats by then: the animation seemed not to play at all. Here a long wait between two
/// frames counts as one small step, so every beat is shown whenever the frames arrive.
final class LaunchClock {
    /// The longest step one frame may add, in seconds (a bit more than three frames at 60 Hz).
    static let longestStep = 0.05

    private var last: Date?
    private(set) var elapsed = 0.0

    /// Call once per frame with that frame's date; returns the animation time to draw. The first frame is time 0.
    @discardableResult
    func advance(to now: Date) -> Double {
        if let last {
            elapsed += min(max(now.timeIntervalSince(last), 0), Self.longestStep)
        }
        last = now
        return elapsed
    }
}
