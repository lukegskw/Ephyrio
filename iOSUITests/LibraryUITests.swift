import XCTest

/// Drives the real Library tab over a silent, deterministic fixture (`--large-library`: 12 000 songs, 3 000 albums,
/// 1 200 artists). No server, Keychain or network is involved. Rows are named so that an alphabetical jump must land
/// on an exact row, e.g. the first "M" song is "M Song 5668".
@MainActor
final class LibraryUITests: XCTestCase {
    // MARK: Jumping to a letter

    func testJumpingToALetterLandsOnTheFirstRowOfThatLetter() {
        let app = launchLibrary(segment: "tracks")
        XCTAssertTrue(waitForRow(starting: "Play 0 Song 0", in: app), "the list starts at the symbols section")
        let index = letterIndex(in: app)
        XCTAssertTrue(index.waitForExistence(timeout: 5), "a long list in name order must offer the A to Z index")

        tap(letter: "M", on: index)
        // 12 000 songs: 240 symbol rows, then the alphabet spread evenly, so the first M is row 5668.
        XCTAssertTrue(waitForRow(starting: "Play M Song 5668 by", in: app), "the jump must land exactly on the first M; saw \(visibleRows(in: app))")
        capture(app, name: "Songs after jumping to M")

        tap(letter: "Z", on: index)
        XCTAssertTrue(waitForRow(starting: "Play Z Song", in: app), "saw \(visibleRows(in: app))")

        tap(letter: "#", on: index)
        XCTAssertTrue(waitForRow(starting: "Play 0 Song 0 by", in: app), "# goes back to the start; saw \(visibleRows(in: app))")
    }

    /// A real server answers after a delay: the jump must still end on the letter, not at the end of the list.
    func testJumpingToALetterWorksWhenTheServerIsSlow() {
        let app = launchLibrary(segment: "tracks", slow: true)
        XCTAssertTrue(waitForRow(starting: "Play 0 Song 0", in: app, timeout: 10))
        let index = letterIndex(in: app)
        XCTAssertTrue(index.waitForExistence(timeout: 5))
        tap(letter: "M", on: index)
        XCTAssertTrue(waitForRow(starting: "Play M Song 5668 by", in: app, timeout: 15), "saw \(visibleRows(in: app))")
        tap(letter: "D", on: index)
        XCTAssertTrue(waitForRow(starting: "Play D Song", in: app, timeout: 15), "saw \(visibleRows(in: app))")
    }

    /// Going to another segment and back must find the list where it was left, not at the top.
    func testASegmentKeepsItsScrollPositionWhenYouComeBack() {
        let app = launchLibrary(segment: "tracks")
        let index = letterIndex(in: app)
        XCTAssertTrue(index.waitForExistence(timeout: 5))
        tap(letter: "M", on: index)
        XCTAssertTrue(waitForRow(starting: "Play M Song 5668 by", in: app))

        tapSegment("albums", in: app)
        XCTAssertTrue(waitForRow(starting: "Open album 0 Album 0", in: app), "albums start at the top")
        tapSegment("tracks", in: app)
        XCTAssertTrue(waitForRow(starting: "Play M Song", in: app), "songs must still be at M; saw \(visibleRows(in: app))")
        XCTAssertFalse(waitForRow(starting: "Play 0 Song 0 by", in: app, timeout: 1), "songs went back to the top")
    }

    func testTheIndexExistsOnlyForLongListsInNameOrder() {
        let app = launchLibrary(segment: "playlists")                     // 8 playlists: too short for an index
        XCTAssertTrue(waitForAnyRow(in: app))
        XCTAssertFalse(letterIndex(in: app).exists)
        tapSegment("tracks", in: app)
        XCTAssertTrue(letterIndex(in: app).waitForExistence(timeout: 5))
    }

    // MARK: Scrolling a very long list

    func testScrollingTwelveThousandSongsStaysResponsiveAndRowsKeepLoading() {
        let app = launchLibrary(segment: "tracks")
        XCTAssertTrue(waitForAnyRow(in: app))
        let list = app.collectionViews["library.list"].exists ? app.collectionViews["library.list"] : app.tables["library.list"]
        XCTAssertTrue(list.waitForExistence(timeout: 5))

        // Informational, nothing is asserted from it, and it costs about 80 s: only with
        // `TEST_RUNNER_EPHYRIO_MEASURE_SCROLL=1 xcodebuild ... test`. In the simulator the result bundle only gets the
        // scroll *duration* (`xcrun xcresulttool get test-results metrics`); the hitch metric recorded no numbers there
        // (checked 2026-11-11), so this cannot claim a hitch ratio. Whether it reports on a physical device is unverified.
        if ProcessInfo.processInfo.environment["EPHYRIO_MEASURE_SCROLL"] == "1" {
            let options = XCTMeasureOptions()
            options.iterationCount = 3
            var metrics: [any XCTMetric] = [XCTOSSignpostMetric.scrollingAndDecelerationMetric]
            if #available(iOS 26.0, *) { metrics.insert(XCTHitchMetric(application: app), at: 0) }   // older systems: duration only
            measure(metrics: metrics, options: options) {
                list.swipeUp(velocity: .fast)
                list.swipeUp(velocity: .fast)
                list.swipeDown(velocity: .fast)
            }
        }

        // The assertions that matter: a burst of fast flicks finishes quickly, the screen shows real rows (not only
        // placeholders) once it settles, and the app still answers a tap afterwards.
        let started = Date()
        for _ in 0..<15 { list.swipeUp(velocity: .fast) }
        let elapsed = Date().timeIntervalSince(started)
        XCTAssertLessThan(elapsed, 60, "15 fast swipes took \(elapsed) s: the list is not keeping up")
        XCTAssertTrue(waitForAnyRow(in: app, timeout: 8), "after scrolling far, real rows must load; saw \(visibleRows(in: app))")
        let responsive = Date()
        tapSegment("albums", in: app)
        XCTAssertTrue(waitForAnyRow(in: app, timeout: 5))
        XCTAssertLessThan(Date().timeIntervalSince(responsive), 8, "the main thread was blocked")
        capture(app, name: "Albums after scrolling songs")
    }

    // MARK: Playing from a list

    func testTappingASongPlaysItAndQueuesTheOnesAfterIt() {
        let app = launchLibrary(segment: "tracks", queued: false)
        let row = app.buttons["library.row.track-t3"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["miniPlayer.title"].exists)

        row.tap()

        let title = app.staticTexts["miniPlayer.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "3 Song 3")
        app.buttons["miniPlayer.next"].tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: "4 Song 4", timeout: 5), "the songs after the tapped one must be queued")
    }

    // MARK: Sorting

    func testSortingReordersTheListAndTheIndexFollowsTheOrder() {
        let app = launchLibrary(segment: "tracks")
        let sort = app.buttons["library.sort"]
        XCTAssertTrue(sort.waitForExistence(timeout: 5))
        XCTAssertEqual(sort.label, "Sort: A–Z")
        XCTAssertTrue(letterIndex(in: app).exists)

        sort.tap()
        app.buttons["Date added"].tap()
        XCTAssertTrue(app.buttons["library.sort"].wait(for: \.label, toEqual: "Sort: Recently added", timeout: 3))
        XCTAssertTrue(waitForRow(starting: "Play Z Song 11999 by", in: app), "newest first runs the fixture backwards; saw \(visibleRows(in: app))")
        XCTAssertFalse(letterIndex(in: app).exists, "the index only makes sense in name order")

        app.buttons["library.sort"].tap()
        app.buttons["Name"].tap()
        XCTAssertTrue(app.buttons["library.sort"].wait(for: \.label, toEqual: "Sort: A–Z", timeout: 3))
        XCTAssertTrue(letterIndex(in: app).waitForExistence(timeout: 3))

        app.buttons["library.sort"].tap()
        app.buttons["Name"].tap()                                           // the current field again flips the direction
        XCTAssertTrue(app.buttons["library.sort"].wait(for: \.label, toEqual: "Sort: Z–A", timeout: 3))
        XCTAssertFalse(letterIndex(in: app).exists)
        capture(app, name: "Songs sorted Z to A")
    }

    func testEachSegmentHasItsOwnSortChoices() {
        let app = launchLibrary(segment: "genres")
        XCTAssertTrue(waitForAnyRow(in: app))
        XCTAssertFalse(app.buttons["library.sort"].exists, "genres can only be ordered by name, so there is nothing to choose")
        tapSegment("albums", in: app)
        app.buttons["library.sort"].tap()
        XCTAssertTrue(app.buttons["Year"].waitForExistence(timeout: 3), "albums can be ordered by year")
        app.buttons["Year"].tap()
        XCTAssertTrue(app.buttons["library.sort"].wait(for: \.label, toEqual: "Sort: Newest first", timeout: 3))
        tapSegment("tracks", in: app)
        XCTAssertEqual(app.buttons["library.sort"].label, "Sort: A–Z", "each kind remembers its own order")
    }

    // MARK: Favorites and genres

    func testFavoritesShowSongsAlbumsAndArtistsOneKindAtATime() {
        let app = launchLibrary(segment: "favorites")
        let picker = app.segmentedControls["library.favoriteKind"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["library.row.track-t0"].waitForExistence(timeout: 5), "favorites start with songs")

        picker.buttons["Albums"].tap()
        XCTAssertTrue(app.buttons["library.row.album-al0-"].waitForExistence(timeout: 5))
        picker.buttons["Artists"].tap()
        XCTAssertTrue(app.buttons["library.row.artist-ar0"].waitForExistence(timeout: 5))
        capture(app, name: "Favorite artists")
    }

    func testAGenreOpensItsAlbums() {
        let app = launchLibrary(segment: "genres")
        let first = app.buttons["library.row.genre-g0"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.tap()

        XCTAssertTrue(app.navigationBars["Rock"].waitForExistence(timeout: 5), "the genre's name is the title")
        XCTAssertTrue(waitForAnyRow(in: app), "the genre must list its albums")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library.row.album-'")).firstMatch.exists)
        capture(app, name: "Albums of a genre")
        app.navigationBars["Rock"].buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 3))
    }

    func testSegmentsKeepTheirPlaceWhenYouComeBack() {
        let app = launchLibrary(segment: "albums")
        XCTAssertTrue(waitForAnyRow(in: app))
        tapSegment("artists", in: app)
        XCTAssertTrue(app.buttons["library.row.artist-ar0"].waitForExistence(timeout: 5))
        tapSegment("albums", in: app)
        XCTAssertTrue(app.buttons["library.row.album-al0-"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["library.segment.albums"].isSelected)
    }

    // MARK: Helpers

    private func launchLibrary(segment: String, queued: Bool = true, slow: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-shell", "--large-library", "--start-tab", "library", "--library-segment", segment]
            + (queued ? [] : ["--empty-queue"]) + (slow ? ["--slow-library"] : [])
        app.launchEnglishFixture()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 8))
        return app
    }

    private func tapSegment(_ segment: String, in app: XCUIApplication) {
        let chip = app.buttons["library.segment.\(segment)"]
        XCTAssertTrue(chip.waitForExistence(timeout: 3))
        chip.tap()
    }

    /// The strip lists "#", then A to Z; tap the middle of the letter's slot.
    private func tap(letter: Character, on index: XCUIElement) {
        let letters = ["#"] + "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init)
        let slot = letters.firstIndex(of: String(letter))!
        index.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: (Double(slot) + 0.5) / Double(letters.count))).tap()
    }

    private func rowButtons(in app: XCUIApplication) -> [XCUIElement] {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library.row.'")).allElementsBoundByIndex
    }

    /// The labels of the rows that are actually on screen, for a useful failure message.
    private func visibleRows(in app: XCUIApplication) -> [String] {
        rowButtons(in: app).filter(\.isHittable).prefix(6).map(\.label)
    }

    private func waitForRow(starting prefix: String, in app: XCUIApplication, timeout: TimeInterval = 8) -> Bool {
        let predicate = NSPredicate(format: "identifier BEGINSWITH 'library.row.' AND label BEGINSWITH %@", prefix)
        return app.buttons.matching(predicate).firstMatch.waitForExistence(timeout: timeout)
    }

    private func waitForAnyRow(in app: XCUIApplication, timeout: TimeInterval = 8) -> Bool {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library.row.'")).firstMatch.waitForExistence(timeout: timeout)
    }

    /// The A to Z strip is one adjustable accessibility element, so look for it among any element type.
    private func letterIndex(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "library.letterIndex").firstMatch
    }

    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
