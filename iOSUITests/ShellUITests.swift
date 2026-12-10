import XCTest

/// Drives real SwiftUI controls and the real engine over a silent, local backend. No server or Keychain is used.
@MainActor
final class ShellUITests: XCTestCase {
    func testMiniPlayerPersistsAcrossTabsAndControlsTheSharedPlayer() {
        let app = launchShell()
        let title = app.staticTexts["miniPlayer.title"]
        let playPause = app.buttons["miniPlayer.playPause"]
        let next = app.buttons["miniPlayer.next"]

        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "Low Tide")
        XCTAssertEqual(playPause.label, "Pause")
        playPause.tap()
        XCTAssertTrue(playPause.wait(for: \.label, toEqual: "Play", timeout: 3))

        for tab in ["Search", "Library", "Downloads", "Home"] {
            selectTab(tab, in: app)
            XCTAssertTrue(app.navigationBars[tab].waitForExistence(timeout: 3))
            XCTAssertEqual(title.label, "Low Tide", "switching tabs must preserve the same current track")
            XCTAssertEqual(playPause.label, "Play", "switching tabs must not resume paused audio")
            XCTAssertTrue(next.isHittable, "the mini-player must stay clear of the tab bar")
        }
        capture(app, name: "Home with paused mini-player")

        playPause.tap()
        XCTAssertTrue(playPause.wait(for: \.label, toEqual: "Pause", timeout: 3))
        next.tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: "Glass Tides", timeout: 3))
        selectTab("Library", in: app)
        XCTAssertEqual(title.label, "Glass Tides")
        next.tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: "Harbor Lights over the Northern Coast", timeout: 3))
        XCTAssertFalse(next.isEnabled, "the last track has no next entry with repeat off")
        capture(app, name: "Library with mini-player")
    }

    func testAnEmptyQueueStartsOnlyWhenTheUserRequestsMusicAndSignOutRemovesIt() {
        let app = launchShell(empty: true)
        let firstSong = app.buttons["home.recent.low-tide"]
        XCTAssertTrue(firstSong.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["A fresh mix, just for you."].exists, "the old hero card is gone")
        XCTAssertFalse(app.buttons["miniPlayer.playPause"].exists)
        selectTab("Downloads", in: app)
        XCTAssertTrue(app.navigationBars["Downloads"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["miniPlayer.playPause"].exists)
        selectTab("Home", in: app)
        capture(app, name: "Home with empty queue")

        tapHomeCard("home.recent.low-tide", in: app)
        let title = app.staticTexts["miniPlayer.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        XCTAssertEqual(title.label, "Low Tide")
        XCTAssertEqual(app.buttons["miniPlayer.playPause"].label, "Pause")
        app.buttons["Account"].tap()
        app.buttons["Sign out"].tap()
        XCTAssertTrue(app.staticTexts["Signed out"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["miniPlayer.playPause"].exists)
    }

    func testHomeCardsStartSongsAlbumsAndArtistMixes() {
        let app = launchShell(empty: true)
        let title = app.staticTexts["miniPlayer.title"]
        tapHomeCard("home.recent.low-tide", in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        XCTAssertEqual(title.label, "Low Tide")
        XCTAssertFalse(app.buttons["miniPlayer.next"].isEnabled, "a single song is queued on a song card")

        // An album card opens the album; it must not change what is playing. Play inside the album queues all its songs.
        tapHomeCard("home.new.glass-tides", in: app)
        XCTAssertTrue(app.staticTexts["detail.title"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["detail.title"].label, "Glass Tides")
        XCTAssertEqual(title.label, "Low Tide", "opening an album must not start it")
        app.buttons["detail.play"].tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: "Glass Tides · Track 1", timeout: 3))
        XCTAssertTrue(app.buttons["miniPlayer.next"].isEnabled, "an album queues all its songs")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        tapHomeCard("home.favorite.track-glass-tides", in: app)
        XCTAssertEqual(title.label, "Glass Tides")
        XCTAssertFalse(app.buttons["miniPlayer.next"].isEnabled)

        tapHomeCard("home.mix.mira", in: app)
        XCTAssertTrue(title.wait(for: \.label, toEqual: "Mira Vale Hit 1", timeout: 3), "a mix opens with the artist's own song; saw \(title.label)")
        XCTAssertTrue(app.buttons["miniPlayer.next"].isEnabled)
        capture(app, name: "Home artist mixes")
        // The artists shelf opens the artist page and leaves the music alone.
        tapHomeCard("home.artist.nova", in: app)
        XCTAssertTrue(app.staticTexts["detail.title"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["detail.title"].label, "Nova Reyes")
        XCTAssertEqual(title.label, "Mira Vale Hit 1", "opening an artist does not start anything")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        tapHomeCard("home.random.fieldnotes", in: app)
        XCTAssertTrue(app.staticTexts["detail.title"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["detail.title"].label, "Fieldnotes from the Northern Coast")
        XCTAssertEqual(title.label, "Mira Vale Hit 1", "opening another album still leaves the music alone")
        capture(app, name: "Album opened from Home")
    }

    func testHomeFailureCanBeRetriedAndAnEmptyLibraryIsDifferent() {
        let app = launchShell(extra: ["--home-failure"])
        let retry = app.buttons["home.retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        XCTAssertFalse(app.otherElements["home.empty"].exists, "a network failure is not an empty library")
        retry.tap()
        XCTAssertTrue(app.buttons["home.recent.low-tide"].waitForExistence(timeout: 3))
        XCTAssertFalse(retry.exists)
        capture(app, name: "Home carousels after retry")
        app.terminate()

        let empty = launchShell(extra: ["--home-empty"])
        XCTAssertTrue(empty.staticTexts["Make yourself at home"].waitForExistence(timeout: 3))
        XCTAssertFalse(empty.buttons["home.retry"].exists)
    }

    func testCachedHomeStaysUsableWhenRefreshFails() {
        let app = launchShell(empty: true, extra: ["--home-stale"])
        XCTAssertTrue(app.buttons["home.retry"].waitForExistence(timeout: 5))
        tapHomeCard("home.recent.low-tide", in: app)
        XCTAssertTrue(app.staticTexts["miniPlayer.title"].wait(for: \.label, toEqual: "Low Tide", timeout: 3))
    }

    func testAutoplayContinuesAfterPlayingARecentlyPlayedSong() {
        let app = launchShell(empty: true, extra: ["--autoplay-fixture"])
        tapHomeCard("home.recent.low-tide", in: app)
        let title = app.staticTexts["miniPlayer.title"]
        let next = app.buttons["miniPlayer.next"]
        XCTAssertTrue(title.wait(for: \.label, toEqual: "Low Tide", timeout: 3))
        XCTAssertTrue(next.wait(for: \.isEnabled, toEqual: true, timeout: 3), "autoplay populates similar songs after the single track")
        next.tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: "Glass Tides", timeout: 3))

        app.buttons["Account"].tap()
        app.buttons["Settings"].tap()
        let autoplay = app.switches["settings.autoplay"]
        XCTAssertTrue(autoplay.waitForExistence(timeout: 5))
        let switchControl = autoplay.switches.firstMatch
        (switchControl.exists ? switchControl : autoplay).tap()
        let off = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "0"), object: autoplay)
        XCTAssertEqual(XCTWaiter.wait(for: [off], timeout: 3), .completed)
        app.buttons["settings.done"].tap()

        tapHomeCard("home.recent.low-tide", in: app)
        XCTAssertTrue(title.wait(for: \.label, toEqual: "Low Tide", timeout: 3))
        XCTAssertFalse(next.isEnabled, "disabling autoplay keeps a recently played song standalone")
    }

    private func launchShell(empty: Bool = false, extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-shell"] + (empty ? ["--empty-queue"] : []) + extra
        app.launchEnglishFixture()
        return app
    }

    private func selectTab(_ title: String, in app: XCUIApplication) {
        // iPad's native floating top tabs do not expose a TabBar ancestor. Their buttons keep the same labels.
        let tab = app.buttons[title].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 3))
        tab.tap()
    }

    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
