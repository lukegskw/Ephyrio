import Foundation
import Intents
import UIKit
import JellyCore
import Testing
@testable import JellyBeat

@MainActor private final class SiriFixture {
    static func account(server: String = "s", token: String = "fixture") -> UserSession {
        try! JSONDecoder().decode(UserSession.self, from: Data("""
        {"serverURL":"https://siri.invalid","serverID":"\(server)","userID":"u","userName":"Fixture","accessToken":"\(token)"}
        """.utf8))
    }
    var session: UserSession? = account()
    var results = SearchResults(albums: [Album(id: "album", title: "Echo", artistName: "One")])
    var requests: [PlaybackRequest] = []
    var queries: [String] = []
    var revision = 0
    var dispatchedRevisions: [Int] = []
    var resumed = 0
    var appliedShuffle: Bool?
    var searchAction: (@MainActor () async -> Void)?
    var playAction: (@MainActor () async -> Void)?
    lazy var handler = SiriMediaIntentHandler(session: { self.session }, playbackRevision: { self.revision }, search: { _, term in
        self.queries.append(term)
        await self.searchAction?()
        return self.results
    }, play: { request, _, revision, current in
        await self.playAction?()
        guard current() else { throw CancellationError() }
        self.requests.append(request)
        self.dispatchedRevisions.append(revision)
        return true
    }, resume: { self.resumed += 1; return true }, options: { shuffle, _ in self.appliedShuffle = shuffle })

    nonisolated static func intent(name: String? = "Echo", type: INMediaItemType = .album, identifier: String? = nil,
                shuffled: Bool? = nil, queue: INPlaybackQueueLocation = .now) -> sending INPlayMediaIntent {
        let search = INMediaSearch(mediaType: type, sortOrder: .unknown, mediaName: name, artistName: nil, albumName: nil,
                                   genreNames: nil, moodNames: nil, releaseDate: nil, reference: .unknown, mediaIdentifier: nil)
        return INPlayMediaIntent(mediaItems: identifier.map { [INMediaItem(identifier: $0, title: name, type: type, artwork: nil)] },
                                 mediaContainer: nil, playShuffled: shuffled, playbackRepeatMode: .unknown, resumePlayback: nil,
                                 playbackQueueLocation: queue, playbackSpeed: nil, mediaSearch: search)
    }
    func request(name: String? = "Echo", type: INMediaItemType = .album, identifier: String? = nil,
                 shuffled: Bool? = nil, queue: INPlaybackQueueLocation = .now) -> SiriMediaIntentHandler.Request {
        .init(Self.intent(name: name, type: type, identifier: identifier, shuffled: shuffled, queue: queue))
    }
}

@MainActor @Suite struct SiriMediaIntentTests {
    @Test func artistLookupAcceptsSirIsExternalIdentifierAndAnEmptyDisplayName() async {
        let fixture = SiriFixture()
        fixture.results = SearchResults(artists: [Artist(id: "alice", name: "Alice In Chains")])
        let search = INMediaSearch(mediaType: .artist, sortOrder: .unknown, mediaName: " ", artistName: "Alice In Chains", albumName: nil,
                                   genreNames: nil, moodNames: nil, releaseDate: nil, reference: .unknown, mediaIdentifier: "external-catalog-artist")
        let intent = INPlayMediaIntent(mediaItems: nil, mediaContainer: nil, playShuffled: nil, playbackRepeatMode: .unknown,
                                     resumePlayback: nil, playbackQueueLocation: .now, playbackSpeed: nil, mediaSearch: search)
        #expect(await fixture.handler.perform(.init(intent)) == .success)
        #expect(fixture.queries == ["Alice In Chains"])
        guard case .artist(let artist) = fixture.requests.first else { Issue.record("must dispatch the requested artist"); return }
        #expect(artist.id == "alice")
    }
    @Test func artistMetadataDoesNotApplyASongAlbumConstraintAndForeignIDsStillSearchByName() async {
        let fixture = SiriFixture()
        fixture.results = SearchResults(artists: [Artist(id: "alice", name: "Alice In Chains")])
        let search = INMediaSearch(mediaType: .artist, sortOrder: .unknown, mediaName: "Alice In Chains", artistName: "Alice In Chains", albumName: "Alice In Chains",
                                   genreNames: nil, moodNames: nil, releaseDate: nil, reference: .unknown, mediaIdentifier: "foreign-artist-id")
        let intent = INPlayMediaIntent(mediaItems: nil, mediaContainer: nil, playShuffled: nil, playbackRepeatMode: .unknown,
                                     resumePlayback: nil, playbackQueueLocation: .now, playbackSpeed: nil, mediaSearch: search)
        #expect(await fixture.handler.perform(.init(intent)) == .success)
        #expect(fixture.requests.count == 1)
    }
    @Test(arguments: [INMediaItemType.artist, .music, .unknown])
    func ownersNamedArtistRequestDispatchesToTheSharedArtistPlayer(type: INMediaItemType) async {
        let fixture = SiriFixture()
        fixture.results = SearchResults(artists: [Artist(id: "anthrax", name: "Anthrax")])
        #expect(await fixture.handler.perform(fixture.request(name: "Anthrax", type: type)) == .success)
        #expect(fixture.queries == ["Anthrax"] && fixture.resumed == 0)
        guard case .artist(let artist) = fixture.requests.first else { Issue.record("must play the named artist"); return }
        #expect(artist.id == "anthrax")
    }

    @Test func resolvesWithoutPlayingThenHandlesTheSelectedAlbumWithShuffle() async throws {
        let f = SiriFixture()
        guard case .choices(let choices) = await f.handler.resolve(f.request()) else { Issue.record("must resolve album"); return }
        #expect(choices.count == 1 && f.requests.isEmpty && f.resumed == 0)
        let id = try #require(choices.first?.identifier)
        #expect(!id.contains("siri.invalid") && !id.contains("fixture"))
        let code = await f.handler.perform(f.request(identifier: id, shuffled: true))
        #expect(code == .success && f.appliedShuffle == true && f.queries == ["Echo"])
        guard case .shuffledCollection(.album(let album)) = f.requests.first else { Issue.record("must dispatch album through shared playback"); return }
        #expect(album.id == "album")
    }
    @Test func ambiguousAndMissingNamesNeverStartAnArbitraryResult() async {
        let f = SiriFixture()
        f.results.albums.append(Album(id: "other", title: "Echo", artistName: "Two"))
        #expect(await f.handler.perform(f.request()) == .failure)
        #expect(f.requests.isEmpty)
        f.results = SearchResults()
        #expect(await f.handler.perform(f.request()) == .failure)
        #expect(f.requests.isEmpty)
    }
    @Test func signedOutAndUnsupportedRequestsDoNotSearchOrPlay() async {
        let f = SiriFixture()
        f.session = nil
        #expect(await f.handler.perform(f.request()) == .failureRequiringAppLaunch)
        f.session = SiriFixture.account(token: "new")
        #expect(await f.handler.perform(f.request(type: .podcastEpisode)) == .failureUnknownMediaType)
        #expect(await f.handler.perform(f.request(queue: .next)) == .failureUnknownMediaType)
        #expect(f.requests.isEmpty && f.queries.isEmpty)
    }
    @Test func anAccountChangeDuringResolutionOrPlaybackDiscardsTheRequest() async {
        let f = SiriFixture()
        f.searchAction = { f.session = nil }
        #expect(await f.handler.perform(f.request()) == .failure)
        #expect(f.requests.isEmpty)
        let other = SiriFixture()
        other.playAction = { other.session = nil }
        #expect(await other.handler.perform(other.request()) == .failureRequiringAppLaunch)
        #expect(other.requests.isEmpty)
    }
    @Test func staleResolvedIdentifiersCannotCrossAccountsAndNamelessPlayResumes() async throws {
        let f = SiriFixture()
        guard case .choices(let choices) = await f.handler.resolve(f.request()) else { Issue.record("must resolve"); return }
        let id = try #require(choices.first?.identifier)
        f.session = SiriFixture.account(server: "other", token: "new")
        #expect(await f.handler.perform(f.request(identifier: id)) == .failure)
        #expect(f.requests.isEmpty)
        #expect(await f.handler.perform(f.request(name: nil, type: .music)) == .success)
        #expect(f.resumed == 1 && f.requests.isEmpty)
    }
    @Test func aPhoneSelectionDuringSiriResolutionWinsAndTheRevisionReachesDispatch() async {
        let f = SiriFixture()
        f.revision = 3
        f.searchAction = { f.revision += 1 }
        #expect(await f.handler.perform(f.request()) == .failure)
        #expect(f.requests.isEmpty && f.dispatchedRevisions.isEmpty)
        f.searchAction = nil
        #expect(await f.handler.perform(f.request()) == .success)
        #expect(f.dispatchedRevisions == [4])
    }
    @Test func aNewerRequestSupersedesAnOlderSearchEvenWhenItIgnoresCancellation() async {
        let f = SiriFixture()
        var waiting: CheckedContinuation<Void, Never>?
        f.searchAction = { await withCheckedContinuation { waiting = $0 } }
        let old = Task { await f.handler.perform(f.request()) }
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while waiting == nil, ContinuousClock.now < deadline { await Task.yield() }
        guard let waiting else { old.cancel(); Issue.record("the older search never started"); return }
        f.searchAction = nil
        #expect(await f.handler.perform(f.request(name: nil, type: .music)) == .success)
        waiting.resume()
        #expect(await old.value == .failure)
        #expect(f.resumed == 1 && f.requests.isEmpty)
    }
    @Test func systemCallbacksResolveConfirmAndHandleTheRequest() async {
        let f = SiriFixture()
        let resolution = await f.handler.resolveMediaItems(for: SiriFixture.intent())
        #expect(resolution.count == 1 && f.requests.isEmpty)
        let confirmation = await f.handler.confirm(intent: SiriFixture.intent())
        #expect(confirmation.code == .ready && f.requests.isEmpty)
        let response = await f.handler.handle(intent: SiriFixture.intent())
        #expect(response.code == .success && f.requests.count == 1)
    }
    @Test func applicationDeclaresAndDispatchesTheSystemMediaIntent() {
        let intents = Bundle.main.object(forInfoDictionaryKey: "INIntentsSupported") as? [String]
        #expect(intents?.contains("INPlayMediaIntent") == true)
        let categories = Bundle.main.object(forInfoDictionaryKey: "INSupportedMediaCategories") as? [String]
        #expect(categories == ["INMediaCategoryMusic"], "Siri must discover this app as a music provider, not just a shortcut handler")
        let handler = SiriFixture().handler
        #expect(handler.responds(to: NSSelectorFromString("handlePlayMedia:completion:")))
        #expect(handler.responds(to: NSSelectorFromString("confirmPlayMedia:completion:")))
        #expect(handler.responds(to: NSSelectorFromString("resolveMediaItemsForPlayMedia:withCompletion:")))
        let delegate = JellyBeatAppDelegate()
        #expect(delegate.application(UIApplication.shared, handlerFor: SiriFixture.intent()) is SiriMediaIntentHandler)
    }
}
