import CarPlay
import Foundation
import JellyCore
import Observation
import Testing
import UIKit
@testable import Ephyrio

private struct CarHomeStore: HomeSnapshotStore {
    let value: HomeSnapshot?
    func load() -> HomeSnapshot? { value }
    func save(_ snapshot: HomeSnapshot) {}
    func clear() {}
}

@MainActor @Observable private final class CarHomeAccount {
    var session: UserSession?
    init(_ session: UserSession?) { self.session = session }
}

@MainActor private final class CarHomeGate {
    var pending: [CheckedContinuation<HomeLoadResult, any Error>] = []
    func load() async throws -> HomeLoadResult {
        if pending.count > 2 { return HomeLoadResult(snapshot: HomeSnapshot()) }
        return try await withCheckedThrowingContinuation { pending.append($0) }
    }
}

private final class SelectionCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func increment() { lock.withLock { count += 1 } }
    var value: Int { lock.withLock { count } }
}

@MainActor private func carEventually(_ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    while !condition(), ContinuousClock.now < deadline { await Task.yield() }
    return condition()
}

@MainActor private final class CarHomeFixture {
    let account: CarHomeAccount
    let template = CPListTemplate(title: "Home", sections: [])
    let gate = CarHomeGate()
    var models: [String: HomeModel] = [:]
    var selections: [PlaybackRequest] = []
    var errors: [String] = []
    var nowPlayingShown = 0
    let track = Track(id: "song", title: "Song", artistName: "Artist", image: ImageRef(itemID: "cover"))

    init(cached: Bool = true, snapshot custom: HomeSnapshot? = nil) throws {
        account = CarHomeAccount(try Self.session("first"))
        let snapshot = custom ?? (cached ? HomeSnapshot(recentlyPlayed: [track], favorites: [.track(track)],
                                                        mixes: [Artist(id: "artist", name: "Artist")], fetchedAt: Date()) : nil)
        models["first"] = HomeModel(store: CarHomeStore(value: snapshot), load: gate.load)
    }

    static func session(_ user: String) throws -> UserSession {
        try JSONDecoder().decode(UserSession.self, from: Data("""
        {"serverURL":"https://carplay.invalid","serverID":"fixture","userID":"\(user)","userName":"Fixture","accessToken":"fixture"}
        """.utf8))
    }

    var expired = false
    var offlineTracks: [Track]?

    func controller(maximumRows: Int = CPListTemplate.maximumItemCount,
                    artwork: @escaping @MainActor (UserSession, ImageRef, Int) async -> UIImage? = { _, _, _ in nil },
                    play: CarPlayHomeController.Play? = nil) -> CarPlayHomeController {
        CarPlayHomeController(template: template, maximumRows: maximumRows, session: { self.account.session },
                              model: { self.models[$0.userID]! }, artwork: artwork,
                              play: play ?? { request, _, isCurrent in
                                  guard isCurrent() else { throw CancellationError() }
                                  self.selections.append(request)
                                  return true
                              }, playbackError: { self.errors.append($0) }, nowPlaying: { self.nowPlayingShown += 1 },
                              sessionExpired: { self.expired }, offlineTracks: { self.offlineTracks })
    }

    func row(_ section: Int = 0) throws -> CPListImageRowItem {
        try #require(template.sections[section].items.first as? CPListImageRowItem)
    }
}

@MainActor @Suite struct CarPlayHomeControllerTests {
    @Test func offlineHomePaginatesDownloadsAndPlaysTheSelectedPosition() async throws {
        let fixture = try CarHomeFixture()
        fixture.offlineTracks = (0..<25).map { Track(id: "offline-\($0)", title: "Offline \($0)", artistName: "Artist") }
        let controller = fixture.controller(maximumRows: 12)
        controller.start(); defer { controller.stop() }
        #expect(fixture.template.sections[0].items.count == 11)
        let next = try #require(fixture.template.sections[0].items.last as? CPListItem)
        #expect(next.text == "Next page")
        let done = SelectionCounter()
        let nextHandler = try #require(next.handler)
        nextHandler(next) { done.increment() }
        #expect(await carEventually { done.value == 1 })
        let song = try #require(fixture.template.sections[0].items[1] as? CPListItem)
        #expect(song.text == "Offline 10")
        let songHandler = try #require(song.handler)
        songHandler(song) { done.increment() }
        #expect(await carEventually { done.value == 2 })
        guard case .tracks(let tracks, let index, let shuffled) = fixture.selections.first else {
            Issue.record("Expected offline queue"); return
        }
        #expect(tracks.count == 25 && index == 10 && !shuffled && fixture.nowPlayingShown == 1)
    }

    @Test func cachedShelvesAppearImmediatelyAndTapsPlayOnlyTheSelectedItem() async throws {
        let fixture = try CarHomeFixture()
        let controller = fixture.controller()
        controller.start()
        defer { controller.stop() }
        #expect(fixture.template.sections.count == 3)
        #expect(try fixture.row().text == "Recently Played")
        #expect(try fixture.row(1).text == "Favorites")
        #expect(try fixture.row(2).text == "Made for You")
        #expect(fixture.selections.isEmpty, "displaying cached music must never start playback")
        let row = try fixture.row()
        let handler = try #require(row.listImageRowHandler)
        let completed = SelectionCounter()
        handler(row, 0) { completed.increment() }
        #expect(await carEventually { completed.value == 1 })
        guard case .track(let selected) = fixture.selections.first else { Issue.record("expected a song selection"); return }
        #expect(selected == fixture.track)
        handler(row, -1) { completed.increment() }
        handler(row, 100) { completed.increment() }
        #expect(await carEventually { completed.value == 3 })
        #expect(fixture.selections.count == 1 && fixture.errors.isEmpty)
    }

    @Test func everyShelfOfThePhoneHomeAppearsAndEachKindOfCardStartsItsOwnRequest() async throws {
        let album = Album(id: "album", title: "Album", artistName: "Artist", image: ImageRef(itemID: "cover"))
        let favorite = Artist(id: "top", name: "Top")
        let mix = Artist(id: "mix", name: "Mix")
        let snapshot = HomeSnapshot(recentlyPlayed: [Track(id: "song", title: "Song", artistName: "Artist")], recentlyAdded: [album],
                                    favorites: [.album(album)], artists: [favorite], mixes: [mix], randomAlbums: [album],
                                    fetchedAt: Date())
        let fixture = try CarHomeFixture(snapshot: snapshot)
        let controller = fixture.controller()
        controller.start()
        defer { controller.stop() }
        let titles = try (0..<fixture.template.sections.count).map { try fixture.row($0).text }
        #expect(titles == ["Recently Played", "Recently Added", "Favorites", "Your Artists", "Made for You", "Explore Your Albums"],
                "the phone's shelves, in the phone's order")
        let completed = SelectionCounter()
        for section in 0..<titles.count {
            let row = try fixture.row(section)
            let handler = try #require(row.listImageRowHandler)
            handler(row, 0) { completed.increment() }
            // A newer selection supersedes one still running (by design), so the next tap waits for this one to finish.
            #expect(await carEventually { completed.value == section + 1 })
        }
        #expect(fixture.selections.count == titles.count && fixture.errors.isEmpty)
        // Recently Played: a song; Recently Added, Favorites (an album) and Explore: the album; Your Artists: that artist's
        // songs; Made for You: a mix.
        var kinds: [String] = []
        for request in fixture.selections {
            if case .track = request { kinds.append("track") }
            else if case .album = request { kinds.append("album") }
            else if case .artist = request { kinds.append("artist") }
            else if case .artistMix = request { kinds.append("mix") }
            else { kinds.append("other") }
        }
        let expected = ["album", "album", "album", "artist", "mix", "track"]
        #expect(kinds.sorted() == expected, "saw \(kinds)")
    }

    @Test func nowPlayingOpensOnlyWhenTheSelectionReallyStartedMusic() async throws {
        let fixture = try CarHomeFixture()
        var started = true
        let controller = fixture.controller(play: { request, _, isCurrent in
            guard isCurrent() else { throw CancellationError() }
            return started
        })
        controller.start()
        defer { controller.stop() }
        let row = try fixture.row()
        let handler = try #require(row.listImageRowHandler)
        let first = SelectionCounter()
        handler(row, 0) { first.increment() }
        #expect(await carEventually { first.value == 1 })
        #expect(fixture.nowPlayingShown == 1, "music started: show Now Playing")
        started = false
        let second = SelectionCounter()
        handler(row, 0) { second.increment() }
        #expect(await carEventually { second.value == 1 && fixture.errors.count == 1 })
        #expect(fixture.nowPlayingShown == 1, "nothing started: stay on the list and say so")
    }

    @Test func loadingFailureRetryAndSuccessfulEmptyHomeHaveDifferentStates() async throws {
        let fixture = try CarHomeFixture(cached: false)
        let controller = fixture.controller()
        controller.start()
        defer { controller.stop() }
        #expect(fixture.template.emptyViewTitleVariants == ["Loading Home…"])
        #expect(await carEventually { fixture.gate.pending.count == 1 })
        fixture.gate.pending[0].resume(throwing: URLError(.notConnectedToInternet))
        #expect(await carEventually {
            fixture.template.trailingNavigationBarButtons.first?.title == "Retry" &&
                fixture.template.emptyViewTitleVariants == ["Couldn't load Home"]
        })
        #expect(fixture.template.emptyViewTitleVariants == ["Couldn't load Home"])
        controller.refresh()
        #expect(await carEventually { fixture.gate.pending.count == 2 })
        fixture.gate.pending[1].resume(returning: HomeLoadResult(snapshot: HomeSnapshot()))
        #expect(await carEventually { fixture.template.emptyViewTitleVariants == ["Your music will appear here"] })
        #expect(fixture.template.sections.isEmpty && fixture.template.trailingNavigationBarButtons.first?.title == "Refresh")
        #expect(fixture.selections.isEmpty)
    }

    @Test func partialRefreshKeepsCachedMusicAndOffersRetryWithoutReplacingTheRoot() async throws {
        let fixture = try CarHomeFixture()
        let controller = fixture.controller(maximumRows: 2)
        controller.start()
        defer { controller.stop() }
        #expect(fixture.template.sections.count == min(2, CPListTemplate.maximumItemCount))
        controller.refresh()
        #expect(await carEventually { fixture.gate.pending.count == 1 })
        fixture.gate.pending[0].resume(returning: HomeLoadResult(snapshot: HomeSnapshot(), failedSections: [.recentlyPlayed, .mixes]))
        #expect(await carEventually { fixture.template.trailingNavigationBarButtons.first?.title == "Retry" })
        #expect(try fixture.row().text == "Recently Played")
        let handler = try #require(fixture.row().listImageRowHandler)
        let completed = SelectionCounter()
        handler(try fixture.row(), 0) { completed.increment() }
        #expect(await carEventually { completed.value == 1 })
        #expect(fixture.selections.count == 1)
    }

    @Test func anExpiredSignInSaysSoInsteadOfAskingToConnectAServer() async throws {
        let fixture = try CarHomeFixture()
        let controller = fixture.controller()
        controller.start()
        defer { controller.stop() }
        fixture.expired = true
        fixture.account.session = nil
        #expect(await carEventually { fixture.template.sections.isEmpty })
        #expect(fixture.template.emptyViewTitleVariants == ["Your sign-in expired"])
        #expect(fixture.template.emptyViewSubtitleVariants == ["Open Ephyrio on your iPhone to sign in again."])
    }

    @Test func signOutClearsContentAndRejectsOldSelectionHandlersBeforeObservationCatchesUp() async throws {
        let fixture = try CarHomeFixture()
        let controller = fixture.controller()
        controller.start()
        defer { controller.stop() }
        let row = try fixture.row()
        let handler = try #require(row.listImageRowHandler)
        fixture.account.session = nil
        let completed = SelectionCounter()
        handler(row, 0) { completed.increment() }
        #expect(await carEventually { completed.value == 1 && fixture.template.sections.isEmpty })
        #expect(fixture.selections.isEmpty)
        #expect(fixture.template.emptyViewTitleVariants == ["Sign in to Ephyrio"])
        #expect(fixture.template.trailingNavigationBarButtons.isEmpty)
        fixture.models["second"] = HomeModel(store: CarHomeStore(value: HomeSnapshot(mixes: [Artist(id: "new", name: "New")], fetchedAt: Date()))) {
            HomeLoadResult(snapshot: HomeSnapshot())
        }
        fixture.account.session = try CarHomeFixture.session("second")
        #expect(await carEventually { fixture.template.sections.count == 1 })
        #expect(try fixture.row().text == "Made for You")
        handler(row, 0) { completed.increment() }
        #expect(await carEventually { completed.value == 2 })
        #expect(fixture.selections.isEmpty)
    }

    @Test func aDisconnectedSelectionFinishesButCannotPlayAfterItsLoadReturns() async throws {
        let fixture = try CarHomeFixture()
        var pending: CheckedContinuation<Void, Never>?
        var played = false
        let controller = fixture.controller(play: { _, _, isCurrent in
            await withCheckedContinuation { pending = $0 }
            guard isCurrent() else { throw CancellationError() }
            played = true
            return true
        })
        controller.start()
        let row = try fixture.row()
        let handler = try #require(row.listImageRowHandler)
        let completed = SelectionCounter()
        handler(row, 0) { completed.increment() }
        #expect(await carEventually { pending != nil })
        controller.stop()
        pending?.resume()
        #expect(await carEventually { completed.value == 1 })
        #expect(!played && fixture.errors.isEmpty && fixture.template.sections.isEmpty)
    }

    @Test func failedPlaybackCompletesAndShowsAnActionableError() async throws {
        let fixture = try CarHomeFixture()
        let controller = fixture.controller(play: { _, _, _ in throw URLError(.notConnectedToInternet) })
        controller.start()
        defer { controller.stop() }
        let row = try fixture.row()
        let handler = try #require(row.listImageRowHandler)
        let completed = SelectionCounter()
        handler(row, 0) { completed.increment() }
        #expect(await carEventually { completed.value == 1 })
        #expect(fixture.errors == ["Couldn't play this selection. Check your connection and try again."])
    }

    @Test func aLateCoverCannotRepopulateADisconnectedOrChangedDisplay() async throws {
        guard #available(iOS 26.0, *) else { return }
        let fixture = try CarHomeFixture()
        var pending: [CheckedContinuation<UIImage?, Never>] = []
        let controller = fixture.controller(artwork: { _, _, _ in
            await withCheckedContinuation { pending.append($0) }
        })
        controller.start()
        let row = try fixture.row()
        let placeholder = row.elements[0].image.pngData()
        #expect(await carEventually { pending.count == 2 })
        let requests = controller.artworkTasks
        fixture.account.session = nil
        #expect(await carEventually { fixture.template.sections.isEmpty })
        let cover = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { context in
            UIColor.red.setFill(); context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        }
        pending.forEach { $0.resume(returning: cover) }
        for request in requests { await request.value }
        controller.stop()
        #expect(row.elements[0].image.pngData() == placeholder)
        #expect(fixture.template.sections.isEmpty)
    }

    @Test func aLoadedCoverUpdatesTheCardAndAnOldRowKeepsItsOriginalSelectionAfterRefresh() async throws {
        guard #available(iOS 26.0, *) else { return }
        let fixture = try CarHomeFixture()
        let cover = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { context in
            UIColor.blue.setFill(); context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        }
        var widths: [Int] = []
        let controller = fixture.controller(artwork: { _, _, width in widths.append(width); return cover })
        controller.start()
        defer { controller.stop() }
        let row = try fixture.row()
        for request in controller.artworkTasks { await request.value }
        #expect(row.elements[0].image.pngData() == cover.pngData())
        #expect(widths.count == 2 && widths.allSatisfy { $0 > 0 && $0 <= 1_600 })
        let handler = try #require(row.listImageRowHandler)
        controller.refresh()
        #expect(await carEventually { fixture.gate.pending.count == 1 })
        fixture.gate.pending[0].resume(returning: HomeLoadResult(snapshot: HomeSnapshot(
            recentlyPlayed: [Track(id: "replacement", title: "New Song", artistName: "Artist")])))
        #expect(await carEventually { (try? fixture.row().elements.first as? CPListImageRowItemCardElement)?.title == "New Song" })
        let completed = SelectionCounter()
        handler(row, 0) { completed.increment() }
        #expect(await carEventually { completed.value == 1 })
        guard case .track(let selected) = fixture.selections.first else { Issue.record("expected original song"); return }
        #expect(selected.id == "song", "an old row must never use an index into the replacement snapshot")
    }

    @Test func madeForYouMixItemsClarifyMixAndSimilarArtistsInCarPlay() throws {
        let fixture = try CarHomeFixture(snapshot: HomeSnapshot(mixes: [Artist(id: "mira", name: "Mira Vale")], fetchedAt: Date()))
        let controller = fixture.controller()
        controller.start(); defer { controller.stop() }
        let row = try fixture.row()
        #expect(row.text == "Made for You")
        if #available(iOS 26.0, *) {
            let element = try #require(row.elements.first as? CPListImageRowItemCardElement)
            #expect(element.title == "Mira Vale Mix")
            #expect(element.subtitle == "Mira Vale & similar")
        } else {
            #expect(row.imageTitles == ["Mira Vale Mix"])
        }
    }
}
