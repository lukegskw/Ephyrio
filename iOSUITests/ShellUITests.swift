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
        let playMix = app.buttons["home.playMix"]
        XCTAssertTrue(playMix.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["miniPlayer.playPause"].exists)
        selectTab("Downloads", in: app)
        XCTAssertTrue(app.navigationBars["Downloads"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["miniPlayer.playPause"].exists)
        selectTab("Home", in: app)
        capture(app, name: "Home with empty queue")

        playMix.tap()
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

        tapHomeCard("home.new.glass-tides", in: app)
        XCTAssertEqual(title.label, "Low Tide")
        XCTAssertTrue(app.buttons["miniPlayer.next"].isEnabled, "an album queues all its songs")
        app.buttons["miniPlayer.next"].tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: "Glass Tides", timeout: 3))

        tapHomeCard("home.favorite.track-glass-tides", in: app)
        XCTAssertEqual(title.label, "Glass Tides")
        XCTAssertFalse(app.buttons["miniPlayer.next"].isEnabled)

        tapHomeCard("home.mix.nova", in: app)
        XCTAssertEqual(title.label, "Glass Tides")
        XCTAssertTrue(app.buttons["miniPlayer.next"].isEnabled)
        capture(app, name: "Home artist mixes")
        tapHomeCard("home.random.fieldnotes", in: app)
        XCTAssertEqual(title.label, "Low Tide")
        capture(app, name: "Home album discovery")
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

    private func launchShell(empty: Bool = false, extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-shell"] + (empty ? ["--empty-queue"] : []) + extra
        app.launch()
        return app
    }

    private func tapHomeCard(_ identifier: String, in app: XCUIApplication) {
        let card = app.buttons[identifier]
        var visible = false
        for _ in 0..<8 {
            let top = app.navigationBars.firstMatch.frame.maxY + 4
            let mini = app.otherElements["miniPlayer"]
            let bottom = mini.exists ? mini.frame.minY : app.frame.maxY - 100
            // XCUI reports a partly clipped card as hittable, but taps its center behind the mini-player.
            if card.exists && card.isHittable && card.frame.minY >= top && card.frame.maxY <= bottom {
                visible = true
                break
            }
            let center = (top + bottom) / 2
            let distance = card.exists ? min(max(card.frame.midY - center, -250), 250) : 250
            let start = app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: app.frame.midX, dy: center))
            start.press(forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -distance)),
                        withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        XCTAssertTrue(visible, "Home card \(identifier) must be fully visible above the mini-player")
        XCTAssertTrue(card.wait(for: \.isEnabled, toEqual: true, timeout: 3))
        card.tap()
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
