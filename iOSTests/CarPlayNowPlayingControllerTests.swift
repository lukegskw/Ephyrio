import CarPlay
import Foundation
import JellyCore
import Testing
import UIKit
@testable import JellyBeat

@MainActor private func nowEventually(_ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    while !condition(), ContinuousClock.now < deadline { await Task.yield() }
    return condition()
}

/// A player that is playing "Low Tide", with "Glass Tides" and "Harbor Lights over the Northern Coast" queued after it.
@MainActor private final class NowPlayingFixture {
    let player = ShellPreview.player(queued: true)
    var pushed: [CPTemplate] = []
    var popped = 0
    var visible = false
    var favoriteCalls: [(String, Bool)] = []
    var favoriteReads: [String] = []
    var readFavorite: (@MainActor (String) async -> Void)?
    var signedIn = true
    let template = CPNowPlayingTemplate.shared

    func controller(maximumItems: Int = 12) throws -> CarPlayNowPlayingController {
        let session = try JSONDecoder().decode(UserSession.self, from: Data("""
        {"serverURL":"https://carplay.invalid","serverID":"fixture","userID":"first","userName":"Fixture","accessToken":"fixture"}
        """.utf8))
        return CarPlayNowPlayingController(
            template: template, player: player, maximumItems: maximumItems,
            session: { self.signedIn ? session : nil },
            setFavorite: { id, wanted in
                self.favoriteCalls.append((id, wanted))
                self.player.setFavorite(wanted, forTrackID: id)
                return true
            },
            artwork: { _, _, _ in nil },
            push: { self.pushed.append($0) }, pop: { self.popped += 1 }, isVisible: { self.visible },
            refreshFavorite: { id in self.favoriteReads.append(id); await self.readFavorite?(id) })
    }

    func titles(of list: CPListTemplate) -> [String] {
        list.sections.flatMap { $0.items.compactMap { ($0 as? CPListItem)?.text } }
    }
}

/// The Now Playing template is one shared object of the process, so these run one after another.
@MainActor @Suite(.serialized) struct CarPlayNowPlayingControllerTests {
    @Test func aRestoredHeartIsRefreshedOnConnectionAndTrackChangesWithoutARefreshLoop() async throws {
        let fixture = NowPlayingFixture()
        fixture.readFavorite = { id in fixture.player.setFavorite(true, forTrackID: id) }
        let controller = try fixture.controller(); controller.start()
        defer { controller.stop() }
        let first = try #require(fixture.player.currentTrack?.id)
        #expect(await nowEventually { fixture.favoriteReads == [first] && fixture.template.nowPlayingButtons.last?.isSelected == true })
        fixture.player.next()
        let next = try #require(fixture.player.currentTrack?.id)
        #expect(await nowEventually { fixture.favoriteReads == [first, next] })
        #expect(fixture.favoriteCalls.isEmpty)
    }
    @Test func startingSetsUpTheUpNextButtonAndThreeButtonsAndStoppingRemovesThem() throws {
        let fixture = try NowPlayingFixture()
        let controller = try fixture.controller()
        controller.start()
        #expect(fixture.template.isUpNextButtonEnabled && fixture.template.upNextTitle == "Up Next")
        #expect(fixture.template.nowPlayingButtons.count == 3, "Shuffle, Repeat and Favorite")
        #expect(fixture.template.nowPlayingButtons.map(\.isSelected) == [false, false, false])
        controller.stop()
        #expect(!fixture.template.isUpNextButtonEnabled && fixture.template.nowPlayingButtons.isEmpty)
    }

    @Test func theButtonsFollowTheOnePlayer() async throws {
        let fixture = try NowPlayingFixture()
        let controller = try fixture.controller()
        controller.start()
        defer { controller.stop() }
        fixture.player.setShuffle(true)
        #expect(await nowEventually { fixture.template.nowPlayingButtons.first?.isSelected == true })
        fixture.player.setRepeat(.all)
        #expect(await nowEventually { fixture.template.nowPlayingButtons[1].isSelected })
        let id = try #require(fixture.player.currentTrack?.id)
        fixture.player.setFavorite(true, forTrackID: id)
        #expect(await nowEventually { fixture.template.nowPlayingButtons[2].isSelected })
        fixture.player.setShuffle(false)
        fixture.player.setRepeat(.off)
        #expect(await nowEventually { fixture.template.nowPlayingButtons.prefix(2).allSatisfy { !$0.isSelected } })
        fixture.player.stop()
        #expect(await nowEventually { !fixture.template.nowPlayingButtons[2].isEnabled }, "nothing playing: nothing to favorite")
    }

    @Test func eachButtonDoesItsJobOnThePlayer() async throws {
        let fixture = try NowPlayingFixture()
        let controller = try fixture.controller()
        controller.start()
        defer { controller.stop() }
        controller.toggleShuffle()
        #expect(fixture.player.isShuffled)
        controller.toggleShuffle()
        #expect(!fixture.player.isShuffled)
        var modes: [RepeatMode] = []
        for _ in 0..<3 { controller.cycleRepeat(); modes.append(fixture.player.repeatMode) }
        #expect(modes == [.all, .one, .off])

        let id = try #require(fixture.player.currentTrack?.id)
        controller.toggleFavorite()
        #expect(await nowEventually { fixture.player.currentTrack?.isFavorite == true })
        #expect(fixture.favoriteCalls.count == 1 && fixture.favoriteCalls[0].0 == id && fixture.favoriteCalls[0].1)
        controller.toggleFavorite()
        #expect(await nowEventually { fixture.player.currentTrack?.isFavorite == false })
        #expect(fixture.favoriteCalls.last?.1 == false)
    }

    @Test func aSignedOutDisplayCannotFavorite() throws {
        let fixture = try NowPlayingFixture()
        fixture.signedIn = false
        let controller = try fixture.controller()
        controller.start()
        defer { controller.stop() }
        controller.toggleFavorite()
        #expect(fixture.favoriteCalls.isEmpty)
    }

    @Test func upNextListsWhatComesAfterTheCurrentSongAndATapStartsThatEntry() async throws {
        let fixture = try NowPlayingFixture()
        let controller = try fixture.controller()
        controller.start()
        defer { controller.stop() }
        controller.nowPlayingTemplateUpNextButtonTapped(fixture.template)          // the system's own entry point
        #expect(await nowEventually { fixture.pushed.count == 1 })
        let list = try #require(fixture.pushed[0] as? CPListTemplate)
        #expect(list.title == "Up Next")
        #expect(fixture.titles(of: list) == ["Glass Tides", "Harbor Lights over the Northern Coast"])

        let item = try #require(list.sections.first?.items.last as? CPListItem)
        let done = LibNowCounter()
        item.handler?(item) { done.increment() }
        #expect(await nowEventually { done.value == 1 })
        #expect(fixture.player.currentTrack?.title == "Harbor Lights over the Northern Coast")
        #expect(fixture.popped == 1, "back to Now Playing")
    }

    @Test func anEntryThatLeftTheQueueIsIgnoredAndTheLimitCutsTheList() async throws {
        let fixture = try NowPlayingFixture()
        let controller = try fixture.controller(maximumItems: 1)
        controller.start()
        defer { controller.stop() }
        controller.showUpNext()
        let list = try #require(fixture.pushed.first as? CPListTemplate)
        #expect(fixture.titles(of: list) == ["Glass Tides"], "the display's limit applies")
        fixture.player.removeFromQueue(at: 1)                                        // Glass Tides leaves the queue meanwhile
        let item = try #require(list.sections.first?.items.first as? CPListItem)
        let done = LibNowCounter()
        item.handler?(item) { done.increment() }
        #expect(await nowEventually { done.value == 1 })
        #expect(fixture.player.currentTrack?.title == "Low Tide" && fixture.popped == 0, "no jump to an entry that is gone")
    }

    @Test func nowPlayingOpensOnceWhenMusicStartsAndNotWhileItIsAlreadyShowing() throws {
        let fixture = try NowPlayingFixture()
        let controller = try fixture.controller()
        controller.start()
        controller.present()
        #expect(fixture.pushed.count == 1 && fixture.pushed[0] === fixture.template)
        fixture.visible = true
        controller.present()
        #expect(fixture.pushed.count == 1, "already on top: do not push it again")
        controller.stop()
        fixture.visible = false
        controller.present()
        #expect(fixture.pushed.count == 1, "a disconnected display opens nothing")
    }
}

private final class LibNowCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func increment() { lock.withLock { count += 1 } }
    var value: Int { lock.withLock { count } }
}
