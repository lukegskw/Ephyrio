import XCTest

/// The long-press menus over the silent fixture: songs named "<n> Song <n>" with album "Album <n mod 40>" and artist
/// "Artist <n mod 40>", a queue of "Low Tide" (playing), "Glass Tides" and "Harbor Lights...", and two playlists
/// ("Nova Favorites" with 12 songs, "Late Night Drive" with 20).
@MainActor
final class MenuUITests: XCTestCase {
    func testASongsMenuOffersEverything() {
        let app = launchLibrary(segment: "tracks")
        openMenu(of: "library.row.track-t3", in: app)
        for item in ["Play next", "Add to queue", "Go to album", "Go to artist", "Add to playlist…", "Favorite", "Download"] {
            XCTAssertTrue(app.buttons[item].waitForExistence(timeout: 3), "the song menu has no \(item)")
        }
        XCTAssertTrue(app.buttons["Download"].isEnabled, "a signed-in song can be downloaded")
        capture(app, name: "Song menu")
    }

    func testPlayNextQueuesTheSongRightAfterTheCurrentOne() {
        let app = launchLibrary(segment: "tracks")
        openMenu(of: "library.row.track-t3", in: app)
        app.buttons["Play next"].tap()
        XCTAssertTrue(app.staticTexts["detail.toast"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["detail.toast"].label, "Playing next")
        XCTAssertEqual(app.staticTexts["miniPlayer.title"].label, "Low Tide", "queueing does not interrupt what is playing")
        app.buttons["miniPlayer.next"].tap()
        XCTAssertTrue(app.staticTexts["miniPlayer.title"].wait(for: \.label, toEqual: "3 Song 3", timeout: 5))
    }

    func testAddToQueuePutsTheSongAtTheEnd() {
        let app = launchLibrary(segment: "tracks")
        openMenu(of: "library.row.track-t5", in: app)
        app.buttons["Add to queue"].tap()
        XCTAssertTrue(app.staticTexts["detail.toast"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["detail.toast"].label, "Added to queue")

        app.staticTexts["miniPlayer.title"].tap()
        app.buttons["nowPlaying.queue"].tap()
        let last = app.buttons["nowPlaying.queue.row.3"]
        XCTAssertTrue(last.waitForExistence(timeout: 5), "the queue grew to four songs")
        XCTAssertTrue(last.label.contains("5 Song 5"), "saw \(last.label)")
    }

    func testGoToAlbumAndGoToArtistOpenTheirScreens() {
        let app = launchLibrary(segment: "tracks")
        openMenu(of: "library.row.track-t3", in: app)
        app.buttons["Go to album"].tap()
        XCTAssertTrue(app.staticTexts["detail.title"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["detail.title"].label, "Album 3")
        app.navigationBars.buttons.firstMatch.tap()

        openMenu(of: "library.row.track-t3", in: app)
        app.buttons["Go to artist"].tap()
        XCTAssertTrue(app.staticTexts["detail.title"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["detail.title"].label, "Artist 3")
    }

    func testAddingASongToAPlaylistChangesThatPlaylist() {
        let app = launchLibrary(segment: "tracks")
        openMenu(of: "library.row.track-t3", in: app)
        app.buttons["Add to playlist…"].tap()
        let nova = app.buttons["playlistPicker.row.pl-nova"]
        XCTAssertTrue(nova.waitForExistence(timeout: 5))
        XCTAssertEqual(nova.value as? String, "12 songs")
        nova.tap()
        XCTAssertTrue(app.staticTexts["detail.toast"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["detail.toast"].label, "Added to Nova Favorites")

        openMenu(of: "library.row.track-t4", in: app)
        app.buttons["Add to playlist…"].tap()
        XCTAssertTrue(app.buttons["playlistPicker.row.pl-nova"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["playlistPicker.row.pl-nova"].value as? String, "13 songs", "the playlist really received the song")
    }

    func testANewPlaylistCanBeMadeFromTheSheet() {
        let app = launchLibrary(segment: "tracks")
        openMenu(of: "library.row.track-t3", in: app)
        app.buttons["Add to playlist…"].tap()
        XCTAssertTrue(app.buttons["playlistPicker.new"].waitForExistence(timeout: 5))
        app.buttons["playlistPicker.new"].tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.typeText("Road trip")
        app.alerts.buttons["Create"].tap()
        XCTAssertTrue(app.staticTexts["detail.toast"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["detail.toast"].label, "Added to Road trip")
    }

    func testFavoriteBecomesUnfavoriteAfterwards() {
        let app = launchLibrary(segment: "tracks")
        openMenu(of: "library.row.track-t3", in: app)
        app.buttons["Favorite"].tap()
        XCTAssertTrue(app.staticTexts["detail.toast"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["detail.toast"].label, "Added to favorites")

        openMenu(of: "library.row.track-t3", in: app)
        XCTAssertTrue(app.buttons["Unfavorite"].waitForExistence(timeout: 3), "the menu follows the change")
        XCTAssertFalse(app.buttons["Favorite"].exists)
    }

    func testAnAlbumMenuQueuesTheWholeAlbum() {
        let app = launchLibrary(segment: "albums")
        openMenu(of: "library.row.album-al0-", in: app)
        for item in ["Play next", "Add to queue", "Go to artist", "Add to playlist…", "Favorite", "Download"] {
            XCTAssertTrue(app.buttons[item].waitForExistence(timeout: 3), "the album menu has no \(item)")
        }
        app.buttons["Play next"].tap()
        XCTAssertTrue(app.staticTexts["detail.toast"].waitForExistence(timeout: 5))
        app.buttons["miniPlayer.next"].tap()
        XCTAssertTrue(app.staticTexts["miniPlayer.title"].wait(for: \.label, toEqual: "0 Album 0 · Track 1", timeout: 5),
                      "the album's songs follow the current one, in order")
    }

    func testTheNowPlayingMenuHasTheSongActions() {
        let app = launchLibrary(segment: "tracks")
        app.staticTexts["miniPlayer.title"].tap()
        XCTAssertTrue(app.buttons["nowPlaying.more"].waitForExistence(timeout: 5))
        app.buttons["nowPlaying.more"].tap()
        XCTAssertTrue(app.buttons["Add to playlist…"].waitForExistence(timeout: 3))
        app.buttons["Favorite"].tap()
        XCTAssertTrue(app.buttons["nowPlaying.favorite"].wait(for: \.label, toEqual: "Remove from favorites", timeout: 5))
    }

    // MARK: Helpers

    private func launchLibrary(segment: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-shell", "--start-tab", "library", "--library-segment", segment]
        app.launchEnglishFixture()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 8))
        return app
    }

    private func openMenu(of identifier: String, in app: XCUIApplication) {
        let row = app.buttons[identifier]
        XCTAssertTrue(row.waitForExistence(timeout: 8), "row \(identifier) is not on screen")
        row.press(forDuration: 1.0)
        // With several simulators sharing the machine the first long press is sometimes lost: try once more.
        if !app.buttons["Play next"].waitForExistence(timeout: 3) { row.press(forDuration: 1.2) }
    }

    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
