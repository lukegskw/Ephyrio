import XCTest

/// Drives the album, artist and playlist screens over the silent fixture (no server). Albums here have 12 songs on two
/// discs named "<album> · Track n"; an artist has six "most played" songs named "<artist> Hit n"; a playlist has 20.
@MainActor
final class DetailUITests: XCTestCase {
    // MARK: Album

    func testAnAlbumShowsItsSongsByDiscAndPlaysFromAnySong() {
        let app = launchLibrary(segment: "albums")
        openRow("library.row.album-al0-", in: app)

        XCTAssertEqual(app.staticTexts["detail.title"].label, "0 Album 0")
        XCTAssertTrue(app.staticTexts["detail.details"].label.contains("12 songs"), "saw \(app.staticTexts["detail.details"].label)")
        let title = app.staticTexts["miniPlayer.title"]
        XCTAssertEqual(title.label, "Low Tide", "opening an album must not start it")

        app.buttons["detail.play"].tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: "0 Album 0 · Track 1", timeout: 5))
        app.buttons["miniPlayer.next"].tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: "0 Album 0 · Track 2", timeout: 5), "the album is queued in order")

        scrollDown(app)
        XCTAssertTrue(app.staticTexts["Disc 2"].waitForExistence(timeout: 3), "two discs get headings")
        let seventhTrack = app.buttons["detail.track.8"]
        XCTAssertTrue(seventhTrack.waitForExistence(timeout: 3))
        seventhTrack.tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: "0 Album 0 · Track 9", timeout: 5), "a song plays and the rest follow it")
        capture(app, name: "Album detail")
    }

    func testShuffleAndTheQueueActionsWorkOnAnAlbum() {
        let app = launchLibrary(segment: "albums")                          // the preview queue holds 3 songs, "Low Tide" first
        openRow("library.row.album-al0-", in: app)
        let title = app.staticTexts["miniPlayer.title"]

        app.buttons["detail.more"].tap()
        app.buttons["detail.addToQueue"].tap()
        XCTAssertTrue(app.staticTexts["detail.toast"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["detail.toast"].label, "Added to queue")
        XCTAssertEqual(title.label, "Low Tide", "adding to the queue must not interrupt the music")
        for _ in 0..<3 { app.buttons["miniPlayer.next"].tap() }              // past the 3 songs that were already queued
        XCTAssertTrue(title.wait(for: \.label, toEqual: "0 Album 0 · Track 1", timeout: 5), "the album went to the end of the queue")

        app.buttons["detail.shuffle"].tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: title.label, timeout: 1))
        XCTAssertTrue(title.label.hasPrefix("0 Album 0 · Track"), "shuffle plays songs of this album, got \(title.label)")
        XCTAssertTrue(app.buttons["miniPlayer.next"].isEnabled, "the rest of the album is queued behind it")
    }

    func testPlayNextPutsTheAlbumRightAfterTheCurrentSong() {
        let app = launchLibrary(segment: "albums")
        openRow("library.row.album-al0-", in: app)
        let title = app.staticTexts["miniPlayer.title"]
        XCTAssertEqual(title.label, "Low Tide")

        app.buttons["detail.more"].tap()
        app.buttons["detail.playNext"].tap()
        XCTAssertTrue(app.staticTexts["detail.toast"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["detail.toast"].label, "Playing next")
        XCTAssertEqual(title.label, "Low Tide")

        app.buttons["miniPlayer.next"].tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: "0 Album 0 · Track 1", timeout: 5), "it plays right after the current song")
    }

    func testTheAlbumsArtistOpensTheArtist() {
        let app = launchLibrary(segment: "albums")
        openRow("library.row.album-al0-", in: app)
        let artist = app.buttons["detail.artist"]
        XCTAssertTrue(artist.waitForExistence(timeout: 3))
        artist.tap()
        XCTAssertTrue(app.staticTexts["detail.title"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["detail.title"].label, "Artist 0")
        XCTAssertTrue(app.buttons["detail.radio"].exists, "an artist has a radio, an album has a shuffle")
        XCTAssertFalse(app.buttons["detail.shuffle"].exists)
    }

    // MARK: Artist

    func testAnArtistPageHasTopSongsAlbumsAndARadio() {
        let app = launchLibrary(segment: "artists")
        openRow("library.row.artist-ar0", in: app)
        let title = app.staticTexts["miniPlayer.title"]

        XCTAssertEqual(app.staticTexts["detail.title"].label, "0 Artist 0")
        XCTAssertTrue(app.staticTexts["Most played"].waitForExistence(timeout: 5), "songs with play counts are headed Most played")
        XCTAssertTrue(app.buttons["detail.track.0"].exists)

        app.buttons["detail.radio"].tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: "0 Artist 0 Hit 1", timeout: 5), "Radio opens with one of the artist's own songs")
        app.buttons["miniPlayer.next"].tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: "Glass Tides", timeout: 5), "and goes on with the server's mix")
        app.buttons["detail.play"].tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: "0 Artist 0 Hit 1", timeout: 5), "Play starts the most played song")
        capture(app, name: "Artist detail")

        scrollDown(app)
        let album = app.buttons["detail.album.ar0-album-1"]
        XCTAssertTrue(album.waitForExistence(timeout: 3), "the artist's albums are listed")
        album.tap()
        XCTAssertTrue(app.staticTexts["detail.title"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["detail.title"].label, "0 Artist 0 Live")
        XCTAssertTrue(app.buttons["detail.play"].exists)
    }

    func testAFavoriteArtistOnHomeOpensTheArtistPage() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-shell", "--empty-queue"]
        app.launchEnglishFixture()
        tapHomeCard("home.favorite.artist-nova", in: app)
        XCTAssertTrue(app.staticTexts["detail.title"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["detail.title"].label, "Nova Reyes")
    }

    // MARK: Playlist

    func testAPlaylistShowsItsSongsAndPlaysThem() {
        let app = launchLibrary(segment: "playlists")
        openRow("library.row.playlist-pl0", in: app)
        let title = app.staticTexts["miniPlayer.title"]

        XCTAssertEqual(app.staticTexts["detail.title"].label, "A Playlist 0")
        XCTAssertTrue(app.staticTexts["detail.details"].label.contains("20 songs"))
        app.buttons["detail.play"].tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: "A Playlist 0 · Song 1", timeout: 5))
        app.buttons["detail.track.4"].tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: "A Playlist 0 · Song 5", timeout: 5), "tapping a song plays from it")
        capture(app, name: "Playlist detail")
    }

    // MARK: Helpers

    private func launchLibrary(segment: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-shell", "--start-tab", "library", "--library-segment", segment]
        app.launchEnglishFixture()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 8))
        return app
    }

    private func openRow(_ identifier: String, in app: XCUIApplication) {
        let row = app.buttons[identifier]
        XCTAssertTrue(row.waitForExistence(timeout: 8), "row \(identifier) is not on screen")
        row.tap()
        XCTAssertTrue(app.staticTexts["detail.title"].waitForExistence(timeout: 8), "the detail screen did not open")
    }

    private func scrollDown(_ app: XCUIApplication) {
        let scroll = app.scrollViews.firstMatch
        scroll.swipeUp(velocity: .fast)
        scroll.swipeUp(velocity: .fast)
    }

    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
