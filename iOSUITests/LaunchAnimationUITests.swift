import XCTest

/// The launch animation over the silent fixture (`--show-launch-animation`; the other UI tests never see it).
@MainActor
final class LaunchAnimationUITests: XCTestCase {
    func testItPlaysOnAColdStartAndThenTheAppIsThere() {
        let app = launch()
        let animation = app.descendants(matching: .any)["launchAnimation"]
        // It may already be over by the time the test regains control (the app is idle once it ends): then the app is
        // simply there. What must hold is that it goes away by itself and the app is usable.
        XCTAssertTrue(animation.waitForNonExistence(timeout: 5), "the animation must end by itself")
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["miniPlayer.title"].exists, "the app under the animation was loaded meanwhile")
    }

    func testAMotionAnimationIsDescribedAsAnimatedAndAStaticOneAsStatic() {
        // Inspect a held frame: exists/value are separate snapshots and a normal short animation can end between them.
        let app = launch(frozen: true)
        let animation = app.descendants(matching: .any)["launchAnimation"]
        XCTAssertTrue(animation.waitForExistence(timeout: 5))
        XCTAssertEqual(animation.value as? String, "animated")

        let reduced = launch(reduceMotion: true, frozen: true)
        let still = reduced.descendants(matching: .any)["launchAnimation"]
        XCTAssertTrue(still.waitForExistence(timeout: 5))
        XCTAssertEqual(still.value as? String, "static", "Reduce Motion shows the picture without moving")
        let normalReduced = launch(reduceMotion: true)
        XCTAssertTrue(normalReduced.descendants(matching: .any)["launchAnimation"].waitForNonExistence(timeout: 3), "and it is over quickly")
        XCTAssertTrue(normalReduced.navigationBars["Library"].waitForExistence(timeout: 5))
    }

    func testItIsNotShownAgainWhenTheAppReturnsFromTheBackground() {
        let app = launch()
        XCTAssertTrue(app.descendants(matching: .any)["launchAnimation"].waitForNonExistence(timeout: 5))
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.descendants(matching: .any)["launchAnimation"].waitForExistence(timeout: 1.5), "no second animation")
    }

    func testTheOtherUITestsDoNotSeeItWithoutTheArgument() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-shell", "--start-tab", "library"]
        app.launchEnglishFixture()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.descendants(matching: .any)["launchAnimation"].exists)
    }

    private func launch(reduceMotion: Bool = false, frozen: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-shell", "--show-launch-animation", "--start-tab", "library"]
            + (reduceMotion ? ["--force-reduce-motion"] : [])
            + (frozen ? ["--freeze-launch-animation", "0.1"] : [])
        app.launchEnglishFixture()
        return app
    }
}
