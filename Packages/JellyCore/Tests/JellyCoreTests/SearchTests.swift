import Foundation
import Testing
@testable import JellyCore

private let clientInfo = ClientInfo(deviceName: "Test", deviceId: "dev", version: "1")

private func library(_ host: String) -> LibraryClient {
    let session = UserSession(serverURL: URL(string: "https://\(host)")!, serverID: "s", userID: "user-1", userName: "lucas", accessToken: "tok")
    return LibraryClient(session: session, client: clientInfo, urlSession: MockURLProtocol.makeSession())
}

private func itemJSON(_ type: String, _ id: String, _ name: String) -> String {
    #"{"Id":"\#(id)","Type":"\#(type)","Name":"\#(name)"}"#
}

private func listJSON(_ items: [String]) -> Data {
    Data(#"{"Items":[\#(items.joined(separator: ","))],"TotalRecordCount":\#(items.count)}"#.utf8)
}

private func params(_ url: URL?) -> [String: String] {
    Dictionary(uniqueKeysWithValues: (URLComponents(url: url!, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
}

@Suite struct SearchQueryTests {
    @Test func theTermIsAskedOfFourKindsAtOnce() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "search-ok.test") { request in
            recorder.record(request)
            let p = params(request.url)
            if request.url?.path == "/Artists/AlbumArtists" { return (httpResponse(request.url), listJSON([itemJSON("MusicArtist", "ar1", "Nova Reyes")])) }
            switch p["IncludeItemTypes"] {
            case "Audio": return (httpResponse(request.url), listJSON([itemJSON("Audio", "t1", "Nova Song"), itemJSON("Audio", "t1", "Nova Song")]))
            case "MusicAlbum": return (httpResponse(request.url), listJSON([itemJSON("MusicAlbum", "al1", "Nova Album")]))
            default: return (httpResponse(request.url), listJSON([itemJSON("Playlist", "pl1", "Nova Mix")]))
            }
        }
        let found = try await library("search-ok.test").search("  nova ", limit: 5)

        #expect(found.tracks.map(\.id) == ["t1"], "the same song twice is shown once")
        #expect(found.albums.map(\.id) == ["al1"])
        #expect(found.artists.map(\.id) == ["ar1"])
        #expect(found.playlists.map(\.id) == ["pl1"])
        #expect(found.failedKinds == 0)
        let sent = recorder.recorded.map { params($0.url) }
        #expect(sent.count == 4)
        #expect(sent.allSatisfy { $0["SearchTerm"] == "nova" && $0["Limit"] == "5" }, "the term is trimmed and every kind is limited")
        #expect(sent.contains { $0["IncludeItemTypes"] == "Playlist" && $0["MediaTypes"] == "Audio" }, "only music playlists")
        #expect(sent.allSatisfy { Set($0.keys).count == $0.count })
    }

    @Test func oneKindFailingDoesNotHideTheOthers() async throws {
        MockURLProtocol.register(host: "search-partial.test") { request in
            if params(request.url)["IncludeItemTypes"] == "MusicAlbum" { return (httpResponse(request.url, status: 500), Data()) }
            return (httpResponse(request.url), listJSON([itemJSON("Audio", "t1", "Song")]))
        }
        let found = try await library("search-partial.test").search("x")
        #expect(found.tracks.count == 1)
        #expect(found.failedKinds == 1)
    }

    @Test func everyKindFailingIsAnError() async {
        MockURLProtocol.register(host: "search-401.test") { request in (httpResponse(request.url, status: 401), Data()) }
        await #expect(throws: LibraryError.unauthorized) { try await library("search-401.test").search("x") }
    }

    @Test func anEmptyTermAsksNobody() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "search-empty.test") { request in recorder.record(request); return (httpResponse(request.url), listJSON([])) }
        let found = try await library("search-empty.test").search("   ")
        #expect(found.isEmpty)
        #expect(recorder.recorded.isEmpty)
    }
}

private final class SearchSource: @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [String] = []
    private var failing: Bool
    private let slow: [String: Duration]

    /// `slow` terms take that long and finish even when cancelled (cancelling is only a request).
    init(slow: [String: Duration] = [:], failing: Bool = false) { self.slow = slow; self.failing = failing }

    var terms: [String] { lock.withLock { asked } }
    func stopFailing() { lock.withLock { failing = false } }

    func search(_ term: String) async throws -> SearchResults {
        let fail = lock.withLock { asked.append(term); return failing }
        if let wait = slow[term] { await Task.detached { try? await Task.sleep(for: wait) }.value }
        if fail { throw LibraryError.unreachable(.notConnectedToInternet) }
        return SearchResults(tracks: [Track(id: term, title: "Song for \(term)", artistName: "A")])
    }
}

@MainActor private func eventually(_ timeout: Double = 3, _ condition: () -> Bool) async -> Bool {
    let end = ContinuousClock.now + .seconds(timeout)
    while ContinuousClock.now < end {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

@MainActor @Suite struct SearchModelTests {
    private func model(_ source: SearchSource, debounce: Duration = .milliseconds(60), store: any RecentSearchStore = InMemoryRecentSearches()) -> SearchModel {
        SearchModel(debounce: debounce, store: store) { try await source.search($0) }
    }

    @Test func typingWaitsAndThenAsksOnlyForTheLastText() async {
        let source = SearchSource()
        let search = model(source)
        search.setQuery("n")
        search.setQuery("no")
        search.setQuery("nov")
        #expect(source.terms.isEmpty, "nothing is asked while the user is still typing")
        #expect(search.phase == .searching)

        #expect(await eventually { search.phase == .results })
        #expect(source.terms == ["nov"], "the keys typed in between were never sent")
        #expect(search.results.tracks.first?.id == "nov")
    }

    @Test func clearingTheTextCancelsAndGoesBackToIdle() async {
        let source = SearchSource()
        let search = model(source)
        search.setQuery("abc")
        search.setQuery("  ")
        #expect(search.phase == .idle)
        // A negative result needs a little time to be believable: well past the 60 ms wait.
        try? await Task.sleep(for: .milliseconds(250))
        #expect(source.terms.isEmpty)
        #expect(search.results.isEmpty)
    }

    @Test func anOlderAnswerThatArrivesLateIsThrownAway() async {
        let source = SearchSource(slow: ["ab": .milliseconds(200)])
        let search = model(source, debounce: .zero)
        search.setQuery("ab")
        #expect(await eventually { source.terms == ["ab"] })
        search.setQuery("abc")
        #expect(await eventually { search.phase == .results && search.results.tracks.first?.id == "abc" })
        try? await Task.sleep(for: .milliseconds(350))      // the slow "ab" request has finished by now
        #expect(search.results.tracks.first?.id == "abc", "the late answer for the old text must not replace the new one")
        #expect(search.phase == .results)
    }

    @Test func resultsStayVisibleWhileTheNextWordLoads() async {
        let source = SearchSource(slow: ["two": .milliseconds(150)])
        let search = model(source, debounce: .zero)
        search.setQuery("one")
        #expect(await eventually { search.phase == .results })
        search.setQuery("two")
        #expect(search.phase == .searching)
        #expect(search.results.tracks.first?.id == "one", "the list must not flash empty on every key")
        #expect(await eventually { search.results.tracks.first?.id == "two" })
    }

    @Test func theKeyboardSearchKeyAsksAtOnceAndRemembersTheWords() async {
        let source = SearchSource()
        let search = model(source, debounce: .seconds(60))
        search.setQuery("Nova")
        search.submit()
        #expect(await eventually { search.phase == .results })
        #expect(search.recents == ["Nova"])
    }

    @Test func recentSearchesAreNewestFirstWithoutRepeatsAndBounded() {
        let store = InMemoryRecentSearches()
        let search = model(SearchSource(), debounce: .seconds(60), store: store)
        for word in (1...12).map({ "w\($0)" }) { search.setQuery(word); search.submit() }
        #expect(search.recents.count == SearchModel.maxRecents)
        #expect(search.recents.first == "w12")
        search.setQuery("W5"); search.submit()
        #expect(search.recents.first == "W5")
        #expect(search.recents.filter { $0.lowercased() == "w5" }.count == 1, "the same words in another case are one entry")
        #expect(store.load() == search.recents, "what is shown is what is saved")

        search.removeRecent("W5")
        #expect(!search.recents.contains("W5"))
        search.clearRecents()
        #expect(search.recents.isEmpty && store.load().isEmpty)
    }

    @Test func recentSearchesSurviveANewModel() {
        let store = InMemoryRecentSearches()
        let first = model(SearchSource(), debounce: .seconds(60), store: store)
        first.setQuery("Ember"); first.submit()
        #expect(model(SearchSource(), store: store).recents == ["Ember"])
    }

    @Test func pickingAResultKeepsTheWordsThatFoundIt() async {
        let search = model(SearchSource())
        search.setQuery("Glass")
        #expect(await eventually { search.phase == .results })
        #expect(search.recents.isEmpty, "typing alone is not worth remembering")
        search.rememberCurrentQuery()
        #expect(search.recents == ["Glass"])
    }

    @Test func aFailureCanBeRetried() async {
        let source = SearchSource(failing: true)
        let search = model(source)
        search.setQuery("x")
        #expect(await eventually { search.phase == .failed })
        source.stopFailing()
        search.retry()
        #expect(await eventually { search.phase == .results })
    }

    @Test func signingOutForgetsEverythingAndLateAnswersStayOut() async {
        let source = SearchSource(slow: ["x": .milliseconds(200)])
        let store = InMemoryRecentSearches(["old"])
        let search = model(source, debounce: .zero, store: store)
        search.setQuery("x")
        #expect(await eventually { source.terms == ["x"] })

        search.invalidate()
        try? await Task.sleep(for: .milliseconds(350))

        #expect(search.results.isEmpty && search.phase == .idle && search.query.isEmpty)
        #expect(search.recents.isEmpty && store.load().isEmpty, "the next person must not see these searches")
        search.setQuery("again")
        #expect(search.phase == .idle, "an invalidated model stays dead")
    }
}
