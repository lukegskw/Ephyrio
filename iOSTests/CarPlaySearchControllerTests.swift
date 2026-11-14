import CarPlay
import Foundation
import JellyCore
import Observation
import Testing
import UIKit
@testable import JellyBeat

@MainActor @Observable private final class SearchAccount {
    var session: UserSession? = try! JSONDecoder().decode(UserSession.self, from: Data(#"{"serverURL":"https://search.invalid","serverID":"s","userID":"u","userName":"Fixture","accessToken":"fixture"}"#.utf8))
    var expired = false
}

private actor SearchGate {
    private var continuations: [CheckedContinuation<SearchResults, Never>] = []
    var waiting: Bool { !continuations.isEmpty }
    func wait() async -> SearchResults { await withCheckedContinuation { continuations.append($0) } }
    func release(_ results: SearchResults) { let all = continuations; continuations = []; all.forEach { $0.resume(returning: results) } }
}

@MainActor private func searchEventuallyAsync(_ condition: @MainActor () async -> Bool) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    while !(await condition()), ContinuousClock.now < deadline { await Task.yield() }
    return await condition()
}

private actor SearchProbe {
    private(set) var terms: [String] = []
    private var failed = false
    func fetch(_ term: String) throws -> SearchResults {
        terms.append(term)
        if term == "fail", !failed { failed = true; throw URLError(.notConnectedToInternet) }
        if term == "empty" { return SearchResults() }
        if term == "partial" { return SearchResults(tracks: SearchFixture.results.tracks, failedKinds: 2) }
        return SearchFixture.results
    }
}

@MainActor private func searchEventually(_ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    while !condition(), ContinuousClock.now < deadline { await Task.yield() }
    return condition()
}

@MainActor private final class SearchFixture {
    let account = SearchAccount()
    let root = CPListTemplate(title: "Search", sections: [])
    var requests: [PlaybackRequest] = []
    var pushed: [CPTemplate] = []
    var popped = 0
    var shown = 0
    var errors: [String] = []
    var answers: [[CPListItem]] = []

    nonisolated static var results: SearchResults {
        SearchResults(tracks: [Track(id: "t", title: "Song", artistName: "Musician", image: ImageRef(itemID: "cover"))],
                      albums: [Album(id: "a", title: "Album", artistName: "Musician")],
                      artists: [Artist(id: "ar", name: "Artist")],
                      playlists: [Playlist(id: "p", name: "Playlist")])
    }

    func controller(prepareKeyboard: @escaping @MainActor () async -> Void = {}, isSelected: @escaping @MainActor () -> Bool = { true }, supportsSearch: Bool = true, debounce: Duration = .zero, maximumItems: Int = 12,
                    search: @escaping CarPlaySearchController.Search = { _, _ in SearchFixture.results },
                    play: CarPlaySearchController.Play? = nil,
                    artwork: @escaping @MainActor (UserSession, ImageRef, Int) async -> UIImage? = { _, _, _ in nil }) -> CarPlaySearchController {
        CarPlaySearchController(template: root, maximumItems: maximumItems, supportsSearch: supportsSearch, debounce: debounce,
                                session: { self.account.session }, sessionExpired: { self.account.expired }, search: search, artwork: artwork,
                                play: play ?? { request, _, isCurrent in
                                    guard isCurrent() else { throw CancellationError() }
                                    self.requests.append(request); return true
                                }, push: { self.pushed.append($0) }, popToRoot: { self.popped += 1; self.pushed.removeAll() },
                                prepareKeyboard: prepareKeyboard, isSelected: isSelected, isTop: { self.pushed.last === $0 }, nowPlaying: { self.shown += 1 }, playbackError: { self.errors.append($0) })
    }

    func type(_ text: String, into controller: CarPlaySearchController) {
        controller.searchTemplate(controller.searchTemplate, updatedSearchText: text) { self.answers.append($0) }
    }
    func items(_ template: CPListTemplate) -> [CPListItem] { template.sections.flatMap { $0.items.compactMap { $0 as? CPListItem } } }
    func tap(_ item: CPListItem) { item.handler?(item) {} }
}

@MainActor @Suite struct CarPlaySearchControllerTests {
    @Test func aListRootOpensTheKeyboardAndOlderSystemsNeverOfferAnUnsupportedTemplate() async throws {
        let fixture = SearchFixture()
        let controller = fixture.controller()
        controller.start()
        defer { controller.stop() }
        #expect(controller.searchTemplate.delegate === controller)
        #expect(fixture.items(fixture.root).map(\.text) == ["Search Music"] && fixture.requests.isEmpty)
        fixture.tap(try #require(fixture.items(fixture.root).first))
        #expect(await searchEventually { fixture.pushed.last === controller.searchTemplate })
        let old = SearchFixture()
        let unavailable = old.controller(supportsSearch: false)
        unavailable.start()
        defer { unavailable.stop() }
        #expect(old.items(old.root).first?.text == "Search on your iPhone" && old.items(old.root).first?.isEnabled == false)
        old.type("Anything", into: unavailable)
        #expect(old.answers.count == 1 && old.answers[0].isEmpty && old.pushed.isEmpty)
    }

    @Test func resultsAreGroupedAndEveryKindPlaysThroughTheSharedDispatcher() async throws {
        let fixture = SearchFixture()
        let controller = fixture.controller(maximumItems: 4)
        controller.start()
        defer { controller.stop() }
        fixture.type("music", into: controller)
        #expect(await searchEventually { fixture.answers.count == 1 })
        #expect(fixture.answers[0].map(\.text) == ["Song", "Album", "Artist", "Playlist"])
        #expect(controller.resultsTemplate.sections.map(\.header) == ["Songs", "Albums", "Artists", "Playlists"])
        let items = fixture.items(controller.resultsTemplate)
        #expect(items.count == 4)
        for (index, item) in items.enumerated() {
            fixture.tap(item)
            #expect(await searchEventually { fixture.requests.count == index + 1 && fixture.shown == index + 1 })
        }
        guard case .track(let song) = fixture.requests[0], case .album(let album) = fixture.requests[1],
              case .artist(let artist) = fixture.requests[2], case .playlist(let playlist) = fixture.requests[3] else {
            Issue.record("all four kinds must retain their request"); return
        }
        #expect(song.id == "t" && album.id == "a" && artist.id == "ar" && playlist.id == "p" && fixture.shown == 4)
        var completed = 0
        controller.searchTemplate(controller.searchTemplate, selectedResult: fixture.answers[0][0]) { completed += 1 }
        #expect(await searchEventually { completed == 1 && fixture.requests.count == 5 })
    }

    @Test func submitSkipsTheDebounceAndSupersededAndEmptyQueriesAlwaysComplete() async {
        let fixture = SearchFixture()
        let controller = fixture.controller(debounce: .seconds(60))
        controller.start()
        defer { controller.stop() }
        fixture.type("first", into: controller)
        #expect(fixture.answers.isEmpty)
        fixture.type("second", into: controller)
        #expect(fixture.answers.count == 1 && fixture.answers[0].isEmpty)
        controller.searchTemplateSearchButtonPressed(controller.searchTemplate)
        #expect(await searchEventually { fixture.answers.count == 2 && !fixture.answers[1].isEmpty })
        #expect(fixture.pushed.last === controller.resultsTemplate)
        fixture.type("  \n ", into: controller)
        #expect(fixture.answers.count == 3 && fixture.answers[2].isEmpty && controller.resultsTemplate.sections.isEmpty)
    }

    @Test func aLateAnswerCannotReplaceANewerQueryOrMakeOldRowsPlayable() async throws {
        let fixture = SearchFixture()
        let gate = SearchGate()
        let controller = fixture.controller(search: { _, term in
            if term == "old" { return await gate.wait() }
            return SearchFixture.results
        })
        controller.start()
        defer { controller.stop() }
        fixture.type("old", into: controller)
        #expect(await searchEventuallyAsync { await gate.waiting })
        fixture.type("new", into: controller)
        #expect(await searchEventually { fixture.answers.count == 2 })
        #expect(fixture.answers[0].isEmpty && fixture.answers[1].first?.text == "Song")
        await gate.release(SearchResults(tracks: [Track(id: "late", title: "Late", artistName: "Old")]))
        for _ in 0..<50 { await Task.yield() }
        #expect(fixture.answers.count == 2 && fixture.items(controller.resultsTemplate).first?.text == "Song")
        let old = try #require(fixture.answers[1].first)
        fixture.type("", into: controller)
        var completed = 0
        controller.searchTemplate(controller.searchTemplate, selectedResult: old) { completed += 1 }
        #expect(completed == 1 && fixture.requests.isEmpty)
    }

    @Test func signOutAndDisconnectClearResultsRejectOldTapsAndFinishPendingQueries() async throws {
        let fixture = SearchFixture()
        let gate = SearchGate()
        let controller = fixture.controller(search: { _, term in term == "slow" ? await gate.wait() : SearchFixture.results })
        controller.start()
        fixture.type("music", into: controller)
        #expect(await searchEventually { fixture.answers.count == 1 })
        let old = try #require(fixture.answers[0].first)
        fixture.tap(try #require(fixture.items(fixture.root).first))
        #expect(await searchEventually { !fixture.pushed.isEmpty })
        fixture.type("slow", into: controller)
        #expect(await searchEventuallyAsync { await gate.waiting })
        fixture.account.expired = true
        fixture.account.session = nil
        #expect(await searchEventually { fixture.root.emptyViewTitleVariants == ["Your sign-in expired"] && fixture.answers.count == 2 })
        #expect(fixture.popped == 1 && controller.resultsTemplate.sections.isEmpty && fixture.answers[1].isEmpty)
        await gate.release(SearchFixture.results)
        controller.stop()
        var completed = 0
        controller.searchTemplate(controller.searchTemplate, selectedResult: old) { completed += 1 }
        fixture.type("again", into: controller)
        #expect(completed == 1 && fixture.requests.isEmpty && fixture.answers.count == 3 && fixture.answers[2].isEmpty)
        #expect(controller.searchTemplate.delegate == nil)
    }

    @Test func failuresAndEmptyAndPartialResultsHaveDifferentStatesAndRetryWorks() async throws {
        let fixture = SearchFixture()
        let probe = SearchProbe()
        let controller = fixture.controller(search: { _, term in try await probe.fetch(term) })
        controller.start()
        defer { controller.stop() }
        fixture.type("fail", into: controller)
        #expect(await searchEventually { fixture.answers.count == 1 })
        #expect(controller.resultsTemplate.emptyViewTitleVariants == ["Couldn't search your music"])
        #expect(controller.resultsTemplate.trailingNavigationBarButtons.first?.title == "Retry")
        controller.retry()
        #expect(await searchEventually { fixture.items(controller.resultsTemplate).count == 4 })
        #expect(controller.resultsTemplate.trailingNavigationBarButtons.isEmpty)
        fixture.type("empty", into: controller)
        #expect(await searchEventually { fixture.answers.count == 2 })
        #expect(controller.resultsTemplate.emptyViewTitleVariants == ["No results"] && controller.resultsTemplate.trailingNavigationBarButtons.isEmpty)
        fixture.type("partial", into: controller)
        #expect(await searchEventually { fixture.answers.count == 3 })
        #expect(fixture.items(controller.resultsTemplate).map(\.text) == ["Song"])
        #expect(controller.resultsTemplate.trailingNavigationBarButtons.first?.title == "Retry")
    }

    @Test func onlySuccessfulPlaybackShowsNowPlayingAndErrorsAlwaysComplete() async throws {
        let fixture = SearchFixture()
        var tries = 0
        let controller = fixture.controller(play: { _, _, _ in
            tries += 1
            if tries == 1 { return true }
            if tries == 2 { return false }
            throw URLError(.notConnectedToInternet)
        })
        controller.start()
        defer { controller.stop() }
        fixture.type("music", into: controller)
        #expect(await searchEventually { fixture.answers.count == 1 })
        for index in 0..<3 {
            var completed = 0
            controller.searchTemplate(controller.searchTemplate, selectedResult: fixture.answers[0][0]) { completed += 1 }
            #expect(await searchEventually { completed == 1 && tries == index + 1 })
        }
        #expect(fixture.shown == 1 && fixture.errors == ["No songs available for this selection.", "Couldn't play this selection. Check your connection and try again."])
    }
    @Test func typingOnlyAsksForTheLastTextAfterTheDebounce() async {
        let fixture = SearchFixture()
        let probe = SearchProbe()
        let controller = fixture.controller(debounce: .milliseconds(100), search: { _, term in try await probe.fetch(term) })
        controller.start()
        defer { controller.stop() }
        let started = ContinuousClock.now
        fixture.type("a", into: controller)
        fixture.type("ab", into: controller)
        fixture.type("abc", into: controller)
        #expect(await searchEventually { fixture.answers.count == 3 })
        #expect(await probe.terms == ["abc"])
        #expect(started.duration(to: .now) >= .milliseconds(95), "typing must wait for the debounce before asking")
        #expect(fixture.answers[0].isEmpty && fixture.answers[1].isEmpty && fixture.answers[2].count == 4)
    }

    @Test func disconnectFinishesAPendingSearchAndALateAnswerCannotRefillTheLists() async {
        let fixture = SearchFixture()
        let gate = SearchGate()
        let controller = fixture.controller(search: { _, _ in await gate.wait() })
        controller.start()
        fixture.type("slow", into: controller)
        #expect(await searchEventuallyAsync { await gate.waiting })
        controller.stop()
        #expect(fixture.answers.count == 1 && fixture.answers[0].isEmpty)
        await gate.release(SearchFixture.results)
        for _ in 0..<50 { await Task.yield() }
        #expect(fixture.answers.count == 1 && fixture.root.sections.isEmpty && controller.resultsTemplate.sections.isEmpty)
    }

    @Test func aCoverArrivingAfterTheQueryChangedCannotModifyAnOldResult() async throws {
        let fixture = SearchFixture()
        let gate = SearchGate()
        let cover = try #require(UIImage(systemName: "heart.fill"))
        let controller = fixture.controller(artwork: { _, _, _ in _ = await gate.wait(); return cover })
        controller.start()
        defer { controller.stop() }
        fixture.type("music", into: controller)
        #expect(await searchEventually { fixture.answers.count == 1 })
        let old = try #require(fixture.answers[0].first)
        let placeholder = old.image
        #expect(await searchEventuallyAsync { await gate.waiting })
        fixture.type("", into: controller)
        await gate.release(SearchResults())
        for _ in 0..<50 { await Task.yield() }
        #expect(old.image === placeholder && old.image !== cover)
    }

    @Test func aCoverLoadsAsynchronouslyIntoTheShownResult() async throws {
        let fixture = SearchFixture()
        let cover = try #require(UIImage(systemName: "heart.fill"))
        let controller = fixture.controller(artwork: { _, _, _ in cover })
        controller.start()
        defer { controller.stop() }
        fixture.type("music", into: controller)
        #expect(await searchEventually { fixture.answers.count == 1 && fixture.answers[0].first?.image === cover })
        #expect(await searchEventually { fixture.items(controller.resultsTemplate).first?.image === cover })
    }

    @Test func vehicleKeyboardLimitsBlockNewQueriesAndOldEntryTapsUntilTheLimitIsLifted() async throws {
        let fixture = SearchFixture()
        let probe = SearchProbe()
        let controller = fixture.controller(search: { _, term in try await probe.fetch(term) })
        controller.start()
        defer { controller.stop() }
        let oldEntry = try #require(fixture.items(fixture.root).first)
        controller.updateVehicleLimits([.keyboard, .lists])
        #expect(fixture.items(fixture.root).first?.text == "Keyboard unavailable" && fixture.items(fixture.root).first?.isEnabled == false)
        var completed = 0
        oldEntry.handler?(oldEntry) { completed += 1 }
        #expect(await searchEventually { completed == 1 })
        fixture.type("blocked", into: controller)
        controller.searchTemplateSearchButtonPressed(controller.searchTemplate)
        #expect(fixture.pushed.isEmpty && fixture.answers.count == 1 && fixture.answers[0].isEmpty)
        #expect(await probe.terms.isEmpty)
        controller.updateVehicleLimits(.lists) // a shortened list does not itself prohibit typing
        #expect(fixture.items(fixture.root).map(\.text) == ["Search Music"])
        fixture.type("allowed", into: controller)
        #expect(await searchEventually { fixture.answers.count == 2 && fixture.answers[1].count == 4 })
        #expect(await probe.terms == ["allowed"])
        controller.updateVehicleLimits(.keyboard)
        fixture.account.session = nil
        #expect(await searchEventually { fixture.root.emptyViewTitleVariants == ["Sign in to JellyBeat"] })
        controller.stop()
        controller.updateVehicleLimits([])
        #expect(fixture.root.sections.isEmpty)
    }

    @Test func restrictingAnOpenKeyboardFinishesItsCallbackOnceAndKeepsTheSearchResultsPlayable() async throws {
        let fixture = SearchFixture()
        let gate = SearchGate()
        let controller = fixture.controller(search: { _, _ in await gate.wait() })
        controller.start()
        defer { controller.stop() }
        fixture.tap(try #require(fixture.items(fixture.root).first))
        #expect(await searchEventually { fixture.pushed.last === controller.searchTemplate })
        fixture.type("parked query", into: controller)
        #expect(await searchEventuallyAsync { await gate.waiting })
        controller.updateVehicleLimits([.keyboard, .lists])
        #expect(fixture.popped == 1 && fixture.answers.count == 1 && fixture.answers[0].isEmpty)
        #expect(fixture.items(fixture.root).map(\.text) == ["Search Results"])
        controller.updateVehicleLimits(.keyboard)
        #expect(fixture.popped == 1, "repeated restricted notifications do not pop other screens")
        fixture.type("blocked query", into: controller)
        #expect(fixture.answers.count == 2 && fixture.answers[1].isEmpty)
        await gate.release(SearchFixture.results)
        #expect(await searchEventually { fixture.items(controller.resultsTemplate).count == 4 })
        #expect(fixture.answers.count == 2, "the pending native callback was already completed when restricted")
        fixture.tap(try #require(fixture.items(fixture.root).first))
        #expect(await searchEventually { fixture.pushed.last === controller.resultsTemplate })
        fixture.tap(try #require(fixture.items(controller.resultsTemplate).first))
        #expect(await searchEventually { fixture.requests.count == 1 && fixture.shown == 1 })
        #expect(fixture.errors.isEmpty)
        controller.updateVehicleLimits([])
        #expect(fixture.items(fixture.root).map(\.text) == ["Search Music", "Search Results"])
        #expect(fixture.items(controller.resultsTemplate).count == 4, "lifting the restriction keeps the results")
    }

    @Test func vehicleRestrictionsDoNotCancelAnAuthorizedPlaybackSelectionOrPopItsResults() async throws {
        let fixture = SearchFixture()
        let gate = SearchGate()
        let controller = fixture.controller(play: { request, _, isCurrent in
            _ = await gate.wait()
            guard isCurrent() else { throw CancellationError() }
            fixture.requests.append(request)
            return true
        })
        controller.start()
        defer { controller.stop() }
        fixture.type("music", into: controller)
        #expect(await searchEventually { fixture.answers.count == 1 })
        fixture.tap(try #require(fixture.items(fixture.root).first { $0.text == "Search Results" }))
        #expect(await searchEventually { fixture.pushed.last === controller.resultsTemplate })
        var completed = 0
        controller.searchTemplate(controller.searchTemplate, selectedResult: fixture.answers[0][0]) { completed += 1 }
        #expect(await searchEventuallyAsync { await gate.waiting })
        controller.updateVehicleLimits(.keyboard)
        #expect(fixture.popped == 0 && fixture.pushed.last === controller.resultsTemplate)
        await gate.release(SearchResults())
        #expect(await searchEventually { completed == 1 && fixture.shown == 1 && fixture.requests.count == 1 })
        #expect(fixture.errors.isEmpty)
    }

    @Test func selectingTheSearchTabOpensTheKeyboardImmediatelyAndDoesNotDuplicateIt() async {
        let fixture = SearchFixture()
        var resets = 0
        let controller = fixture.controller(prepareKeyboard: { resets += 1 })
        controller.start()
        defer { controller.stop() }
        controller.activate()
        #expect(await searchEventually { fixture.pushed.last === controller.searchTemplate })
        controller.activate()
        #expect(resets == 1 && fixture.pushed.count == 1 && fixture.requests.isEmpty)
        controller.updateVehicleLimits(.keyboard)
        controller.activate()
        #expect(resets == 1, "vehicle restrictions still prohibit opening the keyboard")
    }

    @Test func aTabSwitchWhileResettingSearchCannotPushTheKeyboardOnAnotherTab() async {
        let fixture = SearchFixture()
        let gate = SearchGate()
        var selected = true
        let controller = fixture.controller(prepareKeyboard: { _ = await gate.wait() }, isSelected: { selected })
        controller.start()
        defer { controller.stop() }
        controller.activate()
        #expect(await searchEventuallyAsync { await gate.waiting })
        selected = false
        await gate.release(SearchResults())
        for _ in 0..<50 { await Task.yield() }
        #expect(fixture.pushed.isEmpty)
    }

}

@MainActor @Suite struct CarPlaySearchAssistantTests {
    @Test(arguments: [false, true]) func siriIsFirstInSearchAndResultsEvenWithoutKeyboardSupport(supportsSearch: Bool) async {
        let f = SearchFixture()
        let controller = f.controller(supportsSearch: supportsSearch)
        controller.start()
        defer { controller.stop() }
        #expect(f.root.assistantCellConfiguration?.position == .top)
        #expect(controller.resultsTemplate.assistantCellConfiguration?.position == .top)
        if supportsSearch {
            f.type("Music", into: controller)
            #expect(await searchEventually { f.answers.count == 1 })
        }
        for limits: CPLimitableUserInterface in [.keyboard, [.keyboard, .lists], [], .lists, []] {
            f.root.assistantCellConfiguration = CPAssistantCellConfiguration(position: .bottom, visibility: .always, assistantAction: .playMedia)
            controller.updateVehicleLimits(limits)
            #expect(f.root.assistantCellConfiguration?.position == .top)
            #expect(controller.resultsTemplate.assistantCellConfiguration?.position == .top)
            #expect(f.root.assistantCellConfiguration?.assistantAction == .playMedia)
        }
        f.account.session = nil
        #expect(await searchEventually { f.root.assistantCellConfiguration == nil && controller.resultsTemplate.assistantCellConfiguration == nil })
        #expect(f.requests.isEmpty)
    }
}

@MainActor @Suite struct CarPlayEmptySearchAssistantTests {
    @Test func coldRestrictedSearchKeepsARealListSoTheSystemCanShowSiri() async {
        let f = SearchFixture()
        let c = f.controller(search: { _, _ in SearchResults() })
        c.start()
        defer { c.stop() }
        for _ in 0..<3 {
            c.updateVehicleLimits([.keyboard, .lists])
            let rows = f.items(f.root)
            #expect(rows.count == 1 && rows.first?.text == "Keyboard unavailable")
            #expect(rows.first?.isEnabled == false && rows.first?.handler == nil)
            #expect(f.root.assistantCellConfiguration?.position == .top)
            c.activate()
            #expect(f.pushed.isEmpty && f.requests.isEmpty)
            c.updateVehicleLimits([])
            #expect(f.items(f.root).first?.text == "Search Music")
        }
        f.type("Empty", into: c)
        #expect(await searchEventually { !c.resultsTemplate.sections.isEmpty })
        #expect(c.resultsTemplate.assistantCellConfiguration?.position == .top)
        #expect(f.items(c.resultsTemplate).first?.text == "No results")
        #expect(f.items(c.resultsTemplate).first?.isEnabled == false)
    }
}
