import XCTest

@MainActor final class LocalizationUITests: XCTestCase {
    func testLanguageChangesLiveAndPersistsWithoutLosingThePlayer() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-shell", "--language-test-suite", "ephyrio.ui.language.\(UUID())"]
        app.launchEnglishFixture()
        openSettings(app, account: "Account", settings: "Settings")
        app.buttons["settings.language"].tap()
        app.buttons["Português (Brasil)"].tap()
        XCTAssertTrue(app.navigationBars["Ajustes"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["settings.done"].label, "Concluído")
        app.buttons["settings.done"].tap()
        XCTAssertTrue(app.tabBars.buttons["Biblioteca"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["miniPlayer.title"].label, "Low Tide", "Music metadata and the existing queue survive the change")
        app.terminate(); app.launchEnglishFixture()
        XCTAssertTrue(app.tabBars.buttons["Biblioteca"].waitForExistence(timeout: 8))
        openSettings(app, account: "Conta", settings: "Ajustes")
        app.buttons["settings.language"].tap()
        app.buttons["Idioma do sistema"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    private func openSettings(_ app: XCUIApplication, account: String, settings: String) {
        XCTAssertTrue(app.buttons[account].waitForExistence(timeout: 8))
        app.buttons[account].tap(); app.buttons[settings].tap()
        XCTAssertTrue(app.buttons["settings.language"].waitForExistence(timeout: 5))
    }
}
