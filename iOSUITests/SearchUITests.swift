import XCTest

/// Drives the Search tab over the silent fixture (no server): songs "Low Tide", "Glass Tides" and "Harbor Lights over the
/// Northern Coast" (Nova Reyes), albums "Glass Tides", "Ember Hours", artists "Nova Reyes", "Mira Vale", the playlist
/// "Nova Favorites". Answers take 120 ms.
@MainActor
final class SearchUITests: XCTestCase {
    func testAnEmptyFieldInvitesYouToSearchThenResultsAreGroupedByKind() {
        let app = launchSearch()
        XCTAssertTrue(app.descendants(matching: .any)["search.prompt"].waitForExistence(timeout: 5), "nothing typed, no recents: a prompt")

        search("nova", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["search.results"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["search.song.low-tide"].exists, "songs by the artist match too")
        capture(app, name: "Search results")
        // The keyboard covers the lower groups: scroll until each heading has been seen.
        for heading in ["Songs", "Albums", "Artists", "Playlists"] {
            var seen = app.staticTexts[heading].exists
            for _ in 0..<5 where !seen {
                app.descendants(matching: .any)["search.results"].swipeUp()
                seen = app.staticTexts[heading].exists
            }
            XCTAssertTrue(seen, "missing the \(heading) group")
        }
        XCTAssertTrue(app.buttons["search.artist.nova"].exists)
        XCTAssertTrue(app.buttons["search.playlist.pl-nova"].exists)
    }

    func testNothingFoundSaysSo() {
        let app = launchSearch()
        search("zzzz", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["search.empty"].waitForExistence(timeout: 5))
    }

    func testTappingASongPlaysItWithoutStartingAnythingBefore() {
        let app = launchSearch()
        let title = app.staticTexts["miniPlayer.title"]
        XCTAssertEqual(title.label, "Low Tide", "opening Search must not change what is queued")
        search("glass", in: app)
        let song = app.buttons["search.song.glass-tides"]
        XCTAssertTrue(song.waitForExistence(timeout: 5))
        song.tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: "Glass Tides", timeout: 5))
    }

    func testAnAlbumOpensItsScreenAndTheSearchIsRemembered() {
        let app = launchSearch()
        search("glass", in: app)
        let album = app.buttons["search.album.glass-tides"]
        XCTAssertTrue(album.waitForExistence(timeout: 5))
        album.tap()
        XCTAssertTrue(app.staticTexts["detail.title"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["detail.title"].label, "Glass Tides")

        app.navigationBars.buttons.firstMatch.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "glass", "coming back keeps the text and the results")
        XCTAssertTrue(app.buttons["search.album.glass-tides"].exists)

        field.buttons["Clear text"].tap()
        let recent = app.buttons["search.recent.0"]
        XCTAssertTrue(recent.waitForExistence(timeout: 5), "the words that found something are now a recent search")
        XCTAssertEqual(recent.label, "glass")
    }

    func testRecentSearchesRunAgainAndCanBeCleared() {
        let app = launchSearch(recents: true)
        let first = app.buttons["search.recent.0"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertEqual(first.label, "Ember")
        first.tap()
        XCTAssertTrue(app.buttons["search.album.ember-hours"].waitForExistence(timeout: 5), "tapping a recent search runs it")
        XCTAssertEqual(app.searchFields.firstMatch.value as? String, "Ember")

        app.searchFields.firstMatch.buttons["Clear text"].tap()
        XCTAssertTrue(app.buttons["search.clearRecents"].waitForExistence(timeout: 5))
        app.buttons["search.clearRecents"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["search.prompt"].waitForExistence(timeout: 5), "cleared: back to the prompt")
        XCTAssertFalse(app.buttons["search.recent.0"].exists)
    }

    // MARK: Helpers

    private func launchSearch(recents: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-shell", "--start-tab", "search"] + (recents ? ["--search-recents"] : [])
        app.launchEnglishFixture()
        XCTAssertTrue(app.navigationBars["Search"].waitForExistence(timeout: 8))
        return app
    }

    private func search(_ text: String, in app: XCUIApplication) {
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(text)
    }

    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
