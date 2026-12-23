import Foundation
import Testing
@testable import JellyCore

@Suite struct CarPlayPagingTests {
    @Test func twoRowsAreKeptForNavigationOnlyWhenTheWholeListDoesNotFit() {
        #expect(CarPlayPaging.rowsPerPage(total: 12, maximumItems: 12) == 12, "it fits: no navigation rows")
        #expect(CarPlayPaging.rowsPerPage(total: 13, maximumItems: 12) == 10, "it does not fit: two rows for previous and next")
        #expect(CarPlayPaging.rowsPerPage(total: 5, maximumItems: 1) == 1)
        #expect(CarPlayPaging.rowsPerPage(total: 5, maximumItems: 2) == 1, "never zero rows per page")
        #expect(CarPlayPaging.rowsPerPage(total: 5, maximumItems: 0) == 1, "an invalid limit is treated as the smallest")
        #expect(CarPlayPaging.pageCount(total: 0, maximumItems: 12) == 1, "an empty list is one empty page")
        #expect(CarPlayPaging.pageCount(total: 30, maximumItems: 12) == 3)
        #expect(CarPlayPaging.pageCount(total: 31, maximumItems: 12) == 4)
    }

    @Test func aPageIsAlwaysOneThatExistsAndEveryRowIsShownOnce() {
        #expect(CarPlayPaging.clamp(-3, total: 30, maximumItems: 12) == 0)
        #expect(CarPlayPaging.clamp(99, total: 30, maximumItems: 12) == 2)
        let all = Array(0..<31)
        var seen: [Int] = []
        let pages = CarPlayPaging.slice(all, page: 0, maximumItems: 12).pageCount
        for page in 0..<pages {
            let slice = CarPlayPaging.slice(all, page: page, maximumItems: 12)
            #expect(slice.rows.count + (pages > 1 ? 2 : 0) <= 12, "a page and its navigation rows never exceed the limit")
            seen += slice.rows
        }
        #expect(seen == all)
        #expect(CarPlayPaging.slice(all, page: 99, maximumItems: 12).page == pages - 1)
        #expect(CarPlayPaging.slice([Int](), page: 0, maximumItems: 12).rows.isEmpty)
    }
}

@Suite struct CarPlayLibraryTests {
    private func json(_ items: [[String: Any]], total: Int) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["Items": items, "TotalRecordCount": total])
    }

    /// A server with 30 artists, 25 albums, an artist with 3 albums and an album with 4 songs.
    private func library(_ host: String, recorder: RequestRecorder = RequestRecorder()) -> CarPlayLibrary {
        MockURLProtocol.register(host: host) { request in
            recorder.record(request.url)
            let query = Dictionary(uniqueKeysWithValues: (URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? [])
                .map { ($0.name, $0.value ?? "") })
            let start = Int(query["StartIndex"] ?? "0") ?? 0
            let limit = Int(query["Limit"] ?? "100") ?? 100
            func window(_ count: Int, _ make: (Int) -> [String: Any]) throws -> (HTTPURLResponse, Data) {
                let items = (start..<min(start + limit, count)).map(make)
                return (httpResponse(request.url), try self.json(items, total: count))
            }
            if request.url!.path.hasSuffix("/Artists/AlbumArtists") {
                return try window(30) { ["Id": "ar\($0)", "Name": "Artist \($0)", "Type": "MusicArtist"] }
            }
            if query["ParentId"] != nil {
                return try window(4) { ["Id": "t\($0)", "Name": "Song \($0)", "Type": "Audio", "IndexNumber": $0 + 1, "RunTimeTicks": 2_220_000_000] }
            }
            if query["AlbumArtistIds"] != nil {
                return try window(3) { ["Id": "x\($0)", "Name": "Record \($0)", "Type": "MusicAlbum", "ProductionYear": 2020 - $0] }
            }
            return try window(25) { ["Id": "al\($0)", "Name": "Album \($0)", "Type": "MusicAlbum", "AlbumArtist": "Someone"] }
        }
        let session = UserSession(serverURL: URL(string: "https://\(host)")!, serverID: "s", userID: "u", userName: "n", accessToken: "t")
        return .live(LibraryClient(session: session, client: ClientInfo(deviceName: "T", deviceId: "d", version: "1"),
                                   urlSession: MockURLProtocol.makeSession()))
    }

    @Test func artistsAreReadOnePageAtATimeAndNeverMoreThanThePlatformAllows() async throws {
        let recorder = RequestRecorder()
        let library = library("cp-artists.test", recorder: recorder)
        let first = try await library.page(.artists, 0, 12)
        #expect(first.rows.count == 10 && first.pageCount == 3 && first.hasNext && !first.hasPrevious)
        #expect(first.rows.first?.title == "Artist 0" && first.rows.last?.title == "Artist 9")
        #expect(recorder.recorded.count == 1, "the first page is one request")
        let second = try await library.page(.artists, 1, 12)
        #expect(second.rows.map(\.title) == (10..<20).map { "Artist \($0)" } && second.hasPrevious && second.hasNext)
        let last = try await library.page(.artists, 2, 12)
        #expect(last.rows.map(\.title) == (20..<30).map { "Artist \($0)" } && !last.hasNext)
        #expect(try await library.page(.artists, 99, 12).page == 2, "a page that does not exist falls on the last one")
        let windows = recorder.recorded.compactMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems }
            .map { items in (items.first { $0.name == "StartIndex" }?.value, items.first { $0.name == "Limit" }?.value) }
        #expect(windows.contains { $0.0 == "10" && $0.1 == "10" }, "later pages ask the server only for their own rows: \(windows)")
        guard case .open(.artist(let artist)) = first.rows[0].action else { Issue.record("an artist row opens the artist"); return }
        #expect(artist.id == "ar0")
    }

    @Test func aListThatFitsIsOnePageWithoutNavigation() async throws {
        let library = library("cp-fit.test")
        let page = try await library.page(.artists, 0, 40)
        #expect(page.rows.count == 30 && page.pageCount == 1 && !page.hasNext && !page.hasPrevious)
        #expect(try await library.page(.albums, 0, 25).rows.count == 25, "exactly the limit still fits")
    }

    @Test func albumsOpenTheirSongsAndShowTheArtist() async throws {
        let page = try await library("cp-albums.test").page(.albums, 0, 12)
        #expect(page.rows.first?.title == "Album 0" && page.rows.first?.subtitle == "Someone" && page.pageCount == 3)
        guard case .open(.album(let album)) = try #require(page.rows.first).action else { Issue.record("an album row opens the album"); return }
        #expect(album.id == "al0")
    }

    @Test func anArtistOffersTheirSongsAndAMixBeforeTheirAlbums() async throws {
        let page = try await library("cp-artist.test").page(.artist(Artist(id: "ar1", name: "Artist 1")), 0, 12)
        #expect(page.rows.map(\.title) == ["Most Played", "Start a Mix", "Record 0", "Record 1", "Record 2"] && page.pageCount == 1)
        guard case .play(.artist(let played)) = page.rows[0].action, case .play(.artistMix(let mixed)) = page.rows[1].action,
              case .open(.album(let album)) = page.rows[2].action else {
            Issue.record("most played plays their songs, the mix starts a mix, an album opens")
            return
        }
        #expect(played.id == "ar1" && mixed.id == "ar1" && album.id == "x0")
        #expect(page.rows[2].subtitle == "2020")
    }

    @Test func anAlbumPlaysFromTheTappedSongAndKeepsTheWholeAlbumInTheQueue() async throws {
        let album = Album(id: "al3", title: "Album 3", artistName: "Someone")
        let page = try await library("cp-album.test").page(.album(album), 0, 12)
        #expect(page.rows.map(\.title) == ["Play Album", "Shuffle", "Song 0", "Song 1", "Song 2", "Song 3"])
        #expect(page.rows[2].subtitle == "1 · 3:42", "track number and length")
        guard case .play(.tracks(let all, let startA, let shuffledA)) = page.rows[0].action,
              case .play(.tracks(_, let startB, let shuffledB)) = page.rows[1].action,
              case .play(.tracks(let queue, let start, let shuffled)) = page.rows[4].action else {
            Issue.record("every row of an album plays the album")
            return
        }
        #expect(all.count == 4 && startA == 0 && !shuffledA)
        #expect(startB == nil && shuffledB, "shuffle starts anywhere, shuffled")
        #expect(queue.count == 4 && start == 2 && !shuffled, "tapping the third song starts there with the whole album behind it")
    }

    @Test func aLongAlbumIsPagedButEachSongStillPlaysFromItsPositionInTheWholeAlbum() async throws {
        let album = Album(id: "al3", title: "Album 3", artistName: "Someone")
        let library = library("cp-long.test")
        let second = try await library.page(.album(album), 1, 4)       // 6 rows, a page holds 2 of them
        #expect(second.pageCount == 3 && second.rows.map(\.title) == ["Song 0", "Song 1"])
        guard case .play(.tracks(let queue, let start, _)) = try #require(second.rows.last).action else { Issue.record("a song plays"); return }
        #expect(queue.count == 4 && start == 1, "the page holds two songs but the queue is the whole album")
    }

    @Test func onlyArtistRowsAreCircular() async throws {
        let library = library("cp-circular.test")
        let artists = try await library.page(.artists, 0, 12)
        #expect(!artists.rows.isEmpty && artists.rows.allSatisfy { $0.isCircular })
        let albums = try await library.page(.albums, 0, 12)
        #expect(!albums.rows.isEmpty && albums.rows.allSatisfy { !$0.isCircular })
        let artist = try await library.page(.artist(Artist(id: "ar1", name: "Artist 1")), 0, 12)
        #expect(!artist.rows.isEmpty && artist.rows.allSatisfy { !$0.isCircular })
        let album = try await library.page(.album(Album(id: "al3", title: "Album 3", artistName: "Someone")), 0, 12)
        #expect(!album.rows.isEmpty && album.rows.allSatisfy { !$0.isCircular })
    }

    @Test func aServerErrorIsReportedNotHidden() async {
        MockURLProtocol.register(host: "cp-fail.test") { request in (httpResponse(request.url, status: 500), Data()) }
        let session = UserSession(serverURL: URL(string: "https://cp-fail.test")!, serverID: "s", userID: "u", userName: "n", accessToken: "t")
        let library = CarPlayLibrary.live(LibraryClient(session: session, client: ClientInfo(deviceName: "T", deviceId: "d", version: "1"),
                                                         urlSession: MockURLProtocol.makeSession()))
        await #expect(throws: (any Error).self) { try await library.page(.artists, 0, 12) }
    }
}

@Suite struct CarPlayNowPlayingTests {
    private func queue(_ count: Int) -> [QueueItem] {
        (0..<count).map { QueueItem(track: Track(id: "t\($0)", title: "Song \($0)", artistName: "Artist \($0 % 3)", image: ImageRef(itemID: "c\($0)"))) }
    }

    @Test func repeatCyclesOffAllOneAndBack() {
        #expect(RepeatMode.off.cycled == .all && RepeatMode.all.cycled == .one && RepeatMode.one.cycled == .off)
        #expect(RepeatMode.off.cycled.cycled.cycled == .off, "three presses are a full turn")
    }

    @Test func upNextIsTheEntriesAfterTheCurrentOneWithinTheLimit() {
        let items = queue(10)
        let rows = CarPlayUpNext.rows(queue: items, currentIndex: 2, limit: 4)
        #expect(rows.map(\.index) == [3, 4, 5, 6] && rows.map(\.title) == ["Song 3", "Song 4", "Song 5", "Song 6"])
        #expect(rows.first?.subtitle == "Artist 0" && rows.first?.image?.itemID == "c3")
        #expect(CarPlayUpNext.rows(queue: items, currentIndex: 8, limit: 4).map(\.index) == [9], "only what is left")
        #expect(CarPlayUpNext.rows(queue: items, currentIndex: 9, limit: 4).isEmpty, "nothing after the last entry")
    }

    @Test func upNextCopesWithNoCurrentEntryAnEmptyQueueAndBadLimits() {
        let items = queue(3)
        #expect(CarPlayUpNext.rows(queue: items, currentIndex: nil, limit: 10).map(\.index) == [0, 1, 2])
        #expect(CarPlayUpNext.rows(queue: [], currentIndex: nil, limit: 10).isEmpty)
        #expect(CarPlayUpNext.rows(queue: items, currentIndex: 0, limit: 0).isEmpty)
        #expect(CarPlayUpNext.rows(queue: items, currentIndex: 0, limit: -5).isEmpty)
        #expect(CarPlayUpNext.rows(queue: items, currentIndex: 99, limit: 5).isEmpty, "a stale index past the end shows nothing")
        #expect(CarPlayUpNext.rows(queue: items, currentIndex: -7, limit: 5).map(\.index) == [0, 1, 2])
    }

    @Test func theSameSongQueuedTwiceKeepsItsOwnPositions() {
        let song = Track(id: "same", title: "Same", artistName: "Artist")
        let items = [QueueItem(track: song), QueueItem(track: song), QueueItem(track: song)]
        #expect(CarPlayUpNext.rows(queue: items, currentIndex: 0, limit: 5).map(\.index) == [1, 2])
    }
}

@Suite struct CarPlayPlaylistTests {
    private func library(_ host: String, empty: Bool = false, recorder: RequestRecorder = RequestRecorder()) -> CarPlayLibrary {
        MockURLProtocol.register(host: host) { request in
            recorder.record(request.url)
            let query = Dictionary(uniqueKeysWithValues: (URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? [])
                .map { ($0.name, $0.value ?? "") })
            let start = Int(query["StartIndex"] ?? "0") ?? 0
            let limit = Int(query["Limit"] ?? "100") ?? 100
            let all: [[String: Any]]
            if request.url!.path.contains("/Playlists/") {
                all = empty ? [] : [["Id": "a", "Name": "Repeated", "Type": "Audio", "Artists": ["One"]],
                                    ["Id": "b", "Name": "Middle", "Type": "Audio", "Artists": ["Two"]],
                                    ["Id": "a", "Name": "Repeated", "Type": "Audio", "Artists": ["One"]]]
            } else {
                #expect(query["IncludeItemTypes"] == "Playlist" && query["MediaTypes"] == "Audio")
                all = (0..<9).map { ["Id": "p\($0)", "Name": "Playlist \($0)", "Type": "Playlist", "ChildCount": 3,
                                     "ImageTags": ["Primary": "cover"]] }
            }
            let items = Array(all.dropFirst(start).prefix(limit))
            return (httpResponse(request.url), try JSONSerialization.data(withJSONObject: ["Items": items, "TotalRecordCount": all.count]))
        }
        let session = UserSession(serverURL: URL(string: "https://\(host)")!, serverID: "s", userID: "u", userName: "n", accessToken: "t")
        return .live(LibraryClient(session: session, client: ClientInfo(deviceName: "T", deviceId: "d", version: "1"),
                                   urlSession: MockURLProtocol.makeSession()))
    }

    @Test func playlistsArePagedByTheServerAndOpenTheSelectedPlaylist() async throws {
        let recorder = RequestRecorder()
        let library = library("cp-playlists.test", recorder: recorder)
        let first = try await library.page(.playlists, 0, 6)
        let second = try await library.page(.playlists, 1, 6)
        #expect(first.rows.map(\.title) == (0..<4).map { "Playlist \($0)" } && first.pageCount == 3)
        #expect(first.rows.allSatisfy { !$0.isCircular })
        #expect(second.rows.map(\.title) == (4..<8).map { "Playlist \($0)" } && second.hasPrevious && second.hasNext)
        #expect(recorder.recorded.count == 3)
        #expect(first.rows[0].subtitle == "3 songs" && first.rows[0].image?.itemID == "p0")
        guard case .open(.playlist(let playlist)) = second.rows[0].action else { Issue.record("a playlist row opens its songs"); return }
        #expect(playlist.id == "p4" && CarPlayList.playlist(playlist).title == "Playlist 4")
    }

    @Test func playlistPagesKeepServerOrderAndRepeatedSongsInEveryPlaybackRequest() async throws {
        let library = library("cp-playlist-songs.test")
        let list = CarPlayList.playlist(Playlist(id: "p", name: "My playlist"))
        let first = try await library.page(list, 0, 4)
        let last = try await library.page(list, 2, 4)
        #expect(first.rows.map(\.title) == ["Play Playlist", "Shuffle"] && first.pageCount == 3)
        #expect(first.rows.allSatisfy { !$0.isCircular })
        #expect(last.rows.map(\.title) == ["Repeated"] && last.rows[0].subtitle == "One")
        #expect(last.rows.allSatisfy { !$0.isCircular })
        guard case .play(.tracks(let queue, let start, let shuffled)) = last.rows[0].action,
              case .play(.tracks(_, let playStart, let playShuffle)) = first.rows[0].action,
              case .play(.tracks(_, let shuffleStart, let shuffle)) = first.rows[1].action else {
            Issue.record("all actions play the playlist"); return
        }
        #expect(queue.map(\.id) == ["a", "b", "a"] && start == 2 && !shuffled)
        #expect(playStart == 0 && !playShuffle && shuffleStart == nil && shuffle)
    }

    @Test func anEmptyPlaylistHasNoPlayOrShuffleRows() async throws {
        let page = try await library("cp-playlist-empty.test", empty: true).page(.playlist(Playlist(id: "empty", name: "Empty")), 0, 6)
        #expect(page.rows.isEmpty && page.pageCount == 1 && !page.hasNext)
    }
}
