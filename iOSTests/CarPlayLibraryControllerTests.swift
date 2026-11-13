import CarPlay
import Foundation
import JellyCore
import Observation
import Testing
import UIKit
@testable import JellyBeat

@MainActor @Observable private final class LibAccount {
    var session: UserSession?
    init(_ session: UserSession?) { self.session = session }
}

private final class LibCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func increment() { lock.withLock { count += 1 } }
    var value: Int { lock.withLock { count } }
}

/// Holds a request until the test lets it go.
private final class LibGate: @unchecked Sendable {
    private let lock = NSLock()
    private var open = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    func wait() async {
        await withCheckedContinuation { continuation in
            let resume = lock.withLock { () -> Bool in
                if open { return true }
                waiting.append(continuation)
                return false
            }
            if resume { continuation.resume() }
        }
    }
    func release() {
        let all = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            open = true
            let all = waiting
            waiting = []
            return all
        }
        all.forEach { $0.resume() }
    }
}

/// A server with 25 artists, 3 albums, artists with 2 albums and albums with 3 songs, that records what it was asked.
private final class FakeCarLibrary: @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [(CarPlayList, Int)] = []
    private var failures = 0
    var gate: LibGate?

    var calls: [(CarPlayList, Int)] { lock.withLock { asked } }
    func failNext(_ count: Int) { lock.withLock { failures = count } }

    var library: CarPlayLibrary {
        CarPlayLibrary { [self] list, page, maximum in
            let shouldFail = lock.withLock { () -> Bool in
                asked.append((list, page))
                if failures > 0 { failures -= 1; return true }
                return false
            }
            if let gate { await gate.wait() }
            if shouldFail { throw URLError(.notConnectedToInternet) }
            // Deliberately no cancellation check: a real server answers a request that was cancelled too.
            return Self.rows(for: list, page: page, maximum: maximum)
        }
    }

    static func rows(for list: CarPlayList, page: Int, maximum: Int) -> CarPlayListPage {
        var rows: [CarPlayRow] = []
        switch list {
        case .artists:
            for index in 0..<25 {
                let artist = Artist(id: "ar\(index)", name: "Artist \(index)", image: ImageRef(itemID: "cover\(index)"))
                rows.append(CarPlayRow(title: artist.name, image: artist.image, action: .open(.artist(artist))))
            }
        case .albums:
            for index in 0..<3 {
                let album = Album(id: "al\(index)", title: "Album \(index)", artistName: "Someone")
                rows.append(CarPlayRow(title: album.title, subtitle: album.artistName, action: .open(.album(album))))
            }
        case .artist(let artist):
            rows.append(CarPlayRow(title: "Most Played", symbol: "play.fill", action: .play(.artist(artist))))
            for index in 0..<2 {
                let album = Album(id: "\(artist.id)-al\(index)", title: "Record \(index)", artistName: artist.name)
                rows.append(CarPlayRow(title: album.title, action: .open(.album(album))))
            }
        case .album:
            let tracks = (0..<3).map { Track(id: "t\($0)", title: "Song \($0)", artistName: "Someone") }
            rows.append(CarPlayRow(title: "Play Album", symbol: "play.fill", action: .play(.tracks(tracks, startingAt: 0, shuffled: false))))
            for (index, track) in tracks.enumerated() {
                rows.append(CarPlayRow(title: track.title, action: .play(.tracks(tracks, startingAt: index, shuffled: false))))
            }
        }
        let slice = CarPlayPaging.slice(rows, page: page, maximumItems: maximum)
        return CarPlayListPage(rows: slice.rows, page: slice.page, pageCount: slice.pageCount)
    }
}

@MainActor private func libEventually(_ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    while !condition(), ContinuousClock.now < deadline { await Task.yield() }
    return condition()
}

@MainActor private final class CarLibraryFixture {
    let account: LibAccount
    let root = CPListTemplate(title: "Library", sections: [])
    let server = FakeCarLibrary()
    var selections: [PlaybackRequest] = []
    var errors: [String] = []
    var nowPlayingShown = 0
    var pushed: [CPTemplate] = []
    var poppedToRoot = 0

    init(signedIn: Bool = true) throws {
        let session = try JSONDecoder().decode(UserSession.self, from: Data("""
        {"serverURL":"https://carplay.invalid","serverID":"fixture","userID":"first","userName":"Fixture","accessToken":"fixture"}
        """.utf8))
        account = LibAccount(signedIn ? session : nil)
    }

    var expired = false

    func controller(maximumItems: Int = 6, play: CarPlayLibraryController.Play? = nil) -> CarPlayLibraryController {
        CarPlayLibraryController(template: root, maximumItems: maximumItems, session: { self.account.session },
                                 library: { _ in self.server.library }, artwork: { _, _, _ in nil },
                                 play: play ?? { request, _, isCurrent in
                                     guard isCurrent() else { throw CancellationError() }
                                     self.selections.append(request)
                                     return true
                                 },
                                 push: { self.pushed.append($0) }, popToRoot: { self.poppedToRoot += 1 },
                                 playbackError: { self.errors.append($0) }, nowPlaying: { self.nowPlayingShown += 1 },
                                 sessionExpired: { self.expired })
    }

    func items(of template: CPListTemplate) -> [CPListItem] {
        template.sections.flatMap { $0.items.compactMap { $0 as? CPListItem } }
    }

    func titles(of template: CPListTemplate) -> [String] { items(of: template).compactMap(\.text) }

    func tap(_ item: CPListItem) -> LibCounter {
        let done = LibCounter()
        item.handler?(item) { done.increment() }
        return done
    }

    func pushedList(_ index: Int) throws -> CPListTemplate { try #require(pushed[index] as? CPListTemplate) }
}

@MainActor @Suite struct CarPlayLibraryControllerTests {
    @Test func theRootOffersArtistsAndAlbumsAndAnAccountlessRootOffersNothing() throws {
        let fixture = try CarLibraryFixture()
        let controller = fixture.controller()
        controller.start()
        defer { controller.stop() }
        #expect(fixture.titles(of: fixture.root) == ["Artists", "Albums"])
        #expect(fixture.server.calls.isEmpty, "showing the root reads nothing from the server")

        let signedOut = try CarLibraryFixture(signedIn: false)
        let other = signedOut.controller()
        other.start()
        defer { other.stop() }
        #expect(signedOut.root.sections.isEmpty && signedOut.root.emptyViewTitleVariants == ["Sign in to JellyBeat"])
    }

    @Test func anExpiredSignInSaysSoOnTheRoot() async throws {
        let fixture = try CarLibraryFixture()
        let controller = fixture.controller()
        controller.start()
        defer { controller.stop() }
        fixture.expired = true
        fixture.account.session = nil
        #expect(await libEventually { fixture.root.sections.isEmpty })
        #expect(fixture.root.emptyViewTitleVariants == ["Your sign-in expired"])
    }

    @Test(arguments: [3, 6, 12]) func aLongListIsPagedAndNoPageEverHoldsMoreRowsThanTheLimit(maximum: Int) async throws {
        let fixture = try CarLibraryFixture()
        let controller = fixture.controller(maximumItems: maximum)
        controller.start()
        defer { controller.stop() }
        _ = fixture.tap(try #require(fixture.items(of: fixture.root).first))
        #expect(await libEventually { fixture.pushed.count == 1 })
        let list = try fixture.pushedList(0)
        #expect(await libEventually { !fixture.items(of: list).isEmpty })

        let limit = min(maximum, CPListTemplate.maximumItemCount)
        var page = 0
        var shown: [String] = []
        while true {
            let titles = fixture.titles(of: list)
            #expect(titles.count <= limit, "page \(page) shows \(titles.count) rows with a limit of \(limit)")
            #expect(titles.first != "Next Page", "the next row comes after the content")
            shown += titles.filter { $0 != "Previous Page" && $0 != "Next Page" }
            guard let next = fixture.items(of: list).first(where: { $0.text == "Next Page" }) else { break }
            page += 1
            _ = fixture.tap(next)
            #expect(await libEventually { fixture.server.calls.last?.1 == page && fixture.titles(of: list).first != shown.last })
            #expect(await libEventually { !fixture.items(of: list).isEmpty })
            if page > 40 { Issue.record("paging never ended"); break }
        }
        #expect(shown == (0..<25).map { "Artist \($0)" }, "every artist is reachable exactly once through the pages")
    }

    @Test func goingBackAPageShowsThePreviousRowsAgain() async throws {
        let fixture = try CarLibraryFixture()
        let controller = fixture.controller(maximumItems: 6)
        controller.start()
        defer { controller.stop() }
        _ = fixture.tap(try #require(fixture.items(of: fixture.root).first))
        #expect(await libEventually { fixture.pushed.count == 1 })
        let list = try fixture.pushedList(0)
        #expect(await libEventually { fixture.titles(of: list).contains("Next Page") })
        let firstPage = fixture.titles(of: list)
        _ = fixture.tap(try #require(fixture.items(of: list).first { $0.text == "Next Page" }))
        #expect(await libEventually { fixture.titles(of: list).contains("Previous Page") })
        _ = fixture.tap(try #require(fixture.items(of: list).first { $0.text == "Previous Page" }))
        #expect(await libEventually { fixture.titles(of: list) == firstPage })
        #expect(fixture.selections.isEmpty && fixture.errors.isEmpty, "browsing never starts music")
    }

    @Test func anArtistOpensTheirPageAndAnAlbumOpensItsSongsAndASongPlaysFromItsPosition() async throws {
        let fixture = try CarLibraryFixture()
        let controller = fixture.controller(maximumItems: 12)
        controller.start()
        defer { controller.stop() }
        _ = fixture.tap(try #require(fixture.items(of: fixture.root).first))               // Artists
        #expect(await libEventually { fixture.pushed.count == 1 })
        let artists = try fixture.pushedList(0)
        #expect(await libEventually { !fixture.items(of: artists).isEmpty })
        _ = fixture.tap(try #require(fixture.items(of: artists).first))                    // Artist 0
        #expect(await libEventually { fixture.pushed.count == 2 })
        let artistPage = try fixture.pushedList(1)
        #expect(artistPage.title == "Artist 0")
        #expect(await libEventually { fixture.titles(of: artistPage) == ["Most Played", "Record 0", "Record 1"] })
        _ = fixture.tap(fixture.items(of: artistPage)[1])                                  // Record 0
        #expect(await libEventually { fixture.pushed.count == 3 })
        let album = try fixture.pushedList(2)
        #expect(album.title == "Record 0")
        #expect(await libEventually { fixture.titles(of: album) == ["Play Album", "Song 0", "Song 1", "Song 2"] })
        #expect(fixture.selections.isEmpty, "opening lists never starts music")

        let done = fixture.tap(fixture.items(of: album)[3])                                // Song 2
        #expect(await libEventually { done.value == 1 })
        guard case .tracks(let queue, let start, let shuffled) = try #require(fixture.selections.first) else {
            Issue.record("a song must start the album from that song")
            return
        }
        #expect(queue.count == 3 && start == 2 && !shuffled)
        #expect(fixture.nowPlayingShown == 1, "starting an album from the car shows Now Playing")
    }

    @Test func aPlayRowStartsItsRequestAndAnEmptyOrFailedStartShowsAnAlert() async throws {
        let fixture = try CarLibraryFixture()
        var mode = 0
        let controller = fixture.controller(maximumItems: 12, play: { request, _, isCurrent in
            guard isCurrent() else { throw CancellationError() }
            mode += 1
            if mode == 1 { fixture.selections.append(request); return true }
            if mode == 2 { return false }
            throw URLError(.notConnectedToInternet)
        })
        controller.start()
        defer { controller.stop() }
        _ = fixture.tap(try #require(fixture.items(of: fixture.root).first))
        #expect(await libEventually { fixture.pushed.count == 1 })
        let artists = try fixture.pushedList(0)
        #expect(await libEventually { !fixture.items(of: artists).isEmpty })
        _ = fixture.tap(try #require(fixture.items(of: artists).first))
        #expect(await libEventually { fixture.pushed.count == 2 })
        let page = try fixture.pushedList(1)
        #expect(await libEventually { !fixture.items(of: page).isEmpty })
        let mostPlayed = try #require(fixture.items(of: page).first)

        let first = fixture.tap(mostPlayed)
        #expect(await libEventually { first.value == 1 })
        guard case .artist(let artist) = try #require(fixture.selections.first) else { Issue.record("Most Played plays the artist's songs"); return }
        #expect(artist.id == "ar0" && fixture.errors.isEmpty)
        let second = fixture.tap(mostPlayed)
        #expect(await libEventually { second.value == 1 && fixture.errors.count == 1 })
        #expect(fixture.errors.first == "No songs available for this selection.")
        #expect(fixture.nowPlayingShown == 1, "only the start that worked opened Now Playing")
        let third = fixture.tap(mostPlayed)
        #expect(await libEventually { third.value == 1 && fixture.errors.count == 2 })
        #expect(fixture.errors.last?.hasPrefix("Couldn't play") == true)
    }

    @Test func aFailedLoadOffersRetryAndRetryShowsTheList() async throws {
        let fixture = try CarLibraryFixture()
        fixture.server.failNext(1)
        let controller = fixture.controller()
        controller.start()
        defer { controller.stop() }
        _ = fixture.tap(try #require(fixture.items(of: fixture.root).first))
        #expect(await libEventually { fixture.pushed.count == 1 })
        let list = try fixture.pushedList(0)
        #expect(await libEventually { list.trailingNavigationBarButtons.first?.title == "Retry" })
        #expect(list.emptyViewTitleVariants == ["Couldn't load Artists"] && list.sections.isEmpty)
        controller.retry(list)
        #expect(await libEventually { !fixture.items(of: list).isEmpty })
        #expect(fixture.server.calls.count == 2)
    }

    @Test func disconnectingOrChangingTheAccountDiscardsLateAnswersAndGoesBackToTheRoot() async throws {
        let fixture = try CarLibraryFixture()
        let gate = LibGate()
        fixture.server.gate = gate
        let controller = fixture.controller()
        controller.start()
        _ = fixture.tap(try #require(fixture.items(of: fixture.root).first))
        #expect(await libEventually { fixture.pushed.count == 1 && fixture.server.calls.count == 1 })
        let list = try fixture.pushedList(0)

        fixture.account.session = nil                       // signed out on the phone while the list is loading
        #expect(await libEventually { fixture.poppedToRoot == 1 })
        #expect(fixture.root.emptyViewTitleVariants == ["Sign in to JellyBeat"])
        gate.release()
        for _ in 0..<50 { await Task.yield() }
        #expect(list.sections.isEmpty, "the answer of the old account must not appear")

        controller.stop()
        #expect(fixture.root.sections.isEmpty)
    }

    @Test func aStoppedControllerIgnoresTapsOnItsOldItems() async throws {
        let fixture = try CarLibraryFixture()
        let controller = fixture.controller()
        controller.start()
        let artists = try #require(fixture.items(of: fixture.root).first)
        controller.stop()
        let done = fixture.tap(artists)
        #expect(await libEventually { done.value == 1 }, "the system's completion is always called")
        #expect(fixture.pushed.isEmpty && fixture.server.calls.isEmpty && fixture.selections.isEmpty)
    }
}
