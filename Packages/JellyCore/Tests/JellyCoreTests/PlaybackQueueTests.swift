import Foundation
import Testing
@testable import JellyCore

private func ids(_ queue: PlaybackQueue) -> [String] { queue.tracks.map(\.id) }
private func tracks(_ ids: String...) -> [Track] { ids.map { testTrack($0) } }

private func queue(_ idList: [String], at index: Int = 0) -> PlaybackQueue {
    var queue = PlaybackQueue()
    var generator = SeededGenerator(seed: 1)
    queue.replace(with: idList.map { testTrack($0) }, startAt: index, using: &generator)
    return queue
}

@Suite struct PlaybackQueueBasicsTests {
    @Test func replaceSetsTheItemsAndStartsAtTheIndex() {
        let queue = queue(["a", "b", "c"], at: 1)
        #expect(ids(queue) == ["a", "b", "c"])
        #expect(queue.currentIndex == 1)
        #expect(queue.currentTrack?.id == "b")
        #expect(!queue.isShuffled)
    }

    @Test(arguments: [(-4, 0), (99, 2), (0, 0), (2, 2)])
    func replaceClampsTheStartIndex(index: Int, expected: Int) {
        #expect(queue(["a", "b", "c"], at: index).currentIndex == expected)
    }

    @Test func replacingWithNothingEmptiesTheQueue() {
        var queue = queue(["a", "b"])
        queue.replace(with: [])
        #expect(queue.isEmpty)
        #expect(queue.currentIndex == nil)
        #expect(queue.currentTrack == nil)
    }

    @Test func replaceKeepsTheRepeatModeButResetsShuffle() {
        var queue = queue(["a", "b", "c"])
        queue.repeatMode = .all
        queue.setShuffled(true)
        queue.replace(with: tracks("x", "y"))
        #expect(queue.repeatMode == .all)
        #expect(!queue.isShuffled)
        #expect(ids(queue) == ["x", "y"])
    }

    @Test func replaceWithShuffleAndNoStartPicksARandomStartAndPutsItFirst() {
        var generator = SeededGenerator(seed: 7)
        var queue = PlaybackQueue()
        queue.replace(with: tracks("a", "b", "c", "d", "e"), shuffled: true, using: &generator)
        #expect(queue.isShuffled)
        #expect(queue.currentIndex == 0)
        #expect(Set(ids(queue)) == ["a", "b", "c", "d", "e"], "still a permutation")
    }

    @Test func replaceWithShuffleAndAStartKeepsThatTrackFirst() {
        var generator = SeededGenerator(seed: 3)
        var queue = PlaybackQueue()
        queue.replace(with: tracks("a", "b", "c", "d"), startAt: 2, shuffled: true, using: &generator)
        #expect(queue.currentTrack?.id == "c")
        #expect(queue.currentIndex == 0)
    }

    @Test func jumpMovesTheCurrentEntryWithinRange() {
        var queue = queue(["a", "b", "c"])
        let r9 = queue.jump(to: 2); #expect(r9)
        #expect(queue.currentTrack?.id == "c")
        let r10 = queue.jump(to: 3); #expect(!r10)
        let r11 = queue.jump(to: -1); #expect(!r11)
        #expect(queue.currentTrack?.id == "c", "an invalid jump changes nothing")
    }

    @Test func clearEmptiesEverythingButKeepsTheRepeatMode() {
        var queue = queue(["a", "b"])
        queue.repeatMode = .one
        queue.setShuffled(true)
        queue.clear()
        #expect(queue.isEmpty)
        #expect(queue.currentIndex == nil)
        #expect(!queue.isShuffled)
        #expect(queue.repeatMode == .one)
    }
}

@Suite struct PlaybackQueueEditingTests {
    @Test func playNextInsertsRightAfterTheCurrentEntry() {
        var queue = queue(["a", "b", "c"], at: 1)
        queue.playNext(tracks("x", "y"))
        #expect(ids(queue) == ["a", "b", "x", "y", "c"])
        #expect(queue.currentTrack?.id == "b")
    }

    @Test func theLatestPlayNextPlaysFirst() {
        var queue = queue(["a", "b"])
        queue.playNext(tracks("x"))
        queue.playNext(tracks("y"))
        #expect(ids(queue) == ["a", "y", "x", "b"])
    }

    @Test func playNextWithoutACurrentEntryGoesToTheFront() {
        var queue = PlaybackQueue()
        queue.playNext(tracks("x"))
        #expect(ids(queue) == ["x"])
        #expect(queue.currentIndex == nil)
        queue.playNext(tracks("y"))
        #expect(ids(queue) == ["y", "x"])
    }

    @Test func playNextOfNothingChangesNothing() {
        var queue = queue(["a", "b"])
        let before = queue
        queue.playNext([])
        #expect(queue == before)
    }

    @Test func addToEndAppendsAndKeepsTheCurrentEntry() {
        var queue = queue(["a", "b"], at: 1)
        queue.addToEnd(tracks("x", "y"))
        #expect(ids(queue) == ["a", "b", "x", "y"])
        #expect(queue.currentTrack?.id == "b")
    }

    @Test func theSameTrackCanBeQueuedTwiceWithDistinctEntries() {
        var queue = queue(["a"])
        queue.addToEnd(tracks("a"))
        #expect(ids(queue) == ["a", "a"])
        #expect(Set(queue.items.map(\.id)).count == 2)
    }

    // MARK: remove

    @Test func removingBeforeTheCurrentEntryShiftsTheIndex() {
        var queue = queue(["a", "b", "c", "d"], at: 2)
        let r1 = queue.remove(at: 0); #expect(r1 == .removed)
        #expect(ids(queue) == ["b", "c", "d"])
        #expect(queue.currentIndex == 1)
        #expect(queue.currentTrack?.id == "c")
    }

    @Test func removingAfterTheCurrentEntryKeepsTheIndex() {
        var queue = queue(["a", "b", "c"], at: 0)
        let r2 = queue.remove(at: 2); #expect(r2 == .removed)
        #expect(queue.currentIndex == 0)
        #expect(ids(queue) == ["a", "b"])
    }

    @Test func removingTheCurrentEntryLetsTheNextOneTakeOver() {
        var queue = queue(["a", "b", "c"], at: 1)
        let r3 = queue.remove(at: 1); #expect(r3 == .removedCurrent)
        #expect(ids(queue) == ["a", "c"])
        #expect(queue.currentTrack?.id == "c")
    }

    @Test func removingTheLastCurrentEntryEndsPlaybackUnlessRepeatingAll() {
        var off = queue(["a", "b", "c"], at: 2)
        let r4 = off.remove(at: 2); #expect(r4 == .removedCurrent)
        #expect(off.currentIndex == nil)
        #expect(ids(off) == ["a", "b"])

        var all = queue(["a", "b", "c"], at: 2)
        all.repeatMode = .all
        let r5 = all.remove(at: 2); #expect(r5 == .removedCurrent)
        #expect(all.currentTrack?.id == "a")
    }

    @Test func removingTheOnlyEntryEmptiesTheQueue() {
        var queue = queue(["a"])
        let r6 = queue.remove(at: 0); #expect(r6 == .removedCurrent)
        #expect(queue.isEmpty)
        #expect(queue.currentIndex == nil)
    }

    @Test func removingAnInvalidIndexChangesNothing() {
        var queue = queue(["a", "b"])
        let before = queue
        let r7 = queue.remove(at: 5); #expect(r7 == .notFound)
        let r8 = queue.remove(at: -1); #expect(r8 == .notFound)
        #expect(queue == before)
    }

    // MARK: move

    @Test(arguments: [(0, 2, ["b", "c", "a", "d"]), (3, 1, ["a", "d", "b", "c"]), (1, 2, ["a", "c", "b", "d"])])
    func moveReordersAndKeepsTheCurrentTrack(from: Int, to: Int, expected: [String]) {
        var queue = queue(["a", "b", "c", "d"], at: 1)       // "b" is playing
        queue.move(from: from, to: to)
        #expect(ids(queue) == expected)
        #expect(queue.currentTrack?.id == "b")
        #expect(queue.currentIndex == expected.firstIndex(of: "b"))
    }

    @Test func movingTheCurrentEntryItselfKeepsItCurrent() {
        var queue = queue(["a", "b", "c"], at: 0)
        queue.move(from: 0, to: 2)
        #expect(ids(queue) == ["b", "c", "a"])
        #expect(queue.currentTrack?.id == "a")
        #expect(queue.currentIndex == 2)
    }

    @Test func invalidOrNoOpMovesChangeNothing() {
        var queue = queue(["a", "b", "c"])
        let before = queue
        queue.move(from: 1, to: 1)
        queue.move(from: -1, to: 1)
        queue.move(from: 0, to: 3)
        #expect(queue == before)
    }
}

@Suite struct PlaybackQueueShuffleTests {
    private let letters = ["a", "b", "c", "d", "e", "f", "g", "h"]

    @Test func shuffleKeepsTheCurrentTrackFirstAndIsAPermutation() {
        var queue = queue(letters, at: 3)                       // "d" playing
        var generator = SeededGenerator(seed: 42)
        queue.setShuffled(true, using: &generator)

        #expect(queue.isShuffled)
        #expect(queue.currentTrack?.id == "d")
        #expect(queue.currentIndex == 0)
        #expect(ids(queue).sorted() == letters.sorted())
    }

    @Test func shufflingActuallyChangesTheOrder() {
        var queue = queue(letters, at: 0)
        var generator = SeededGenerator(seed: 42)
        queue.setShuffled(true, using: &generator)
        #expect(ids(queue) != letters)
    }

    @Test func turningShuffleOffRestoresTheOriginalOrderAndKeepsTheCurrentTrack() {
        var queue = queue(letters, at: 3)
        var generator = SeededGenerator(seed: 5)
        queue.setShuffled(true, using: &generator)
        queue.jump(to: 4)                                        // some other track is playing now
        let playing = queue.currentTrack?.id

        queue.setShuffled(false)

        #expect(!queue.isShuffled)
        #expect(ids(queue) == letters)
        #expect(queue.currentTrack?.id == playing)
        #expect(queue.currentIndex == letters.firstIndex(of: playing ?? ""))
    }

    @Test func sameSeedGivesTheSameShuffle() {
        func shuffled(seed: UInt64) -> [String] {
            var queue = queue(letters)
            var generator = SeededGenerator(seed: seed)
            queue.setShuffled(true, using: &generator)
            return ids(queue)
        }
        #expect(shuffled(seed: 9) == shuffled(seed: 9))
        #expect(shuffled(seed: 9) != shuffled(seed: 10))
    }

    @Test func togglingTwiceInARowIsSafe() {
        var queue = queue(letters, at: 2)
        queue.setShuffled(true)
        queue.setShuffled(true)          // already on: no change
        let afterTwoOns = ids(queue)
        queue.setShuffled(false)
        queue.setShuffled(false)         // already off
        #expect(afterTwoOns.count == letters.count)
        #expect(ids(queue) == letters)
    }

    @Test func shufflingWithoutACurrentEntryShufflesEverything() {
        var queue = PlaybackQueue()
        queue.addToEnd(letters.map { testTrack($0) })
        var generator = SeededGenerator(seed: 2)
        queue.setShuffled(true, using: &generator)
        #expect(queue.currentIndex == nil)
        #expect(ids(queue).sorted() == letters.sorted())
        queue.setShuffled(false)
        #expect(ids(queue) == letters)
    }

    @Test func aSingleEntryShufflesToItself() {
        var queue = queue(["a"])
        queue.setShuffled(true)
        #expect(ids(queue) == ["a"])
        queue.setShuffled(false)
        #expect(ids(queue) == ["a"])
    }

    @Test func editsMadeWhileShuffledSurviveTurningShuffleOff() {
        var queue = queue(["a", "b", "c", "d"], at: 1)            // "b" playing
        var generator = SeededGenerator(seed: 11)
        queue.setShuffled(true, using: &generator)

        queue.playNext(tracks("x"))     // after "b" in the original order too
        queue.addToEnd(tracks("y"))     // at the end of the original order
        let removedIndex = queue.items.firstIndex { $0.track.id == "c" } ?? -1
        queue.remove(at: removedIndex)  // "c" is gone from both orders

        queue.setShuffled(false)

        #expect(ids(queue) == ["a", "b", "x", "d", "y"])
        #expect(queue.currentTrack?.id == "b")
    }

    @Test func aManualReorderWhileShuffledIsDroppedWhenShuffleTurnsOff() {
        var queue = queue(["a", "b", "c", "d"], at: 0)
        queue.setShuffled(true)
        queue.move(from: 1, to: 2)
        queue.setShuffled(false)
        #expect(ids(queue) == ["a", "b", "c", "d"])
    }

    @Test func removingTheCurrentEntryWhileShuffledHandsOverToTheNextOneAndSurvivesUnshuffling() {
        var queue = queue(["a", "b", "c"], at: 2)                   // "c" playing
        var generator = SeededGenerator(seed: 4)
        queue.setShuffled(true, using: &generator)                 // "c" is now first
        let outcome = queue.remove(at: 0)
        #expect(outcome == .removedCurrent)
        let handedOver = queue.currentTrack?.id
        #expect(handedOver != nil && handedOver != "c", "the next entry took over")

        queue.setShuffled(false)

        #expect(ids(queue) == ["a", "b"])
        #expect(queue.currentTrack?.id == handedOver)
    }
}

@Suite struct PlaybackQueueNavigationTests {
    @Test func nextMovesForwardAndEndsAtTheLastEntryWhenNotRepeating() {
        var queue = queue(["a", "b", "c"], at: 0)
        #expect(queue.indexAfterCurrent(automatic: true) == 1)
        #expect(queue.indexAfterCurrent(automatic: false) == 1)
        queue.jump(to: 2)
        #expect(queue.indexAfterCurrent(automatic: true) == nil)
        #expect(queue.indexAfterCurrent(automatic: false) == nil)
    }

    @Test func repeatAllWrapsToTheStart() {
        var queue = queue(["a", "b", "c"], at: 2)
        queue.repeatMode = .all
        #expect(queue.indexAfterCurrent(automatic: true) == 0)
        #expect(queue.indexAfterCurrent(automatic: false) == 0)
    }

    @Test func repeatOneReplaysOnAutomaticAdvanceButSkipMovesOn() {
        var queue = queue(["a", "b", "c"], at: 1)
        queue.repeatMode = .one
        #expect(queue.indexAfterCurrent(automatic: true) == 1)
        #expect(queue.indexAfterCurrent(automatic: false) == 2)
        queue.jump(to: 2)
        #expect(queue.indexAfterCurrent(automatic: true) == 2)
        #expect(queue.indexAfterCurrent(automatic: false) == nil, "skipping past the end with repeat one stops")
    }

    @Test func previousGoesBackAndStopsAtTheStartUnlessRepeatingAll() {
        var queue = queue(["a", "b", "c"], at: 1)
        #expect(queue.indexBeforeCurrent == 0)
        queue.jump(to: 0)
        #expect(queue.indexBeforeCurrent == nil)
        queue.repeatMode = .all
        #expect(queue.indexBeforeCurrent == 2)
        queue.repeatMode = .one
        #expect(queue.indexBeforeCurrent == nil)
    }

    @Test func withoutACurrentEntryThereIsNowhereToGo() {
        var queue = PlaybackQueue()
        queue.addToEnd(tracks("a", "b"))
        queue.repeatMode = .all
        #expect(queue.indexAfterCurrent(automatic: true) == nil)
        #expect(queue.indexBeforeCurrent == nil)
        #expect(PlaybackQueue().indexAfterCurrent(automatic: false) == nil)
    }

    @Test func aSingleTrackRepeatingAllLoopsToItself() {
        var queue = queue(["a"])
        queue.repeatMode = .all
        #expect(queue.indexAfterCurrent(automatic: true) == 0)
    }

    @Test func theWholeStateSurvivesCodable() throws {
        var queue = queue(["a", "b", "c", "d"], at: 1)
        queue.repeatMode = .all
        queue.setShuffled(true)
        queue.playNext(tracks("x"))

        let decoded = try JSONDecoder().decode(PlaybackQueue.self, from: JSONEncoder().encode(queue))

        #expect(decoded == queue)
        var restored = decoded
        restored.setShuffled(false)               // the saved original order must still be there
        var expected = queue
        expected.setShuffled(false)
        #expect(restored == expected)
    }
}
