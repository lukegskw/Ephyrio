import XCTest

@MainActor final class TVUITests: XCTestCase {
    func testSettingsBackButtonReturnsFocusToSettingsTab() {
        let app = launch(tab: "settings")
        let quality = app.buttons["tv.settings.quality"]
        XCTAssertTrue(quality.waitForExistence(timeout: 5))
        focus(quality, in: app)
        XCTAssertTrue(quality.hasFocus)

        remote.press(.menu)
        let settingsTab = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settingsTab.wait(for: \.hasFocus, toEqual: true, timeout: 3), app.debugDescription)

        focus(app.buttons["tv.settings.signout"], in: app, attempts: 24)
        remote.press(.menu)
        XCTAssertTrue(settingsTab.wait(for: \.hasFocus, toEqual: true, timeout: 3), app.debugDescription)
    }

    func testSearchIdleSeparatesRecentSearchesFromEmptyPrompt() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-tv", "--tv-tab", "search", "--tv-recents"]
        app.launchEnglishFixture()

        XCTAssertTrue(app.staticTexts["Recent searches"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons["tv.search.recent.0"].exists)
        XCTAssertFalse(app.staticTexts["Find songs, albums, artists and playlists."].exists)
        let recentsShot = XCTAttachment(screenshot: app.screenshot())
        recentsShot.name = "tvOS Search idle with recent searches"
        recentsShot.lifetime = .keepAlways
        add(recentsShot)

        let clear = app.buttons["tv.search.clearRecents"]
        focus(clear, in: app)
        remote.press(.select)

        XCTAssertTrue(app.staticTexts["Find songs, albums, artists and playlists."].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Recent searches"].waitForNonExistence(timeout: 3))
        let emptyShot = XCTAttachment(screenshot: app.screenshot())
        emptyShot.name = "tvOS Search idle empty prompt"
        emptyShot.lifetime = .keepAlways
        add(emptyShot)
    }

    func testArtistCardsShowCircularArtworkWhileMixAndAlbumCardsStaySquare() {
        let app = launch(tab: "home")
        let artist = app.buttons["tv.item.artist-nova"]
        XCTAssertTrue(artist.waitForExistence(timeout: 5), app.debugDescription)
        focus(artist, in: app, attempts: 28)
        XCTAssertTrue(artist.hasFocus)
        let homeArtistsShot = XCTAttachment(screenshot: app.screenshot())
        homeArtistsShot.name = "tvOS Home Your Artists circular and Made for You square"
        homeArtistsShot.lifetime = .keepAlways
        add(homeArtistsShot)

        remote.press(.select)
        let play = app.buttons["tv.detail.play"]
        XCTAssertTrue(play.waitForExistence(timeout: 5), app.debugDescription)
        let detailShot = XCTAttachment(screenshot: app.screenshot())
        detailShot.name = "tvOS Artist detail circular header"
        detailShot.lifetime = .keepAlways
        add(detailShot)
    }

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
        let aboutShot = XCTAttachment(screenshot: app.screenshot())
        aboutShot.name = "Settings About and Sign out rows"
        aboutShot.lifetime = .keepAlways
        add(aboutShot)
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
        let app = XCUIApplication()
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.lifetime = .keepAlways
        add(attachment)
        app.terminate()
        super.tearDown()
    }

    func testEveryTabIsReachableWithTheRemote() {
        let app = launch()
        let tabs = app.tabBars.buttons
        for title in ["Library", "Search", "Now Playing", "Settings", "Home"] {
            let tab = tabs[title]
            XCTAssertTrue(tab.waitForExistence(timeout: 5), app.debugDescription)
            focus(tab, in: app)
            if title == "Library" {
                let tabShot = XCTAttachment(screenshot: app.screenshot())
                tabShot.name = "Focused top tab bar"
                tabShot.lifetime = .keepAlways
                add(tabShot)
            }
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
        XCTAssertGreaterThanOrEqual(playPause.frame.width, 80)
        XCTAssertGreaterThanOrEqual(playPause.frame.height, 80)
        XCTAssertLessThanOrEqual(abs(playPause.frame.width - playPause.frame.height), 2)
        XCTAssertEqual(playPause.label, "Play")
        focus(playPause, in: app)
        let focusedPlayer = XCTAttachment(screenshot: app.screenshot())
        focusedPlayer.name = "tvOS Now Playing circular transport controls"
        focusedPlayer.lifetime = .keepAlways
        add(focusedPlayer)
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
        XCTAssertTrue(position.wait(for: \.label, toEqual: "Playback position: 0:10", timeout: 3))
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
        let libraryPageShot = XCTAttachment(screenshot: app.screenshot())
        libraryPageShot.name = "Library Albums category page"
        libraryPageShot.lifetime = .keepAlways
        add(libraryPageShot)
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

    func testHomeRefreshButtonIsEasilyReachableWithTheRemote() {
        let app = launch(tab: "home")
        let refresh = app.buttons["tv.home.refresh"]
        XCTAssertTrue(refresh.waitForExistence(timeout: 5), app.debugDescription)
        focus(refresh, in: app, attempts: 6)
        XCTAssertTrue(refresh.hasFocus)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Home Refresh focused"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testSettingsLanguageChangeKeepsSettingsVisibleAndTranslated() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-tv", "--tv-tab", "settings",
                               "--language-test-suite", "ephyrio.tv.language.\(UUID())"]
        app.launchEnglishFixture()
        let languageButton = app.buttons["settings.language"]
        XCTAssertTrue(languageButton.waitForExistence(timeout: 5), app.debugDescription)
        focus(languageButton, in: app)
        remote.press(.select)

        let portuguese = app.buttons["settings.language.pt-BR"]
        XCTAssertTrue(portuguese.waitForExistence(timeout: 5), app.debugDescription)
        focus(portuguese, in: app)
        remote.press(.select)

        XCTAssertTrue(app.tabBars.buttons["Ajustes"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons["tv.settings.quality"].exists, "Settings content must stay visible after changing language")
        XCTAssertTrue(app.buttons["tv.settings.signout"].exists)

        let changed = XCTAttachment(screenshot: app.screenshot())
        changed.name = "Settings after changing language to Portuguese"
        changed.lifetime = .keepAlways
        add(changed)

        focus(app.buttons["settings.language"], in: app)
        remote.press(.select)
        let english = app.buttons["settings.language.en"]
        XCTAssertTrue(english.waitForExistence(timeout: 5))
        focus(english, in: app)
        remote.press(.select)
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 5))
    }

    func testOnboardingLanguagePickerIsCompactAndQuickConnectButtonsAreFocusable() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-tv", "--tv-onboarding"]
        app.launchEnglishFixture()

        let languageButton = app.buttons["settings.language"]
        XCTAssertTrue(languageButton.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["Italiano"].exists, "Languages must not all be crammed into a segmented bar on onboarding")

        let serverField = app.textFields["onboarding.serverField"]
        XCTAssertTrue(serverField.waitForExistence(timeout: 5))
        focus(serverField, in: app)
        let serverShot = XCTAttachment(screenshot: app.screenshot())
        serverShot.name = "tvOS Onboarding server step"
        serverShot.lifetime = .keepAlways
        add(serverShot)

        let continueButton = app.buttons["onboarding.continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 5))
        focus(continueButton, in: app)
        remote.press(.select)

        let newCode = app.buttons["onboarding.newCode"]
        let toggleMode = app.buttons["onboarding.toggleMode"]
        XCTAssertTrue(newCode.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(toggleMode.exists)
        focus(newCode, in: app)
        XCTAssertTrue(newCode.hasFocus)
        let qcShot = XCTAttachment(screenshot: app.screenshot())
        qcShot.name = "tvOS Quick Connect focused"
        qcShot.lifetime = .keepAlways
        add(qcShot)
        focus(toggleMode, in: app)
        XCTAssertTrue(toggleMode.hasFocus)
    }

    func testLyricsOpensHighlightsAndSelectingALineSeeksThePlayer() {
        let app = launch(tab: "nowPlaying")
        let lyricsButton = app.buttons["tv.player.lyrics"]
        XCTAssertTrue(lyricsButton.waitForExistence(timeout: 5), app.debugDescription)
        focus(lyricsButton, in: app, attempts: 20)
        remote.press(.select)

        let targetLine = app.buttons["tv.lyrics.line.3"]
        XCTAssertTrue(targetLine.waitForExistence(timeout: 5), app.debugDescription)
        focus(targetLine, in: app, attempts: 20)
        remote.press(.select)

        let elapsed = app.staticTexts["tv.lyrics.elapsed"]
        XCTAssertTrue(elapsed.waitForExistence(timeout: 3))
        let updated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "1:28"), object: elapsed)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 3), .completed, "elapsed=\(elapsed.label)")
        XCTAssertEqual(targetLine.value as? String, "Current line")

        let lyricsShot = XCTAttachment(screenshot: app.screenshot())
        lyricsShot.name = "tvOS Synced Lyrics"
        lyricsShot.lifetime = .keepAlways
        add(lyricsShot)

        remote.press(.menu)
        let position = app.buttons["tv.player.position"]
        XCTAssertTrue(position.waitForExistence(timeout: 5))
        XCTAssertTrue(position.label.contains("1:28"), "position=\(position.label)")
    }
}
