import Foundation
import Testing
@testable import JellyCore

@Suite struct CarPlaySearchTests {
    private var results: SearchResults {
        SearchResults(tracks: (0..<8).map { Track(id: "t\($0)", title: "Song \($0)", artistName: "Artist", image: ImageRef(itemID: "t\($0)")) },
                      albums: [Album(id: "album", title: "Album", artistName: "Artist")],
                      artists: [Artist(id: "artist", name: "Artist")],
                      playlists: [Playlist(id: "playlist", name: "Playlist", trackCount: 3)])
    }

    @Test func everyKindPlaysItsOwnRequestAndHasItsOwnGroup() {
        let groups = CarPlaySearch.sections(results, maximumItems: 20, maximumSections: 4)
        #expect(groups.map(\.title) == ["Songs", "Albums", "Artists", "Playlists"])
        #expect(groups.map { $0.rows.count } == [8, 1, 1, 1])
        #expect(groups[0].rows[0].subtitle == "Artist" && groups[0].rows[0].image?.itemID == "t0")
        guard case .play(.track(let track)) = groups[0].rows[0].action,
              case .play(.album(let album)) = groups[1].rows[0].action,
              case .play(.artist(let artist)) = groups[2].rows[0].action,
              case .play(.playlist(let playlist)) = groups[3].rows[0].action else {
            Issue.record("each kind must dispatch its own request"); return
        }
        #expect(track.id == "t0" && album.id == "album" && artist.id == "artist" && playlist.id == "playlist")
        #expect(groups[2].rows.allSatisfy { $0.isCircular })
        #expect(groups[0].rows.allSatisfy { !$0.isCircular })
        #expect(groups[1].rows.allSatisfy { !$0.isCircular })
        #expect(groups[3].rows.allSatisfy { !$0.isCircular })
    }

    @Test func limitsApplyAcrossAllSectionsAndSmallDisplaysStillOfferDifferentKinds() {
        for limit in [1, 2, 3, 4, 5, 8, 20] {
            let groups = CarPlaySearch.sections(results, maximumItems: limit, maximumSections: 4)
            #expect(groups.reduce(0) { $0 + $1.rows.count } == min(limit, 11))
            #expect(groups.count == min(limit, 4) && groups.allSatisfy { !$0.rows.isEmpty })
        }
        #expect(CarPlaySearch.sections(results, maximumItems: 4, maximumSections: 4).map { $0.rows.count } == [1, 1, 1, 1])
        #expect(CarPlaySearch.sections(results, maximumItems: 3, maximumSections: 2).map { $0.rows.count } == [2, 1])
        #expect(CarPlaySearch.sections(results, maximumItems: 0, maximumSections: 4).isEmpty)
        #expect(CarPlaySearch.sections(results, maximumItems: 4, maximumSections: -1).isEmpty)
        #expect(CarPlaySearch.sections(SearchResults(), maximumItems: 4, maximumSections: 4).isEmpty)
    }

    @Test func emptyKindsAreRemovedBeforeApplyingTheSectionLimit() {
        let groups = CarPlaySearch.sections(SearchResults(artists: results.artists, playlists: results.playlists), maximumItems: 5, maximumSections: 1)
        #expect(groups.map(\.title) == ["Artists"])
    }
}

@MainActor @Suite struct PlaylistPlaybackRequestTests {
    @Test func aPlaylistResultLoadsEveryPageKeepsRepeatsAndReplacesTheQueue() async throws {
        let recorder = RequestRecorder()
        MockURLProtocol.register(host: "cp-search-playlist.test") { request in
            recorder.record(request.url)
            #expect(request.url!.path == "/Playlists/p/Items")
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let offset = query.first { $0.name == "StartIndex" }?.value
            let ids = offset == "0" ? ["a", "b"] : ["a"]
            let items = ids.map { ["Id": $0, "Name": $0, "Type": "Audio"] }
            return (httpResponse(request.url), try JSONSerialization.data(withJSONObject: ["Items": items, "TotalRecordCount": 3]))
        }
        let session = UserSession(serverURL: URL(string: "https://cp-search-playlist.test")!, serverID: "s", userID: "u", userName: "n", accessToken: "t")
        let library = LibraryClient(session: session, client: ClientInfo(deviceName: "T", deviceId: "d", version: "1"), urlSession: MockURLProtocol.makeSession())
        let player = PlayerEngine(backend: FakeBackend()) { URL(string: "https://audio.invalid/\($0.id)") }
        player.play([Track(id: "old", title: "Old", artistName: "Old")])
        let request = PlaybackRequest.playlist(Playlist(id: "p", name: "Playlist"))
        let played = try await request.perform(on: player, using: library, isCurrent: { true })
        #expect(played && request.replacesQueue && player.queue.map(\.id) == ["a", "b", "a"] && player.currentIndex == 0)
        #expect(recorder.recorded.count == 2)
    }
}
