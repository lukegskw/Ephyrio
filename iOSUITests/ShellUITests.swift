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

    private func launchShell(empty: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-shell"] + (empty ? ["--empty-queue"] : [])
        app.launch()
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
