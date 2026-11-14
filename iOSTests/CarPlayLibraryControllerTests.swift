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
    private var capacities: [Int] = []
    private var failures = 0
    var gate: LibGate?

    var calls: [(CarPlayList, Int)] { lock.withLock { asked } }
    var limits: [Int] { lock.withLock { capacities } }
    func failNext(_ count: Int) { lock.withLock { failures = count } }

    var library: CarPlayLibrary {
        CarPlayLibrary { [self] list, page, maximum in
            let shouldFail = lock.withLock { () -> Bool in
                asked.append((list, page))
                capacities.append(maximum)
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
        case .index(let kind, let group):
            return CarPlayLibrary.indexPage(kind, group: group, page: page, maximumItems: maximum)
        case .letter(let kind, let letter):
            return CarPlayListPage(rows: [CarPlayRow(title: "A–Z Index", action: .replace(.index(kind))),
                                         CarPlayRow(title: String(letter) + " Artist", action: .open(.artist(Artist(id: "indexed", name: "Indexed Artist"))))],
                                   page: 0, pageCount: 1)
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
        case .playlists:
            for index in 0..<9 {
                let playlist = Playlist(id: "p\(index)", name: "Playlist \(index)", trackCount: 3, image: ImageRef(itemID: "p\(index)"))
                rows.append(CarPlayRow(title: playlist.name, image: playlist.image, action: .open(.playlist(playlist))))
            }
        case .playlist:
            let tracks = [Track(id: "a", title: "Repeated", artistName: "One"), Track(id: "b", title: "Middle", artistName: "Two"),
                          Track(id: "a", title: "Repeated", artistName: "One")]
            rows.append(CarPlayRow(title: "Play Playlist", action: .play(.tracks(tracks, startingAt: 0, shuffled: false))))
            rows.append(CarPlayRow(title: "Shuffle", action: .play(.tracks(tracks, startingAt: nil, shuffled: true))))
            rows += tracks.enumerated().map { CarPlayRow(title: $0.element.title, action: .play(.tracks(tracks, startingAt: $0.offset, shuffled: false))) }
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
    var pageActions: [ObjectIdentifier: @MainActor () -> Void] = [:]

    init(signedIn: Bool = true) throws {
        let session = try JSONDecoder().decode(UserSession.self, from: Data("""
        {"serverURL":"https://carplay.invalid","serverID":"fixture","userID":"first","userName":"Fixture","accessToken":"fixture"}
        """.utf8))
        account = LibAccount(signedIn ? session : nil)
    }

    var expired = false

    func controller(maximumItems: Int? = 6, rootList: CarPlayList? = nil, play: CarPlayLibraryController.Play? = nil,
                    capacity: @escaping @MainActor () -> Int = { CPListTemplate.maximumItemCount }) -> CarPlayLibraryController {
        CarPlayLibraryController(template: root, rootList: rootList, maximumItems: maximumItems,
                                 maximumItemsProvider: capacity, makePageButton: { title, action in
                                     let button = CPBarButton(title: title, handler: nil)
                                     self.pageActions[ObjectIdentifier(button)] = action
                                     return button
                                 }, session: { self.account.session },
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

    func tapPageButton(_ button: CPBarButton) throws {
        let action = try #require(pageActions[ObjectIdentifier(button)])
        action()
    }
}

@MainActor @Suite struct CarPlayLibraryControllerTests {
    @Test func theRootOffersArtistsAndAlbumsAndAnAccountlessRootOffersNothing() throws {
        let fixture = try CarLibraryFixture()
        let controller = fixture.controller()
        controller.start()
        defer { controller.stop() }
        #expect(fixture.titles(of: fixture.root) == ["Artists", "Albums", "Artists A–Z", "Albums A–Z"])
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

@MainActor @Suite struct CarPlayPlaylistControllerTests {
    @Test func thePlaylistTabPagesAtItsRootAndPlaysTheWholePlaylistFromADuplicateSong() async throws {
        let fixture = try CarLibraryFixture()
        let controller = fixture.controller(maximumItems: 4, rootList: .playlists)
        controller.start()
        defer { controller.stop() }
        #expect(await libEventually { fixture.titles(of: fixture.root) == ["Playlist 0", "Playlist 1", "Next Page"] })
        #expect(fixture.pushed.isEmpty && fixture.selections.isEmpty, "the playlists are the tab root, browsing never plays")
        let next = try #require(fixture.items(of: fixture.root).last)
        _ = fixture.tap(next)
        #expect(await libEventually { fixture.titles(of: fixture.root) == ["Previous Page", "Playlist 2", "Playlist 3", "Next Page"] })
        _ = fixture.tap(fixture.items(of: fixture.root)[1])
        #expect(await libEventually { fixture.pushed.count == 1 })
        let playlist = try fixture.pushedList(0)
        #expect(playlist.title == "Playlist 2")
        #expect(await libEventually { fixture.titles(of: playlist) == ["Play Playlist", "Shuffle", "Next Page"] })
        for index in [0, 1] {
            let done = fixture.tap(fixture.items(of: playlist)[index])
            #expect(await libEventually { done.value == 1 })
        }
        _ = fixture.tap(try #require(fixture.items(of: playlist).last))
        #expect(await libEventually { fixture.titles(of: playlist) == ["Previous Page", "Repeated", "Middle", "Next Page"] })
        _ = fixture.tap(try #require(fixture.items(of: playlist).last))
        #expect(await libEventually { fixture.titles(of: playlist) == ["Previous Page", "Repeated"] })
        let oldSong = try #require(fixture.items(of: playlist).last)
        let done = fixture.tap(oldSong)
        #expect(await libEventually { done.value == 1 && fixture.selections.count == 3 })
        guard case .tracks(let tracks, let start, let shuffled) = fixture.selections[2],
              case .tracks(_, let playStart, let playShuffle) = fixture.selections[0],
              case .tracks(_, let shuffleStart, let shuffle) = fixture.selections[1] else {
            Issue.record("all three playlist actions must play tracks"); return
        }
        #expect(tracks.map(\.id) == ["a", "b", "a"] && start == 2 && !shuffled)
        #expect(playStart == 0 && !playShuffle && shuffleStart == nil && shuffle)
        #expect(fixture.nowPlayingShown == 3)
        fixture.account.session = nil
        #expect(await libEventually { fixture.root.sections.isEmpty && playlist.sections.isEmpty })
        let rejected = fixture.tap(oldSong)
        #expect(await libEventually { rejected.value == 1 })
        #expect(fixture.selections.count == 3 && fixture.poppedToRoot == 1)
    }

    @Test func thePlaylistRootCanRetryAndRejectsALateAnswerAfterDisconnect() async throws {
        let fixture = try CarLibraryFixture()
        fixture.server.failNext(1)
        let controller = fixture.controller(rootList: .playlists)
        controller.start()
        #expect(await libEventually { fixture.root.trailingNavigationBarButtons.first?.title == "Retry" })
        controller.retry(fixture.root)
        #expect(await libEventually { fixture.titles(of: fixture.root).contains("Playlist 0") })
        #expect(fixture.server.calls.count == 2 && fixture.pushed.isEmpty)
        controller.stop()
        let gate = LibGate()
        fixture.server.gate = gate
        controller.start()
        #expect(await libEventually { fixture.server.calls.count == 3 })
        controller.stop()
        gate.release()
        for _ in 0..<50 { await Task.yield() }
        #expect(fixture.root.sections.isEmpty && fixture.selections.isEmpty)
    }
}

@MainActor @Suite struct CarPlayChangingListLimitsTests {
    @Test func movingRepagesTheOpenLibraryAndHeaderButtonsReachEveryArtistBeforeRestoringTheFullList() async throws {
        let fixture = try CarLibraryFixture()
        var capacity = 40
        let controller = fixture.controller(maximumItems: nil, capacity: { capacity })
        controller.start()
        defer { controller.stop() }
        _ = fixture.tap(try #require(fixture.items(of: fixture.root).first))
        #expect(await libEventually { fixture.pushed.count == 1 })
        let artists = try fixture.pushedList(0)
        #expect(await libEventually { fixture.items(of: artists).count == 25 })
        #expect(artists.trailingNavigationBarButtons.isEmpty)

        capacity = 13
        controller.updateVehicleLimits(.lists)
        #expect(await libEventually { fixture.titles(of: artists) == ["Next Page"] + (0..<10).map { "Artist \($0)" } })
        #expect(fixture.server.limits.last == 12)
        let staleNext = try #require(artists.trailingNavigationBarButtons.first { $0.title == "Next" })
        var seen = fixture.titles(of: artists).filter { $0.hasPrefix("Artist ") }
        try fixture.tapPageButton(staleNext)
        #expect(await libEventually { fixture.titles(of: artists).contains("Artist 10") })
        #expect(fixture.items(of: artists).count == 12)
        #expect(artists.trailingNavigationBarButtons.map(\.title) == ["Previous", "Next"])
        seen += fixture.titles(of: artists).filter { $0.hasPrefix("Artist ") }
        let page = fixture.titles(of: artists)
        try fixture.tapPageButton(staleNext)
        #expect(fixture.titles(of: artists) == page, "a button retained from the old page cannot reload a newer one")
        try fixture.tapPageButton(try #require(artists.trailingNavigationBarButtons.first { $0.title == "Next" }))
        #expect(await libEventually { fixture.titles(of: artists).contains("Artist 24") })
        seen += fixture.titles(of: artists).filter { $0.hasPrefix("Artist ") }
        #expect(seen == (0..<25).map { "Artist \($0)" }, "header navigation leaves no inaccessible artists")
        #expect(artists.trailingNavigationBarButtons.map(\.title) == ["Previous"])

        capacity = 40
        controller.updateVehicleLimits([])
        #expect(await libEventually { fixture.items(of: artists).count == 25 && artists.trailingNavigationBarButtons.isEmpty })
        #expect(fixture.selections.isEmpty && fixture.nowPlayingShown == 0, "a vehicle limit never starts audio")
    }

    @Test func startingRestrictedCanExpandBothThePlaylistRootAndItsSongsWithoutPlaying() async throws {
        let fixture = try CarLibraryFixture()
        var capacity = 4
        let controller = fixture.controller(maximumItems: nil, rootList: .playlists, capacity: { capacity })
        controller.start()
        controller.updateVehicleLimits(.lists)
        defer { controller.stop() }
        #expect(await libEventually { fixture.titles(of: fixture.root) == ["Next Page", "Playlist 0", "Playlist 1"] })
        _ = fixture.tap(try #require(fixture.items(of: fixture.root).first { $0.text == "Playlist 0" }))
        #expect(await libEventually { fixture.pushed.count == 1 })
        let songs = try fixture.pushedList(0)
        #expect(await libEventually { fixture.titles(of: songs) == ["Next Page", "Play Playlist", "Shuffle"] })
        capacity = 13
        controller.updateVehicleLimits([])
        #expect(await libEventually { fixture.items(of: fixture.root).count == 9 && fixture.items(of: songs).count == 5 })
        #expect(fixture.root.trailingNavigationBarButtons.isEmpty && songs.trailingNavigationBarButtons.isEmpty)
        #expect(fixture.selections.isEmpty && fixture.nowPlayingShown == 0)
    }

    @Test func aCapacityChangeDuringAnUncancellableLoadIsRecheckedBeforeRendering() async throws {
        let fixture = try CarLibraryFixture()
        let gate = LibGate()
        fixture.server.gate = gate
        var capacity = 40
        let controller = fixture.controller(maximumItems: nil, capacity: { capacity })
        controller.start()
        defer { controller.stop(); gate.release() }
        _ = fixture.tap(try #require(fixture.items(of: fixture.root).first))
        #expect(await libEventually { fixture.server.calls.count == 1 })
        let artists = try fixture.pushedList(0)
        capacity = 5 // The native value may update before the delegate notification is delivered.
        gate.release()
        #expect(await libEventually { fixture.server.calls.count == 2 && fixture.items(of: artists).count == 4 })
        #expect(fixture.server.limits == [40, 5])
        #expect(fixture.titles(of: artists) == ["Artist 0", "Artist 1", "Artist 2", "Next Page"])
        #expect(artists.trailingNavigationBarButtons.map(\.title) == ["Next"])
    }
}

@MainActor @Suite struct CarPlayIndexControllerTests {
    @Test func indexGroupsAndLettersReuseOneTemplateAndIgnoreStaleRows() async throws {
        let f = try CarLibraryFixture()
        let controller = f.controller(maximumItems: 12)
        controller.start()
        defer { controller.stop() }
        #expect(f.root.assistantCellConfiguration?.assistantAction == .playMedia)
        _ = f.tap(try #require(f.items(of: f.root).first { $0.text == "Artists A–Z" }))
        #expect(await libEventually { f.pushed.count == 1 })
        let list = try f.pushedList(0)
        #expect(await libEventually { f.titles(of: list).contains("A–C") })
        let oldGroup = try #require(f.items(of: list).first { $0.text == "A–C" })
        _ = f.tap(oldGroup)
        #expect(await libEventually { f.titles(of: list) == ["A–Z Index", "A", "B", "C"] })
        _ = f.tap(try #require(f.items(of: list).first { $0.text == "B" }))
        #expect(await libEventually { f.titles(of: list) == ["A–Z Index", "B Artist"] })
        let done = f.tap(oldGroup)
        #expect(await libEventually { done.value == 1 })
        #expect(f.titles(of: list) == ["A–Z Index", "B Artist"] && f.pushed.count == 1)
        _ = f.tap(try #require(f.items(of: list).first { $0.text == "B Artist" }))
        #expect(await libEventually { f.pushed.count == 2 })
        #expect(f.selections.isEmpty, "index navigation must preserve song browsing")
    }
    @Test func drivingUsesShortPagesAndKeepsNextBeforeTheTruncatedTail() async throws {
        let f = try CarLibraryFixture()
        let controller = f.controller(maximumItems: nil, capacity: { 1_000 })
        controller.start()
        defer { controller.stop() }
        controller.updateVehicleLimits(.lists)
        _ = f.tap(try #require(f.items(of: f.root).first))
        #expect(await libEventually { f.pushed.count == 1 })
        let list = try f.pushedList(0)
        #expect(await libEventually { f.titles(of: list).first == "Next Page" })
        #expect(f.items(of: list).count <= 12 && f.server.limits.last == 12)
        _ = f.tap(try #require(f.items(of: list).first))
        #expect(await libEventually { f.titles(of: list).starts(with: ["Previous Page", "Next Page"]) })
        controller.updateVehicleLimits([])
        #expect(await libEventually { f.items(of: list).count == 25 })
        #expect(f.selections.isEmpty)
    }
}

@MainActor @Suite struct CarPlayAssistantPlacementTests {
    @Test(arguments: [false, true]) func libraryAndPlaylistsKeepSiriFirstAcrossLimitChangesAndClearItOnSignOut(playlists: Bool) async throws {
        let f = try CarLibraryFixture()
        var capacity = 40
        let controller = f.controller(maximumItems: nil, rootList: playlists ? .playlists : nil, capacity: { capacity })
        controller.start()
        defer { controller.stop() }
        #expect(f.root.assistantCellConfiguration?.position == .top)
        #expect(f.root.assistantCellConfiguration?.visibility == .always)
        #expect(f.root.assistantCellConfiguration?.assistantAction == .playMedia)
        for limited in [true, false, true, false] {
            // Simulate the vehicle rebuilding its assistant placement when the limit changes.
            f.root.assistantCellConfiguration = CPAssistantCellConfiguration(position: .bottom, visibility: .always, assistantAction: .playMedia)
            capacity = limited ? 13 : 40
            controller.updateVehicleLimits(limited ? .lists : [])
            #expect(f.root.assistantCellConfiguration?.position == .top)
        }
        f.account.session = nil
        #expect(await libEventually { f.root.assistantCellConfiguration == nil })
        #expect(f.selections.isEmpty)
    }
}
