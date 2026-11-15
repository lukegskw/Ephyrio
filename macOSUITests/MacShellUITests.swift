import XCTest

@MainActor final class MacShellUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-mac"] + arguments
        app.launchEnglishFixture()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 5))
        return app
    }

    private func attach(_ app: XCUIApplication) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    private func waitUntil(timeout: TimeInterval = 3, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return condition()
    }

    private func destination(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.outlineRows[id.capitalized].firstMatch
    }

    func testEverySidebarDestinationPreservesThePlayerAndItsPlayback() {
        let app = launch()
        defer { attach(app) }
        app.buttons["mac.player.playPause"].click()
        for name in ["search", "albums", "artists", "tracks", "genres", "favorites", "playlists", "home"] {
            destination(name, in: app).click()
            XCTAssertTrue(app.descendants(matching: .any)["mac.destination.\(name)"].firstMatch.waitForExistence(timeout: 3))
            XCTAssertEqual(app.staticTexts["mac.player.title"].label, "Low Tide")
            XCTAssertEqual(app.staticTexts["mac.player.state"].label, "Playing 0:00")
        }
    }

    func testTransportAndQueueUseTheSameEngine() {
        let app = launch()
        defer { attach(app) }
        let state = app.staticTexts["mac.player.state"]
        XCTAssertEqual(state.label, "Paused 0:00")
        app.buttons["mac.player.playPause"].click()
        XCTAssertTrue(state.wait(for: \.label, toEqual: "Playing 0:00", timeout: 3))
        app.buttons["mac.player.next"].click()
        XCTAssertTrue(app.staticTexts["mac.player.title"].wait(for: \.label, toEqual: "Glass Tides", timeout: 3))
        app.buttons["mac.player.previous"].click()
        XCTAssertTrue(app.staticTexts["mac.player.title"].wait(for: \.label, toEqual: "Low Tide", timeout: 3))
        app.buttons["mac.player.shuffle"].click()
        XCTAssertEqual(app.buttons["mac.player.shuffle"].value as? String, "On")
        app.buttons["mac.player.repeat"].click()
        XCTAssertEqual(app.buttons["mac.player.repeat"].value as? String, "All")
        app.buttons["mac.player.queue"].click()
        XCTAssertTrue(app.staticTexts["mac.queue.title"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["mac.queue.title"].label, "Queue (3)")
        app.buttons["Close queue"].click()
        XCTAssertTrue(app.staticTexts["mac.queue.title"].waitForNonExistence(timeout: 3))
        app.buttons["mac.player.playPause"].click()
        XCTAssertTrue(state.wait(for: \.label, toEqual: "Paused 0:00", timeout: 3))
    }

    func testScrubberAndVolumeChangeTheEngine() {
        let app = launch()
        defer { attach(app) }
        let position = app.sliders["mac.player.position"]
        position.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.5)).click()
        let sought = waitUntil {
            // Native Mac accessibility coalesces these aligned status/elapsed labels into one text element.
            let value = String(app.staticTexts["mac.player.state"].label.split(separator: " ").last ?? "")
            guard let minutes = Int(value.prefix(1)) else { return false }
            return minutes >= 1 && minutes <= 2
        }
        XCTAssertTrue(sought, "Actual engine position: \(app.staticTexts["mac.player.state"].label)")
        let volume = app.sliders["mac.player.volume"]
        volume.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).click()
        let quieter = waitUntil {
            guard let fraction = (volume.value as? NSNumber)?.doubleValue ?? Double(volume.value as? String ?? "") else { return false }
            return fraction > 0 && fraction < 0.5
        }
        XCTAssertTrue(quieter, "Actual engine volume: \(volume.value ?? "nil")")
    }

    func testWindowCanShrinkToItsMinimumWithoutClippingThePlayer() {
        let app = launch(["--long-title"])
        defer { attach(app) }
        let window = app.windows.firstMatch
        let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1))
            .withOffset(CGVector(dx: -2, dy: -2))
        corner.press(forDuration: 0.2, thenDragTo: corner.withOffset(CGVector(dx: -700, dy: -500)))
        let minimum = waitUntil(timeout: 5) {
            window.frame.width >= 900 && window.frame.width <= 930 && window.frame.height >= 600 && window.frame.height <= 660
        }
        XCTAssertTrue(minimum, "Window frame: \(window.frame)")
        for element in [app.buttons["mac.player.playPause"], app.buttons["mac.player.queue"],
                        app.sliders["mac.player.position"], app.sliders["mac.player.volume"]] {
            XCTAssertTrue(element.isHittable, "Clipped control: \(element.identifier)")
            XCTAssertTrue(window.frame.contains(element.frame), "Outside window: \(element.identifier)")
        }
        XCTAssertEqual(app.staticTexts["mac.player.title"].label, "Harbor Lights over the Northern Coast")
        destination("albums", in: app).click()
        XCTAssertTrue(app.buttons["mac.item.album-glass-tides"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["mac.player.playPause"].isHittable)
    }

    func testEmptyQueueKeepsTheFooterAndDisablesPlaybackActions() {
        let app = launch(["--empty-queue"])
        defer { attach(app) }
        XCTAssertEqual(app.staticTexts["mac.player.title"].label, "Nothing playing")
        XCTAssertFalse(app.buttons["mac.player.playPause"].isEnabled)
        XCTAssertFalse(app.buttons["mac.player.next"].isEnabled)
        XCTAssertFalse(app.sliders["mac.player.position"].isEnabled)
        XCTAssertTrue(app.sliders["mac.player.volume"].isEnabled)
        app.buttons["mac.player.queue"].click()
        XCTAssertTrue(app.staticTexts["mac.queue.title"].wait(for: \.label, toEqual: "Queue (0)", timeout: 3))
    }

    func testSearchShortcutAndSpacesKeepEditingSeparateFromPlayback() {
        let app = launch()
        defer { attach(app) }
        app.typeKey("f", modifierFlags: .command)
        let search = app.textFields["mac.search.field"]
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        search.typeText("Nova Reyes")
        XCTAssertEqual(search.value as? String, "Nova Reyes")
        XCTAssertEqual(app.staticTexts["mac.player.state"].label, "Paused 0:00")
        destination("home", in: app).click()
        app.typeKey(.space, modifierFlags: [])
        XCTAssertTrue(app.staticTexts["mac.player.state"].wait(for: \.label, toEqual: "Playing 0:00", timeout: 3))
        app.typeKey(.space, modifierFlags: [])
        XCTAssertTrue(app.staticTexts["mac.player.state"].wait(for: \.label, toEqual: "Paused 0:00", timeout: 3))
        app.typeKey(.rightArrow, modifierFlags: .command)
        XCTAssertTrue(app.staticTexts["mac.player.title"].wait(for: \.label, toEqual: "Glass Tides", timeout: 3))
        app.typeKey(.leftArrow, modifierFlags: .command)
        XCTAssertTrue(app.staticTexts["mac.player.title"].wait(for: \.label, toEqual: "Low Tide", timeout: 3))
    }

    func testClosingAndReopeningTheWindowKeepsPlaybackAndControls() {
        let app = launch()
        defer { attach(app) }
        app.buttons["mac.player.playPause"].click()
        XCTAssertTrue(app.staticTexts["mac.player.state"].wait(for: \.label, toEqual: "Playing 0:00", timeout: 3))
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(app.windows.firstMatch.waitForNonExistence(timeout: 3))
        XCTAssertNotEqual(app.state, .notRunning)
        app.typeKey("f", modifierFlags: .command)
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["mac.player.state"].wait(for: \.label, toEqual: "Playing 0:00", timeout: 3))
        app.typeKey(.space, modifierFlags: [])
        // Search owns text input after Command-F, so the same player must remain playing.
        XCTAssertEqual(app.staticTexts["mac.player.state"].label, "Playing 0:00")
        destination("home", in: app).click()
        app.buttons["mac.player.playPause"].click()
        XCTAssertTrue(app.staticTexts["mac.player.state"].wait(for: \.label, toEqual: "Paused 0:00", timeout: 3))
    }
}
