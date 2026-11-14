import Foundation
import Testing
@testable import JellyCore

private func session(_ host: String, path: String = "") -> UserSession {
    UserSession(serverURL: URL(string: "https://\(host)\(path)")!, serverID: "s", userID: "user-1", userName: "lucas", accessToken: "tok")
}
private let clientInfo = ClientInfo(deviceName: "Test", deviceId: "dev", version: "1")

private func library(_ host: String, path: String = "") -> LibraryClient {
    LibraryClient(session: session(host, path: path), client: clientInfo, urlSession: MockURLProtocol.makeSession())
}

private func itemJSON(_ type: String, _ id: String, _ name: String?) -> String {
    let nameField = name.map { #","Name":"\#($0)""# } ?? ""
    return #"{"Id":"\#(id)","Type":"\#(type)"\#(nameField)}"#
}

private func listJSON(_ items: [String], total: Int?) -> Data {
    let totalField = total.map { #","TotalRecordCount":\#($0)"# } ?? ""
    return Data(#"{"Items":[\#(items.joined(separator: ","))]\#(totalField)}"#.utf8)
}

private func query(_ url: URL?) -> [String: String] {
    Dictionary(uniqueKeysWithValues: (URLComponents(url: url!, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
}

/// Registers a server that records the requests it gets and answers with `body`.
private func serve(_ host: String, body: Data, recorder: FullRequestRecorder) {
    MockURLProtocol.register(host: host) { request in
        recorder.record(request)
        return (httpResponse(request.url), body)
    }
}

@Suite struct LibraryBrowseTests {
    // MARK: Where each kind of list comes from

    @Test(arguments: [
        (LibraryKind.albums, "/Items", ["IncludeItemTypes": "MusicAlbum", "Recursive": "true"]),
        (.tracks, "/Items", ["IncludeItemTypes": "Audio", "Recursive": "true"]),
        (.playlists, "/Items", ["IncludeItemTypes": "Playlist", "MediaTypes": "Audio", "Recursive": "true"]),
        (.artists, "/Artists/AlbumArtists", ["Fields": "Genres,ItemCounts"]),
        (.genres, "/MusicGenres", [:]),
    ])
    func eachKindUsesItsOwnEndpointAndFilters(kind: LibraryKind, path: String, expected: [String: String]) async throws {
        let host = "browse-\(kind.rawValue).test"
        let recorder = FullRequestRecorder()
        serve(host, body: listJSON([], total: 0), recorder: recorder)

        _ = try await library(host).libraryPage(LibraryContent(kind: kind), startIndex: 0, limit: 50)

        let sent = try #require(recorder.recorded.first)
        #expect(sent.url?.path == path)
        let params = query(sent.url)
        for (name, value) in expected { #expect(params[name] == value, "\(name) for \(kind)") }
        #expect(params["UserId"] == "user-1")
        #expect(params["EnableTotalRecordCount"] == "true")
        #expect(sent.headers["Authorization"] == clientInfo.authorizationHeader(token: "tok"))
    }

    @Test func noRequestRepeatsAParameter() async throws {
        // A repeated parameter (UserId twice, Fields twice) is ambiguous for the server; this guards every kind.
        let recorder = FullRequestRecorder()
        serve("browse-dupes.test", body: listJSON([], total: 0), recorder: recorder)
        let client = library("browse-dupes.test")
        for kind in LibraryKind.allCases {
            _ = try await client.libraryPage(LibraryContent(kind: kind, favoritesOnly: true, genreID: "g"), startIndex: 0, limit: 10)
            _ = try? await client.libraryOffset(LibraryContent(kind: kind, favoritesOnly: true), before: "M")
        }
        _ = try await client.playlistTracks(playlistID: "pl")
        #expect(recorder.recorded.count >= 11)
        for entry in recorder.recorded {
            let names = (URLComponents(url: entry.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []).map(\.name)
            #expect(Set(names).count == names.count, "repeated parameter in \(entry.url!.absoluteString): \(names)")
        }
    }

    @Test func fieldsAreMergedIntoOneList() async throws {
        let recorder = FullRequestRecorder()
        serve("browse-fields.test", body: listJSON([], total: 0), recorder: recorder)
        _ = try await library("browse-fields.test").libraryPage(LibraryContent(kind: .artists), startIndex: 0, limit: 10)
        let fields = try #require(query(recorder.recorded.first?.url)["Fields"]).split(separator: ",").map(String.init)
        #expect(Set(fields) == ["Genres", "ItemCounts"])
        #expect(fields.count == 2)
    }

    @Test func aPageAsksForItsWindowAndOrder() async throws {
        let recorder = FullRequestRecorder()
        serve("browse-window.test", body: listJSON([itemJSON("MusicAlbum", "a1", "Glass Tides")], total: 5321), recorder: recorder)

        let page = try await library("browse-window.test").libraryPage(LibraryContent(kind: .albums), startIndex: 200, limit: 100)

        let params = query(try #require(recorder.recorded.first?.url))
        #expect(params["StartIndex"] == "200")
        #expect(params["Limit"] == "100")
        #expect(params["SortBy"] == "SortName")
        #expect(params["SortOrder"] == "Ascending")
        #expect(params["IsFavorite"] == nil)
        #expect(params["GenreIds"] == nil)
        #expect(page.startIndex == 200)
        #expect(page.totalCount == 5321)
        guard case .album(let album)? = page.items.first else { Issue.record("expected an album"); return }
        #expect(album.title == "Glass Tides")
    }

    @Test(arguments: [
        (LibraryKind.tracks, LibrarySort(field: .name), "Name", "Ascending"),
        (LibraryKind.tracks, LibrarySort(field: .name, descending: true), "Name", "Descending"),
        (LibraryKind.albums, LibrarySort(field: .name), "SortName", "Ascending"),
        (LibraryKind.tracks, LibrarySort(field: .dateAdded, descending: true), "DateCreated,SortName", "Descending"),
        (LibraryKind.tracks, LibrarySort(field: .year, descending: true), "ProductionYear,SortName", "Descending"),
        (LibraryKind.tracks, LibrarySort(field: .playCount, descending: true), "PlayCount,SortName", "Descending"),
        (LibraryKind.tracks, LibrarySort(field: .artist), "Artist,Name", "Ascending"),
        (LibraryKind.tracks, LibrarySort(field: .artist, descending: true), "Artist,Name", "Descending"),
        (LibraryKind.tracks, LibrarySort(field: .album), "Album,Name", "Ascending"),
        (LibraryKind.tracks, LibrarySort(field: .album, descending: true), "Album,Name", "Descending"),
        (LibraryKind.tracks, LibrarySort(field: .duration), "Runtime,Name", "Ascending"),
        (LibraryKind.tracks, LibrarySort(field: .duration, descending: true), "Runtime,Name", "Descending"),
        (LibraryKind.tracks, LibrarySort(field: .favorite), "IsFavoriteOrLiked,Name", "Ascending"),
        (LibraryKind.tracks, LibrarySort(field: .favorite, descending: true), "IsFavoriteOrLiked,Name", "Descending"),
    ])
    func sortingMapsToTheServersFields(kind: LibraryKind, sort: LibrarySort, sortBy: String, order: String) async throws {
        // Songs by name use `Name`: the owner's server orders songs by `SortName` by track number first.
        let host = "browse-sort-\(kind.rawValue)-\(sort.field.rawValue)-\(sort.descending).test"
        let recorder = FullRequestRecorder()
        serve(host, body: listJSON([], total: 0), recorder: recorder)
        _ = try await library(host).libraryPage(LibraryContent(kind: kind, sort: sort), startIndex: 0, limit: 10)
        let params = query(try #require(recorder.recorded.first?.url))
        #expect(params["SortBy"] == sortBy)
        #expect(params["SortOrder"] == order)
    }

    @Test func favoritesAndGenreFiltersAreSent() async throws {
        let recorder = FullRequestRecorder()
        serve("browse-filter.test", body: listJSON([], total: 0), recorder: recorder)
        let client = library("browse-filter.test")

        _ = try await client.libraryPage(LibraryContent(kind: .tracks, favoritesOnly: true), startIndex: 0, limit: 10)
        _ = try await client.libraryPage(LibraryContent(kind: .albums, genreID: "genre-9"), startIndex: 0, limit: 10)
        _ = try await client.libraryPage(LibraryContent(kind: .artists, genreID: "genre-9"), startIndex: 0, limit: 10)

        let sent = recorder.recorded.map { query($0.url) }
        #expect(sent[0]["IsFavorite"] == "true")
        #expect(sent[1]["GenreIds"] == "genre-9")
        #expect(sent[2]["GenreIds"] == nil, "a genre only narrows albums")
    }

    @Test func aServerUnderASubPathKeepsIt() async throws {
        let recorder = FullRequestRecorder()
        serve("browse-sub.test", body: listJSON([], total: 0), recorder: recorder)
        _ = try await library("browse-sub.test", path: "/jellyfin").libraryPage(LibraryContent(kind: .artists), startIndex: 0, limit: 10)
        #expect(recorder.recorded.first?.url?.path == "/jellyfin/Artists/AlbumArtists")
    }

    // MARK: What comes back

    @Test func everyKindBecomesItsOwnModel() async throws {
        let cases: [(LibraryKind, String, (LibraryEntry?) -> Bool)] = [
            (.albums, "MusicAlbum", { if case .album? = $0 { true } else { false } }),
            (.artists, "MusicArtist", { if case .artist? = $0 { true } else { false } }),
            (.tracks, "Audio", { if case .track? = $0 { true } else { false } }),
            (.playlists, "Playlist", { if case .playlist? = $0 { true } else { false } }),
            (.genres, "MusicGenre", { if case .genre? = $0 { true } else { false } }),
        ]
        for (kind, type, matches) in cases {
            let host = "browse-model-\(kind.rawValue).test"
            serve(host, body: listJSON([itemJSON(type, "x1", "Name")], total: 1), recorder: FullRequestRecorder())
            let page = try await library(host).libraryPage(LibraryContent(kind: kind), startIndex: 0, limit: 10)
            #expect(page.items.count == 1 && matches(page.items[0]), "\(kind)")
        }
    }

    @Test func aRowThatCannotBecomeAModelKeepsItsSlotSoPositionsStayExact() async throws {
        serve("browse-slots.test", body: listJSON([
            itemJSON("MusicAlbum", "a1", "First"), itemJSON("MusicAlbum", "a2", nil), itemJSON("Movie", "m1", "Wrong type"),
            itemJSON("MusicAlbum", "a4", "Fourth"),
        ], total: 400), recorder: FullRequestRecorder())

        let page = try await library("browse-slots.test").libraryPage(LibraryContent(kind: .albums), startIndex: 100, limit: 4)

        #expect(page.items.count == 4, "dropping rows would shift every later position")
        #expect(page.items[0] != nil && page.items[3] != nil)
        #expect(page.items[1] == nil && page.items[2] == nil)
        #expect(page.startIndex == 100)
    }

    @Test func theTotalFallsBackAndNeverFallsBelowWhatWasReceived() async throws {
        serve("browse-total-missing.test", body: listJSON([itemJSON("Audio", "t1", "A"), itemJSON("Audio", "t2", "B")], total: nil), recorder: FullRequestRecorder())
        serve("browse-total-small.test", body: listJSON([itemJSON("Audio", "t1", "A"), itemJSON("Audio", "t2", "B")], total: 1), recorder: FullRequestRecorder())

        let missing = try await library("browse-total-missing.test").libraryPage(LibraryContent(kind: .tracks), startIndex: 10, limit: 2)
        let small = try await library("browse-total-small.test").libraryPage(LibraryContent(kind: .tracks), startIndex: 10, limit: 2)

        #expect(missing.totalCount == 12)
        #expect(small.totalCount == 12, "a total smaller than the rows already delivered is nonsense")
    }

    @Test(arguments: [(0, 1, 0), (-5, 1, 0), (20, 9999, 20)])
    func theWindowIsClamped(start: Int, limit: Int, expectedStart: Int) async throws {
        let host = "browse-clamp-\(start)-\(limit).test"
        let recorder = FullRequestRecorder()
        serve(host, body: listJSON([], total: 0), recorder: recorder)
        _ = try await library(host).libraryPage(LibraryContent(kind: .tracks), startIndex: start, limit: limit == 1 ? 0 : limit)
        let params = query(try #require(recorder.recorded.first?.url))
        #expect(params["StartIndex"] == String(expectedStart))
        #expect(params["Limit"] == (limit == 9999 ? "500" : "1"))
    }

    @Test func failuresAreReported() async {
        MockURLProtocol.register(host: "browse-401.test") { request in (httpResponse(request.url, status: 401), Data()) }
        MockURLProtocol.register(host: "browse-junk.test") { request in (httpResponse(request.url), Data("<html/>".utf8)) }
        await #expect(throws: LibraryError.unauthorized) { try await library("browse-401.test").libraryPage(LibraryContent(kind: .tracks), startIndex: 0, limit: 10) }
        await #expect(throws: LibraryError.invalidResponse) { try await library("browse-junk.test").libraryPage(LibraryContent(kind: .tracks), startIndex: 0, limit: 10) }
    }

    // MARK: The A to Z index

    @Test func aLetterOffsetCountsTheRowsThatSortBeforeIt() async throws {
        let recorder = FullRequestRecorder()
        serve("browse-letter.test", body: listJSON([itemJSON("MusicAlbum", "a1", "x")], total: 1834), recorder: recorder)

        let offset = try await library("browse-letter.test").libraryOffset(LibraryContent(kind: .albums, favoritesOnly: true), before: "m")

        #expect(offset == 1834)
        let params = query(try #require(recorder.recorded.first?.url))
        #expect(params["NameLessThan"] == "M", "letters are sent upper case")
        #expect(params["Limit"] == "1")
        #expect(params["StartIndex"] == "0")
        #expect(params["IsFavorite"] == "true", "the offset must be counted inside the same filtered list")
    }

    /// The real server (Jellyfin 12.4.0, 7752 songs) answered `NameLessThan=B` with 7751 and `M` with 7752 for songs, so
    /// song positions are found by looking at the list. This fake behaves the same way (it ignores NameLessThan) and
    /// ends with rows that sort out of place, as the real list did.
    @Test func songPositionsComeFromBisectingTheListNotFromNameLessThan() async throws {
        let head = (0..<6).map { "\($0) - track \($0)" }
            + (0..<400).map { "\(Character(UnicodeScalar(65 + ($0 * 24) / 400)!)) song \($0)" }     // A...X, no Y or Z
        let tail = ["01 - Metal Is Forever", "All We Are", "I Can't Stop"]
        let titles = head + tail
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "browse-bisect.test") { request in
            recorder.record(request)
            let params = query(request.url)
            let start = Int(params["StartIndex"] ?? "0") ?? 0
            let limit = Int(params["Limit"] ?? "100") ?? 100
            let rows = titles.indices.filter { $0 >= start && $0 < start + limit }.map { itemJSON("Audio", "t\($0)", titles[$0]) }
            return (httpResponse(request.url), listJSON(rows, total: titles.count))
        }
        let client = library("browse-bisect.test")
        func expected(_ letter: String) -> Int { head.filter { LibraryClient.titleKey($0) < letter }.count }

        for letter: Character in ["A", "B", "M", "X"] {
            let offset = try await client.libraryOffset(LibraryContent(kind: .tracks), before: letter)
            #expect(offset == expected(String(letter)), "letter \(letter)")
            let first = try await client.libraryPage(LibraryContent(kind: .tracks), startIndex: offset, limit: 1).items.first ?? nil
            guard case .track(let track)? = first else { Issue.record("no row at \(offset)"); continue }
            #expect(LibraryClient.titleKey(track.title).hasPrefix(String(letter)), "\(letter) jumps to \(track.title)")
        }
        // No song starts with Z: the answer is the end of the list.
        #expect(try await client.libraryOffset(LibraryContent(kind: .tracks), before: "Z") == titles.count)
        #expect(!recorder.recorded.contains { query($0.url)["NameLessThan"] != nil }, "songs must not use NameLessThan")
        let before = recorder.recorded.count
        _ = try await client.libraryOffset(LibraryContent(kind: .tracks), before: "M")
        #expect(recorder.recorded.count - before <= 12, "a bisection over \(titles.count) rows needs about 9 requests")
    }

    @Test func aLibraryOfEightThousandSongsNeedsOnlyAFewRequestsPerLetter() async throws {
        let titles = (0..<8000).map { "\(Character(UnicodeScalar(65 + ($0 * 26) / 8000)!)) song \($0)" }
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "browse-big.test") { request in
            recorder.record(request)
            let params = query(request.url)
            let start = Int(params["StartIndex"] ?? "0") ?? 0
            let limit = Int(params["Limit"] ?? "100") ?? 100
            let rows = titles.indices.filter { $0 >= start && $0 < start + limit }.map { itemJSON("Audio", "t\($0)", titles[$0]) }
            return (httpResponse(request.url), listJSON(rows, total: titles.count))
        }
        let client = library("browse-big.test")
        for letter: Character in ["A", "G", "M", "T", "Z"] {
            let before = recorder.recorded.count
            let offset = try await client.libraryOffset(LibraryContent(kind: .tracks), before: letter)
            let want = titles.filter { LibraryClient.titleKey($0) < String(letter) }.count
            #expect(offset == want, "letter \(letter)")
            #expect(recorder.recorded.count - before <= 40, "letter \(letter) took \(recorder.recorded.count - before) requests")
        }
    }

    @Test func theSymbolsSectionStartsTheListWithoutAskingTheServer() async throws {
        let recorder = FullRequestRecorder()
        serve("browse-hash.test", body: listJSON([], total: 99), recorder: recorder)
        #expect(try await library("browse-hash.test").libraryOffset(LibraryContent(kind: .tracks), before: "#") == 0)
        #expect(recorder.recorded.isEmpty)
    }

    @Test func lettersOnlyMakeSenseForNamesInAscendingOrder() async {
        let recorder = FullRequestRecorder()
        serve("browse-letter-bad.test", body: listJSON([], total: 5), recorder: recorder)
        await #expect(throws: LibraryError.invalidResponse) {
            try await library("browse-letter-bad.test").libraryOffset(LibraryContent(kind: .tracks, sort: .natural(.dateAdded)), before: "M")
        }
        await #expect(throws: LibraryError.invalidResponse) {
            try await library("browse-letter-bad.test").libraryOffset(LibraryContent(kind: .tracks, sort: LibrarySort(field: .name, descending: true)), before: "M")
        }
        #expect(recorder.recorded.isEmpty)
    }

    @Test func aServerThatDoesNotReportATotalCannotGiveAnOffset() async {
        serve("browse-letter-nototal.test", body: listJSON([], total: nil), recorder: FullRequestRecorder())
        await #expect(throws: LibraryError.invalidResponse) {
            try await library("browse-letter-nototal.test").libraryOffset(LibraryContent(kind: .albums), before: "C")
        }
    }

    @Test func theIndexHasASymbolsEntryThenAToZ() {
        #expect(LibraryIndex.letters.count == 27)
        #expect(LibraryIndex.letters.first == "#")
        #expect(LibraryIndex.letters.last == "Z")
    }

    @Test func onlyAscendingNameOrderSupportsTheIndex() {
        #expect(LibraryContent(kind: .albums).supportsLetterIndex)
        #expect(!LibraryContent(kind: .albums, sort: LibrarySort(field: .name, descending: true)).supportsLetterIndex)
        #expect(!LibraryContent(kind: .albums, sort: .natural(.year)).supportsLetterIndex)
    }

    @Test func eachKindOffersOnlySortsItCanDo() {
        #expect(LibraryKind.genres.sortFields == [.name])
        #expect(LibraryKind.albums.sortFields.contains(.year))
        #expect(!LibraryKind.artists.sortFields.contains(.year))
        #expect(LibraryKind.tracks.sortFields.contains(.playCount))
        #expect(LibrarySort.natural(.name) == .name, "names start A to Z")
        #expect(LibrarySort.natural(.dateAdded).descending, "dates start newest first")
    }
}

@Suite struct PlaylistTracksTests {
    @Test func readsEveryPageInPlaylistOrderKeepingRepeatedSongs() async throws {
        let recorder = FullRequestRecorder()
        let first = (0..<200).map { itemJSON("Audio", "t\($0 % 150)", "Song \($0)") }       // t0...t149 then t0...t49 again
        let second = (200..<250).map { itemJSON("Audio", "t\($0)", "Song \($0)") }
        MockURLProtocol.register(host: "pl-pages.test") { request in
            recorder.record(request)
            let start = Int(query(request.url)["StartIndex"] ?? "0") ?? 0
            return (httpResponse(request.url), listJSON(start == 0 ? first : second, total: 250))
        }

        let tracks = try await library("pl-pages.test").playlistTracks(playlistID: "pl-1")

        #expect(tracks.count == 250)
        #expect(tracks.filter { $0.id == "t0" }.count == 2, "the same song twice in a playlist stays twice")
        let sent = recorder.recorded
        #expect(sent.map { $0.url?.path } == ["/Playlists/pl-1/Items", "/Playlists/pl-1/Items"])
        #expect(sent.map { query($0.url)["StartIndex"] } == ["0", "200"])
        #expect(query(sent[0].url)["UserId"] == "user-1")
    }

    @Test func anEmptyPlaylistGivesNothingAndABadIdIsRejected() async {
        MockURLProtocol.register(host: "pl-empty.test") { request in (httpResponse(request.url), listJSON([], total: 0)) }
        #expect((try? await library("pl-empty.test").playlistTracks(playlistID: "pl-1"))?.isEmpty == true)
        await #expect(throws: LibraryError.invalidResponse) { try await library("pl-empty.test").playlistTracks(playlistID: "") }
    }

    @Test func aServerThatIgnoresPagingCannotLoopForever() async {
        let page = (0..<200).map { itemJSON("Audio", "t\($0)", "Song \($0)") }
        MockURLProtocol.register(host: "pl-loop.test") { request in (httpResponse(request.url), listJSON(page, total: nil)) }
        await #expect(throws: LibraryError.invalidResponse) { try await library("pl-loop.test").playlistTracks(playlistID: "pl-1") }
    }
}
