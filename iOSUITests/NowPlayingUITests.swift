import XCTest

/// Drives the full-screen player over the silent fixture: a queue of "Low Tide" (playing, 1:34 of 3:42), "Glass Tides"
/// and "Harbor Lights over the Northern Coast". Every control must change what the shared engine does, which the
/// mini-player (it reads the same engine) shows afterwards.
@MainActor
final class NowPlayingUITests: XCTestCase {
    func testTheMiniPlayerOpensTheFullScreenPlayerAndItCloses() {
        let app = launch()
        XCTAssertFalse(app.staticTexts["nowPlaying.title"].exists)
        app.staticTexts["miniPlayer.title"].tap()
        XCTAssertTrue(app.staticTexts["nowPlaying.title"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["nowPlaying.title"].label, "Low Tide")
        XCTAssertEqual(app.staticTexts["nowPlaying.artist"].label, "Nova Reyes")
        XCTAssertEqual(app.staticTexts["nowPlaying.elapsed"].label, "1:34")
        capture(app, name: "Now Playing")

        app.buttons["nowPlaying.close"].tap()
        XCTAssertTrue(app.staticTexts["miniPlayer.title"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["nowPlaying.title"].exists)
    }

    func testPlayPauseNextAndPreviousChangeTheSharedEngine() {
        let app = openPlayer()
        let playPause = app.buttons["nowPlaying.playPause"]
        XCTAssertEqual(playPause.label, "Pause")
        playPause.tap()
        XCTAssertTrue(playPause.wait(for: \.label, toEqual: "Play", timeout: 3))
        app.buttons["nowPlaying.close"].tap()
        XCTAssertTrue(app.buttons["miniPlayer.playPause"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["miniPlayer.playPause"].wait(for: \.label, toEqual: "Play", timeout: 3), "the mini-player shows what the engine does")

        app.staticTexts["miniPlayer.title"].tap()
        XCTAssertTrue(app.staticTexts["nowPlaying.title"].waitForExistence(timeout: 5))
        app.buttons["nowPlaying.next"].tap()
        XCTAssertTrue(app.staticTexts["nowPlaying.title"].wait(for: \.label, toEqual: "Glass Tides", timeout: 3))
        XCTAssertEqual(app.buttons["nowPlaying.playPause"].label, "Pause", "choosing another track starts it")
        app.buttons["nowPlaying.previous"].tap()
        XCTAssertTrue(app.staticTexts["nowPlaying.title"].wait(for: \.label, toEqual: "Low Tide", timeout: 3), "right after a track starts, previous goes back")
    }

    func testShuffleAndRepeatCycleThroughTheirStates() {
        let app = openPlayer()
        let shuffle = app.buttons["nowPlaying.shuffle"]
        XCTAssertEqual(shuffle.value as? String, "Off")
        shuffle.tap()
        XCTAssertTrue(waitForValue(shuffle, "On"))
        shuffle.tap()
        XCTAssertTrue(waitForValue(shuffle, "Off"))

        let repeatButton = app.buttons["nowPlaying.repeat"]
        XCTAssertEqual(repeatButton.value as? String, "Off")
        for expected in ["All", "One", "Off"] {
            repeatButton.tap()
            XCTAssertTrue(waitForValue(repeatButton, expected), "repeat should now be \(expected)")
        }
    }

    func testTheHeartFavoritesTheCurrentSong() {
        let app = openPlayer()
        let heart = app.buttons["nowPlaying.favorite"]
        XCTAssertEqual(heart.label, "Add to favorites")
        heart.tap()
        XCTAssertTrue(heart.wait(for: \.label, toEqual: "Remove from favorites", timeout: 3))
    }

    func testDraggingTheScrubberSeeksTheEngine() {
        let app = openPlayer()
        let scrubber = app.sliders["nowPlaying.scrubber"]
        XCTAssertTrue(scrubber.waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["nowPlaying.elapsed"].label, "1:34")
        scrubber.adjust(toNormalizedSliderPosition: 0.5)
        // The track is 3:42 (222 s). The simulator's slider adjustment is approximate, so accept anything near halfway,
        // and require that the remaining time follows the new position (elapsed + remaining = 222).
        let elapsed = app.staticTexts["nowPlaying.elapsed"]
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", "1:34"), object: elapsed)
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 5), .completed, "the position did not move")
        let seconds = clockSeconds(elapsed.label)
        XCTAssertEqual(seconds, 111, accuracy: 25, "halfway is about 1:51, saw \(elapsed.label)")
        XCTAssertEqual(seconds + clockSeconds(String(app.staticTexts["nowPlaying.remaining"].label.dropFirst())), 222, accuracy: 1)

        // The texts above come from the slider itself. What proves the *engine* was asked to seek is the mini-player,
        // which reads the engine's own position.
        app.buttons["nowPlaying.close"].tap()
        let progress = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Playback progress'")).firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        let engineClock = (progress.value as? String ?? "").components(separatedBy: " of ").first ?? ""
        XCTAssertEqual(clockSeconds(engineClock), seconds, accuracy: 2, "the engine's position must follow the scrubber; the mini-player says \(progress.value ?? "nothing")")
    }

    func testTheQueueShowsEveryEntryAndTappingOneJumpsToIt() {
        let app = openPlayer()
        app.buttons["nowPlaying.queue"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["nowPlaying.queueList"].waitForExistence(timeout: 3))
        let first = app.buttons["nowPlaying.queue.row.0"]
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        XCTAssertEqual(first.value as? String, "Playing")
        XCTAssertTrue(app.buttons["nowPlaying.queue.row.2"].exists, "all three entries are listed")
        capture(app, name: "Now Playing queue")

        app.buttons["nowPlaying.queue.row.2"].tap()
        app.buttons["nowPlaying.queue"].tap()
        XCTAssertTrue(app.staticTexts["nowPlaying.title"].wait(for: \.label, toEqual: "Harbor Lights over the Northern Coast", timeout: 3))
    }

    func testAQueueEntryCanBeRemoved() {
        let app = openPlayer()
        app.buttons["nowPlaying.queue"].tap()
        let second = app.buttons["nowPlaying.queue.row.1"]
        XCTAssertTrue(second.waitForExistence(timeout: 3))
        XCTAssertTrue(second.label.contains("Glass Tides"), "saw \(second.label)")
        // Edit mode puts a red minus at the left edge of each row; tapping it asks for confirmation on the right.
        second.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).tap()
        let delete = app.buttons["Delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 3), "the minus offers Delete")
        delete.tap()
        XCTAssertTrue(app.buttons["nowPlaying.queue.row.2"].waitForNonExistence(timeout: 3), "two entries are left")
        XCTAssertTrue(app.buttons["nowPlaying.queue.row.1"].label.contains("Harbor Lights"), "the next one moved up; saw \(app.buttons["nowPlaying.queue.row.1"].label)")
    }

    func testDraggingAQueueEntryReordersTheQueue() {
        let app = openPlayer()
        app.buttons["nowPlaying.queue"].tap()
        let first = app.buttons["nowPlaying.queue.row.0"]
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        let handle = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder'")).firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: 3), "edit mode shows a drag handle on each row; saw \(app.buttons.allElementsBoundByIndex.map(\.label))")
        // Drag the first row's handle below the last row.
        let start = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let last = app.buttons["nowPlaying.queue.row.2"].coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 1.6))
        // Slow and with a pause at the end: a quick drag is lost when several simulators share the machine.
        start.press(forDuration: 1.0, thenDragTo: last, withVelocity: .slow, thenHoldForDuration: 0.5)
        XCTAssertTrue(app.buttons["nowPlaying.queue.row.2"].label.contains("Low Tide") || waitForLabel(app.buttons["nowPlaying.queue.row.2"], containing: "Low Tide"),
                      "the dragged entry is now last; saw \(app.buttons["nowPlaying.queue.row.2"].label)")
        XCTAssertTrue(app.buttons["nowPlaying.queue.row.0"].label.contains("Glass Tides"), "the others moved up; saw \(app.buttons["nowPlaying.queue.row.0"].label)")
    }

    /// The menu actions that need a sheet or a message must work from inside the player too.
    func testAddingTheCurrentSongToAPlaylistFromTheNowPlayingMenu() {
        let app = openPlayer()
        app.buttons["nowPlaying.more"].tap()
        app.buttons["Add to playlist…"].tap()
        let nova = app.buttons["playlistPicker.row.pl-nova"]
        XCTAssertTrue(nova.waitForExistence(timeout: 5), "the playlist sheet must open over the player")
        nova.tap()
        XCTAssertTrue(app.staticTexts["detail.toast"].waitForExistence(timeout: 5), "and the confirmation must be visible on the player")
        XCTAssertEqual(app.staticTexts["detail.toast"].label, "Added to Nova Favorites")
    }

    /// Dragging the player down, like other apps, closes it.
    func testDraggingTheNowPlayingSheetDownClosesIt() {
        let app = openPlayer()
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92))
        top.press(forDuration: 0.1, thenDragTo: bottom, withVelocity: .fast, thenHoldForDuration: 0.1)
        XCTAssertTrue(app.staticTexts["nowPlaying.title"].waitForNonExistence(timeout: 5), "dragging down must close the player")
        XCTAssertTrue(app.staticTexts["miniPlayer.title"].waitForExistence(timeout: 5), "and show the mini-player again")
    }

    /// Swiping the mini-player sideways puts it away; music goes on; starting something brings it back.
    func testSwipingTheMiniPlayerAwayHidesItAndStartingMusicBringsItBack() {
        let app = launch()
        XCTAssertEqual(app.buttons["miniPlayer.playPause"].label, "Pause")
        app.otherElements["miniPlayer"].swipeLeft()
        XCTAssertTrue(app.otherElements["miniPlayer"].waitForNonExistence(timeout: 5), "swiping left puts the player away")

        // The account menu offers it back, and it is still playing (the button says Pause).
        app.buttons["Account"].tap()
        XCTAssertTrue(app.buttons["Show player"].waitForExistence(timeout: 3))
        app.buttons["Show player"].tap()
        XCTAssertTrue(app.otherElements["miniPlayer"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["miniPlayer.playPause"].label, "Pause", "hiding the player does not stop the music")

        app.otherElements["miniPlayer"].swipeRight()
        XCTAssertTrue(app.otherElements["miniPlayer"].waitForNonExistence(timeout: 5), "swiping right works too")
        // Starting a song from the library brings the player back by itself.
        app.buttons["library.segment.tracks"].tap()
        let song = app.buttons["library.row.track-t3"]
        XCTAssertTrue(song.waitForExistence(timeout: 8))
        song.tap()
        XCTAssertTrue(app.otherElements["miniPlayer"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["miniPlayer.title"].wait(for: \.label, toEqual: "3 Song 3", timeout: 5))
    }

    func testASmallSwipeOnTheMiniPlayerSpringsBackAndATapStillOpensThePlayer() {
        let app = launch()
        let mini = app.otherElements["miniPlayer"]
        let start = mini.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4))
        start.press(forDuration: 0.05, thenDragTo: mini.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.4)))
        XCTAssertTrue(mini.exists, "a short drag leaves the player where it is")
        app.staticTexts["miniPlayer.title"].tap()
        XCTAssertTrue(app.staticTexts["nowPlaying.title"].waitForExistence(timeout: 5), "tapping still opens the player")
    }

    // MARK: Helpers

    private func clockSeconds(_ text: String) -> Double {
        let parts = text.split(separator: ":").compactMap { Double($0) }
        return parts.reduce(0) { $0 * 60 + $1 }
    }

    private func waitForLabel(_ element: XCUIElement, containing text: String, timeout: TimeInterval = 5) -> Bool {
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        return XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: timeout) == .completed
    }

    /// Polls an element's accessibility value (`\.value` as a key path clashes with an NSObject method).
    private func waitForValue(_ element: XCUIElement, _ expected: String, timeout: TimeInterval = 3) -> Bool {
        let predicate = NSPredicate(format: "value == %@", expected)
        return XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: timeout) == .completed
    }

    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-shell", "--start-tab", "library"]
        app.launch()
        XCTAssertTrue(app.staticTexts["miniPlayer.title"].waitForExistence(timeout: 8))
        return app
    }

    private func openPlayer() -> XCUIApplication {
        let app = launch()
        app.staticTexts["miniPlayer.title"].tap()
        XCTAssertTrue(app.staticTexts["nowPlaying.title"].waitForExistence(timeout: 5))
        return app
    }

    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
