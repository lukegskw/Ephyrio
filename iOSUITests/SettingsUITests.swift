import XCTest

/// The Settings sheet over the silent fixture (user "lucas", server "https://jellyfin.example", version "1.0 (1)",
/// an image cache of 38 MB).
@MainActor
final class SettingsUITests: XCTestCase {
    func testSettingsShowsTheAccountTheServerAndTheVersion() {
        let app = openSettings()
        XCTAssertEqual(app.descendants(matching: .any)["settings.user"].value as? String, "lucas")
        XCTAssertEqual(app.descendants(matching: .any)["settings.server"].value as? String, "https://jellyfin.example")
        let cacheSize = app.descendants(matching: .any)["settings.cacheSize"]
        reveal(cacheSize, in: app)
        XCTAssertFalse((cacheSize.value as? String ?? "").isEmpty, "the cache size is shown")
        let version = app.descendants(matching: .any)["settings.version"]
        reveal(version, in: app)
        XCTAssertEqual(version.value as? String, "1.0 (1)")
        capture(app, name: "Settings")
    }

    func testQualityIsChosenPerNetworkAndKept() {
        let app = openSettings()
        let wifi = app.buttons["settings.quality.wifi"]
        let cellular = app.buttons["settings.quality.cellular"]
        XCTAssertTrue(wifi.waitForExistence(timeout: 5))
        XCTAssertEqual(wifi.label, "Wi-Fi, Original quality", "full quality on Wi-Fi by default")
        XCTAssertEqual(cellular.label, "Cellular, 192 kbps", "less data on cellular by default")

        cellular.tap()
        app.buttons["96 kbps"].tap()
        XCTAssertTrue(waitForLabel(cellular, "Cellular, 96 kbps"))
        XCTAssertEqual(wifi.label, "Wi-Fi, Original quality", "the other network is untouched")

        app.buttons["settings.done"].tap()
        openSettingsSheet(in: app)
        XCTAssertEqual(app.buttons["settings.quality.cellular"].label, "Cellular, 96 kbps", "the choice stays after closing the sheet")
    }

    func testAutoplayCanBeToggledAndKept() {
        let app = openSettings()
        let autoplay = app.switches["settings.autoplay"]
        reveal(autoplay, in: app)
        XCTAssertEqual(autoplay.value as? String, "1", "autoplay starts enabled")

        let switchControl = autoplay.switches.firstMatch
        (switchControl.exists ? switchControl : autoplay).tap()
        XCTAssertTrue(waitForValue(autoplay, "0"))

        app.buttons["settings.done"].tap()
        openSettingsSheet(in: app)
        let reopened = app.switches["settings.autoplay"]
        reveal(reopened, in: app)
        XCTAssertEqual(reopened.value as? String, "0", "the autoplay choice stays after closing the sheet")
    }

    func testClearingTheCacheAsksFirstThenEmptiesIt() {
        let app = openSettings()
        let size = app.descendants(matching: .any)["settings.cacheSize"]
        reveal(size, in: app)
        XCTAssertFalse((size.value as? String ?? "").hasPrefix("Zero"))
        let clear = app.buttons["settings.clearCache"]
        reveal(clear, in: app)
        clear.tap()
        XCTAssertTrue(app.buttons["Clear cached data"].waitForExistence(timeout: 3), "a confirmation comes first")
        XCTAssertFalse(app.staticTexts["settings.status"].exists, "nothing is cleared before the user agrees")
        app.buttons["Clear cached data"].tap()
        let status = app.staticTexts["settings.status"]
        if !status.waitForExistence(timeout: 2) { reveal(status, in: app) }
        XCTAssertEqual(status.label, "Cache cleared")
        if !size.exists { app.otherElements["settings"].collectionViews.firstMatch.swipeDown() }
        XCTAssertTrue(waitForValue(size, "Zero kB"), "saw \(size.value as? String ?? "nil")")
    }

    func testSigningOutAsksFirstAndLeavesTheApp() {
        let app = openSettings()
        let signOut = app.buttons["settings.signOut"]
        reveal(signOut, in: app)
        signOut.tap()
        XCTAssertTrue(app.buttons["Sign out now"].waitForExistence(timeout: 3))
        app.buttons["Sign out now"].tap()
        XCTAssertTrue(app.staticTexts["Signed out"].waitForExistence(timeout: 8))
    }

    func testDoneClosesTheSheet() {
        let app = openSettings()
        app.buttons["settings.done"].tap()
        XCTAssertTrue(app.buttons["Account"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["settings.quality.wifi"].exists)
    }

    // MARK: Helpers

    /// Form rows below the viewport are created lazily. Navigate there before reading/tapping them.
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        let form = app.otherElements["settings"].collectionViews.firstMatch
        for _ in 0..<4 {
            if element.exists && element.isHittable { return }
            form.swipeUp()
        }
        XCTAssertTrue(element.exists && element.isHittable, "The Settings row must be reachable by scrolling")
    }

    private func openSettings() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-shell", "--start-tab", "library"]
        app.launchEnglishFixture()
        openSettingsSheet(in: app)
        return app
    }

    private func openSettingsSheet(in app: XCUIApplication) {
        let account = app.buttons["Account"]
        XCTAssertTrue(account.waitForExistence(timeout: 8))
        account.tap()
        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 3), "the account menu offers Settings")
        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    private func waitForLabel(_ element: XCUIElement, _ expected: String, timeout: TimeInterval = 3) -> Bool {
        let predicate = NSPredicate(format: "label == %@", expected)
        return XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: timeout) == .completed
    }

    private func waitForValue(_ element: XCUIElement, _ expected: String, timeout: TimeInterval = 3) -> Bool {
        let predicate = NSPredicate(format: "value == %@", expected)
        return XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: timeout) == .completed
    }

    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
