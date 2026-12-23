import XCTest

@MainActor final class OfflineAccessibilityUITests: XCTestCase {
    private func launch(_ arguments: [String]) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication(); app.launchArguments = ["--ui-testing-shell"] + arguments; app.launchEnglishFixture(); return app
    }
    func testDownloadFromSongMenuCanBeCancelledRetriedAndRemoved() {
        let app = launch(["--start-tab", "library", "--library-segment", "tracks"])
        let row = app.buttons["library.row.track-t3"]
        XCTAssertTrue(row.waitForExistence(timeout: 5)); row.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Download"].waitForExistence(timeout: 3)); app.buttons["Download"].tap()
        app.buttons["Downloads"].firstMatch.tap()
        let cancel = app.buttons["downloads.cancel.t3"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5)); cancel.tap()
        let retry = app.buttons["downloads.retry.t3"]
        XCTAssertTrue(retry.waitForExistence(timeout: 3)); retry.tap()
        XCTAssertTrue(cancel.waitForExistence(timeout: 3))
        let cell = app.cells.containing(.button, identifier: "downloads.cancel.t3").firstMatch
        cell.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Remove download"].waitForExistence(timeout: 3)); app.buttons["Remove download"].tap()
        XCTAssertTrue(app.staticTexts["Download music from a song, album, artist or playlist menu."].waitForExistence(timeout: 3))
    }
    func testDownloadedMusicRemainsPlayableAtTheLargestTextSize() throws {
        let app = launch(["--empty-queue", "--start-tab", "downloads", "--downloads-ready", "--accessibility-large-text"])
        let play = app.buttons["downloads.playAll"]
        XCTAssertTrue(play.waitForExistence(timeout: 5) && play.isHittable)
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait])
        play.tap()
        let mini = app.staticTexts["miniPlayer.title"]
        XCTAssertTrue(mini.waitForExistence(timeout: 5)); mini.tap()
        XCTAssertTrue(app.scrollViews["nowPlaying.scroll"].waitForExistence(timeout: 3))
        let scroll = app.scrollViews["nowPlaying.scroll"]
        for _ in 0..<2 {
            if !app.buttons["nowPlaying.next"].isHittable { scroll.swipeUp() }
            app.buttons["nowPlaying.next"].tap()
        }
        let title = app.staticTexts["nowPlaying.title"]
        if title.frame.minY < scroll.frame.minY { scroll.swipeDown() }
        XCTAssertEqual(title.label, "Harbor Lights over the Northern Coast")
        XCTAssertGreaterThan(title.frame.height, 100, "large text must wrap rather than retain a clipped single line")
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Largest text Now Playing"; shot.lifetime = .keepAlways; add(shot)
        XCTAssertTrue(app.buttons["nowPlaying.close"].isHittable)
    }
    func testTheDownloadsScreenHasNoContrastOrClippedTextAuditFailures() throws {
        let app = launch(["--empty-queue", "--start-tab", "downloads"])
        XCTAssertTrue(app.switches["downloads.cellular"].waitForExistence(timeout: 5))
        try app.performAccessibilityAudit(for: [.contrast, .textClipped, .sufficientElementDescription])
    }
}
