import XCTest

@MainActor final class TVUITests: XCTestCase {
    func testSettingsCanReturnToTabsAfterNavigatingToTheLastRow() {
        let app = launch(tab: "settings")
        let sync = app.buttons["tv.settings.sync"]
        XCTAssertTrue(sync.waitForExistence(timeout: 5))
        focus(sync, in: app)
        let focusedRow = XCTAttachment(screenshot: app.screenshot())
        focusedRow.name = "Sync row focused — text contrast"
        focusedRow.lifetime = .keepAlways
        add(focusedRow)
        focus(app.buttons["tv.settings.signout"], in: app)
        let settingsTab = app.tabBars.buttons["Settings"]
        for _ in 0..<20 {
            if settingsTab.hasFocus { break }
            remote.press(.up)
        }
        XCTAssertTrue(settingsTab.hasFocus, app.debugDescription)
    }
    private let remote = XCUIRemote.shared
    override func setUp() { continueAfterFailure = false }

    private func launch(tab: String = "home", query: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-tv", "--tv-tab", tab]
        if let query { app.launchArguments += ["--tv-query", query] }
        app.launchEnglishFixture()
        return app
    }

    /// Use real focus movement: no taps injected into the TV content.
    private func focus(_ element: XCUIElement, in app: XCUIApplication, attempts: Int = 18) {
        // Native TV lists focus their Cell, while SwiftUI cards and transport controls focus the Button itself.
        let target: XCUIElement
        let cell = app.cells.containing(.button, identifier: element.identifier).firstMatch
        if !element.identifier.isEmpty, cell.exists { target = cell } else { target = element.firstMatch }
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
        for _ in 0..<attempts {
            if target.exists && target.hasFocus { return }
            guard target.exists, focused.exists else { remote.press(.down); continue }
            let deltaY = target.frame.midY - focused.frame.midY
            let deltaX = target.frame.midX - focused.frame.midX
            if abs(deltaY) > 80 { remote.press(deltaY > 0 ? .down : .up) }
            else { remote.press(deltaX > 0 ? .right : .left) }
        }
        XCTAssertTrue(target.hasFocus, "Could not focus \(element.identifier)\n\(app.debugDescription)")
    }

    override func tearDown() {
        let attachment = XCTAttachment(screenshot: XCUIApplication().screenshot())
        attachment.lifetime = .keepAlways
        add(attachment)
        super.tearDown()
    }

    func testEveryTabIsReachableWithTheRemote() {
        let app = launch()
        let tabs = app.tabBars.buttons
        for title in ["Library", "Search", "Now Playing", "Settings", "Home"] {
            let tab = tabs[title]
            XCTAssertTrue(tab.waitForExistence(timeout: 5), app.debugDescription)
            focus(tab, in: app)
            remote.press(.select)
            let destination: XCUIElement
            switch title {
            case "Library": destination = app.buttons["tv.library.albums"].firstMatch
            case "Search": destination = app.searchFields.firstMatch
            case "Now Playing": destination = app.staticTexts["tv.player.title"]
            case "Settings": destination = app.staticTexts["User, TV Preview"]
            default: destination = app.staticTexts["Your music"]
            }
            XCTAssertTrue(destination.waitForExistence(timeout: 5), app.debugDescription)
            let rootScreenshot = XCTAttachment(screenshot: app.screenshot())
            rootScreenshot.name = "\(title) root without duplicate navigation heading"
            rootScreenshot.lifetime = .keepAlways
            add(rootScreenshot)
            if title == "Settings" {
                focus(app.buttons["tv.settings.quality"], in: app)
                let attachment = XCTAttachment(screenshot: app.screenshot())
                attachment.name = "Focused Settings row"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
    }

    func testRemotePlayPauseAndNextControlTheSameEngine() {
        let app = launch(tab: "nowPlaying")
        let playPause = app.buttons["tv.player.playPause"]
        XCTAssertTrue(playPause.waitForExistence(timeout: 5))
        XCTAssertEqual(playPause.label, "Play")
        focus(playPause, in: app)
        remote.press(.playPause)
        XCTAssertTrue(playPause.wait(for: \.label, toEqual: "Pause", timeout: 3))
        remote.press(.playPause)
        XCTAssertTrue(playPause.wait(for: \.label, toEqual: "Play", timeout: 3))
        focus(app.buttons["Next"], in: app)
        remote.press(.select)
        XCTAssertTrue(app.staticTexts["tv.player.title"].wait(for: \.label, toEqual: "Glass Tides", timeout: 3))
    }

    func testTimelineSeeksAndQueueSelectionStartsTheChosenEntry() {
        let app = launch(tab: "nowPlaying")
        let position = app.buttons["tv.player.position"]
        XCTAssertTrue(position.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Left or right to seek 10 seconds"].exists)
        XCTAssertFalse(app.staticTexts["Paused"].exists)
        XCTAssertFalse(app.staticTexts["Playing"].exists)
        XCTAssertGreaterThanOrEqual(position.frame.height, 112, "The timeline must have room for the bar and both times")
        focus(position, in: app)
        let focusedTimeline = XCTAttachment(screenshot: app.screenshot())
        focusedTimeline.name = "Timeline focused — bar and both times visible"
        focusedTimeline.lifetime = .keepAlways
        add(focusedTimeline)
        remote.press(.right)
        XCTAssertTrue(position.wait(for: \.label, toEqual: "Playback position, 0:10", timeout: 3))
        remote.press(.down)
        focus(app.buttons["tv.player.queue"], in: app)
        remote.press(.select)
        let row = app.buttons["tv.queue.harbor"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        focus(row, in: app)
        remote.press(.select)
        XCTAssertTrue(app.staticTexts["tv.player.title"].wait(for: \.label, toEqual: "Harbor Lights over the Northern Coast", timeout: 3))
    }

    func testAlbumCardsNavigateAndPlayTheCollection() {
        let app = launch(tab: "library")
        let albums = app.buttons["tv.library.albums"]
        XCTAssertTrue(albums.waitForExistence(timeout: 5))
        focus(albums, in: app)
        remote.press(.select)
        let album = app.buttons["tv.item.album-glass-tides"]
        XCTAssertTrue(album.waitForExistence(timeout: 5))
        focus(album, in: app)
        remote.press(.select)
        let play = app.buttons["tv.detail.play"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        focus(play, in: app)
        remote.press(.select)
        XCTAssertTrue(app.staticTexts["tv.player.title"].wait(for: \.label, toEqual: "Low Tide", timeout: 5))
        XCTAssertTrue(app.buttons["tv.player.queue"].exists)
    }

    func testSearchShowsNativeInputAndGroupsTheSharedResults() {
        let app = launch(tab: "search", query: "Nova")
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Songs"].exists)
        let song = app.buttons["tv.item.track-low-tide"]
        XCTAssertTrue(song.waitForExistence(timeout: 5))
        focus(song, in: app)
        remote.press(.select)
        XCTAssertTrue(app.staticTexts["tv.player.title"].wait(for: \.label, toEqual: "Low Tide", timeout: 5))
    }
}
