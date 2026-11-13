import Foundation
import Testing
@testable import JellyBeat

@Suite struct LaunchClockTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

    @Test func theFirstFrameIsTimeZeroWhenverItArrives() {
        let clock = LaunchClock()
        #expect(clock.advance(to: start.addingTimeInterval(7)) == 0, "however late the first frame is")
    }

    @Test func normalFramesAdvanceByTheirRealStep() {
        let clock = LaunchClock()
        clock.advance(to: start)
        #expect(abs(clock.advance(to: start.addingTimeInterval(1.0 / 60)) - 1.0 / 60) < 1e-9)
        #expect(abs(clock.advance(to: start.addingTimeInterval(2.0 / 60)) - 2.0 / 60) < 1e-9)
    }

    @Test func aLongStallCountsAsOneSmallStepSoNoBeatIsSkipped() {
        let clock = LaunchClock()
        clock.advance(to: start)
        // The app was busy for 1.5 seconds: with the wall clock the whole animation (1.4 s) would be over now.
        let after = clock.advance(to: start.addingTimeInterval(1.5))
        #expect(after == LaunchClock.longestStep)
        #expect(after < LaunchChoreography.beatTimes[0], "the first beat has not been shown yet, so it still will be")
    }

    @Test func theSameFrameTwiceAndAClockGoingBackwardsDoNotMoveIt() {
        let clock = LaunchClock()
        clock.advance(to: start)
        let one = clock.advance(to: start.addingTimeInterval(0.016))
        #expect(clock.advance(to: start.addingTimeInterval(0.016)) == one, "SwiftUI may ask for the same frame again")
        #expect(clock.advance(to: start.addingTimeInterval(0.010)) == one, "an earlier date adds nothing")
    }

    @Test func slowFramesStillPlayTheWholeAnimationJustLater() {
        // 10 frames per second for a while (a slow first launch): every beat must still come in order.
        let clock = LaunchClock()
        var date = start
        var beats = 0
        var time = clock.advance(to: date)
        while time < LaunchChoreography.duration(reduceMotion: false) {
            date = date.addingTimeInterval(0.1)
            time = clock.advance(to: date)
            beats = max(beats, LaunchChoreography.beatsPassed(at: time))
        }
        #expect(beats == 3)
    }
}
