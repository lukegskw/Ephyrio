import XCTest

/// The Settings sheet over the silent fixture (user "lucas", server "https://jellyfin.example", version "0.1.0 (1)",
/// an image cache of 38 MB).
@MainActor
final class SettingsUITests: XCTestCase {
    func testSettingsShowsTheAccountTheServerAndTheVersion() {
        let app = openSettings()
        XCTAssertEqual(app.descendants(matching: .any)["settings.user"].value as? String, "lucas")
        XCTAssertEqual(app.descendants(matching: .any)["settings.server"].value as? String, "https://jellyfin.example")
        XCTAssertEqual(app.descendants(matching: .any)["settings.version"].value as? String, "0.1.0 (1)")
        XCTAssertFalse((app.descendants(matching: .any)["settings.cacheSize"].value as? String ?? "").isEmpty, "the cache size is shown")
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

    func testClearingTheCacheAsksFirstThenEmptiesIt() {
        let app = openSettings()
        let size = app.descendants(matching: .any)["settings.cacheSize"]
        XCTAssertFalse((size.value as? String ?? "").hasPrefix("Zero"))
        app.buttons["settings.clearCache"].tap()
        XCTAssertTrue(app.buttons["Clear cached data"].waitForExistence(timeout: 3), "a confirmation comes first")
        XCTAssertFalse(app.staticTexts["settings.status"].exists, "nothing is cleared before the user agrees")
        app.buttons["Clear cached data"].tap()
        XCTAssertTrue(app.staticTexts["settings.status"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["settings.status"].label, "Cache cleared")
        XCTAssertTrue(waitForValue(size, "Zero KB"), "saw \(size.value as? String ?? "nil")")
    }

    func testSigningOutAsksFirstAndLeavesTheApp() {
        let app = openSettings()
        app.buttons["settings.signOut"].tap()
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

    private func openSettings() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-shell", "--start-tab", "library"]
        app.launch()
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
