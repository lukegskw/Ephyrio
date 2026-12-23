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

private func listJSON(_ items: [String], total: Int?) -> Data {
    let totalField = total.map { #","TotalRecordCount":\#($0)"# } ?? ""
    return Data(#"{"Items":[\#(items.joined(separator: ","))]\#(totalField)}"#.utf8)
}

private func params(_ url: URL?) -> [String: String] {
    Dictionary(uniqueKeysWithValues: (URLComponents(url: url!, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
}

@Suite struct ArtistQueriesTests {
    @Test func albumsAreAskedForByAlbumArtistNewestFirst() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "artist-albums.test") { request in
            recorder.record(request)
            return (httpResponse(request.url), listJSON([itemJSON("MusicAlbum", "a1", "Newest"), itemJSON("MusicAlbum", "a2", "Older")], total: 2))
        }

        let albums = try await library("artist-albums.test").artistAlbums(artistID: "ar-1")

        #expect(albums.map(\.title) == ["Newest", "Older"])
        let sent = try #require(recorder.recorded.first)
        #expect(sent.url?.path == "/Items")
        let query = params(sent.url)
        #expect(query["IncludeItemTypes"] == "MusicAlbum")
        #expect(query["AlbumArtistIds"] == "ar-1")
        #expect(query["SortBy"] == "ProductionYear,SortName")
        #expect(query["SortOrder"] == "Descending")
        #expect(query["Recursive"] == "true")
        #expect(query["UserId"] == "user-1")
    }

    @Test func albumsAreReadPageByPageWithoutDuplicatesOrStrangers() async throws {
        let first = (0..<200).map { itemJSON("MusicAlbum", "a\($0)", "Album \($0)") }
        let second = [itemJSON("MusicAlbum", "a5", "Duplicate of a5"), itemJSON("Movie", "m1", "Not an album"), itemJSON("MusicAlbum", "a300", "Last")]
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "artist-pages.test") { request in
            recorder.record(request)
            let start = Int(params(request.url)["StartIndex"] ?? "0") ?? 0
            return (httpResponse(request.url), listJSON(start == 0 ? first : second, total: 203))
        }

        let albums = try await library("artist-pages.test").artistAlbums(artistID: "ar-1")

        #expect(albums.count == 201, "200 + one new album; the duplicate and the movie are dropped")
        #expect(albums.last?.title == "Last")
        #expect(recorder.recorded.map { params($0.url)["StartIndex"] } == ["0", "200"])
    }

    @Test func aServerThatIgnoresPagingCannotLoopForEver() async {
        let page = (0..<200).map { itemJSON("MusicAlbum", "a\($0)", "Album \($0)") }
        MockURLProtocol.register(host: "artist-loop.test") { request in (httpResponse(request.url), listJSON(page, total: nil)) }
        await #expect(throws: LibraryError.invalidResponse) { try await library("artist-loop.test").artistAlbums(artistID: "ar-1") }
    }

    @Test func topTracksComeFromThePlayCountsOfTheArtist() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "artist-top.test") { request in
            recorder.record(request)
            return (httpResponse(request.url), listJSON([itemJSON("Audio", "t1", "Hit"), itemJSON("Audio", "t2", "Next")], total: 2))
        }

        let tracks = try await library("artist-top.test").artistTopTracks(artistID: "ar-1")

        #expect(tracks.map(\.title) == ["Hit", "Next"])
        let query = params(try #require(recorder.recorded.first?.url))
        #expect(query["IncludeItemTypes"] == "Audio")
        #expect(query["ArtistIds"] == "ar-1")
        #expect(query["SortBy"] == "PlayCount,SortName")
        #expect(query["SortOrder"] == "Descending")
        #expect(query["Limit"] == "10")
    }

    @Test(arguments: [(0, "1"), (999, "50"), (25, "25")])
    func topTracksLimitIsClamped(limit: Int, expected: String) async throws {
        let recorder = FullRequestRecorder()
        let host = "artist-limit-\(limit).test"
        MockURLProtocol.register(host: host) { request in recorder.record(request); return (httpResponse(request.url), listJSON([], total: 0)) }
        _ = try await library(host).artistTopTracks(artistID: "ar-1", limit: limit)
        #expect(params(recorder.recorded.first?.url)["Limit"] == expected)
    }

    @Test func anEmptyArtistIdIsRejected() async {
        await #expect(throws: LibraryError.invalidResponse) { try await library("artist-empty.test").artistAlbums(artistID: "") }
        await #expect(throws: LibraryError.invalidResponse) { try await library("artist-empty.test").artistTopTracks(artistID: "") }
        await #expect(throws: LibraryError.invalidResponse) { try await library("artist-empty.test").artistTracks(artistID: "") }
    }

    @Test func artistTracksPagesInAlbumOrderAndDropsDuplicates() async throws {
        let first = (0..<200).map { itemJSON("Audio", "t\($0)", "Song \($0)") }
        let second = [itemJSON("Audio", "t5", "Duplicate of t5"), itemJSON("Audio", "t300", "Last")]
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "artist-tracks-pages.test") { request in
            recorder.record(request)
            let start = Int(params(request.url)["StartIndex"] ?? "0") ?? 0
            return (httpResponse(request.url), listJSON(start == 0 ? first : second, total: 202))
        }

        let tracks = try await library("artist-tracks-pages.test").artistTracks(artistID: "ar-1")

        #expect(tracks.count == 201, "200 + one new song; the duplicate is dropped")
        #expect(tracks.last?.title == "Last")
        #expect(recorder.recorded.map { params($0.url)["StartIndex"] } == ["0", "200"])
        let query = params(try #require(recorder.recorded.first?.url))
        #expect(query["IncludeItemTypes"] == "Audio")
        #expect(query["ArtistIds"] == "ar-1")
        #expect(query["SortBy"] == "Album,ParentIndexNumber,IndexNumber,SortName")
        #expect(query["SortOrder"] == "Ascending")
        #expect(query["Recursive"] == "true")
        #expect(query["Limit"] == "200")
    }

    // MARK: Both halves of the page

    private func serveArtist(_ host: String, tracksStatus: Int = 200, albumsStatus: Int = 200) {
        MockURLProtocol.register(host: host) { request in
            let query = params(request.url)
            if query["AlbumArtistIds"] != nil {
                return (httpResponse(request.url, status: albumsStatus),
                        albumsStatus == 200 ? listJSON([itemJSON("MusicAlbum", "a1", "Album")], total: 1) : Data())
            }
            return (httpResponse(request.url, status: tracksStatus),
                    tracksStatus == 200 ? listJSON([itemJSON("Audio", "t1", "Song")], total: 1) : Data())
        }
    }

    @Test func theWholePageLoadsWhenBothPartsWork() async throws {
        serveArtist("artist-both.test")
        let content = try await library("artist-both.test").artistContent(artistID: "ar-1")
        #expect(content.topTracks.map(\.title) == ["Song"])
        #expect(content.albums.map(\.title) == ["Album"])
        #expect(!content.topTracksFailed && !content.albumsFailed)
        #expect(content.hasContent)
    }

    @Test func oneFailingPartLeavesTheOtherUsable() async throws {
        serveArtist("artist-half-a.test", tracksStatus: 500)
        serveArtist("artist-half-b.test", albumsStatus: 500)

        let withoutTracks = try await library("artist-half-a.test").artistContent(artistID: "ar-1")
        #expect(withoutTracks.topTracksFailed && !withoutTracks.albumsFailed)
        #expect(withoutTracks.topTracks.isEmpty)
        #expect(withoutTracks.albums.count == 1)

        let withoutAlbums = try await library("artist-half-b.test").artistContent(artistID: "ar-1")
        #expect(withoutAlbums.albumsFailed && !withoutAlbums.topTracksFailed)
        #expect(withoutAlbums.topTracks.count == 1)
    }

    @Test func bothPartsFailingIsAnError() async {
        serveArtist("artist-none.test", tracksStatus: 500, albumsStatus: 500)
        await #expect(throws: LibraryError.httpStatus(500)) { try await library("artist-none.test").artistContent(artistID: "ar-1") }
    }

    @Test func anArtistWithNothingHasNoContentButIsNotAFailure() async throws {
        MockURLProtocol.register(host: "artist-nothing.test") { request in (httpResponse(request.url), listJSON([], total: 0)) }
        let content = try await library("artist-nothing.test").artistContent(artistID: "ar-1")
        #expect(!content.hasContent)
        #expect(!content.topTracksFailed && !content.albumsFailed)
    }

    @Test func noArtistRequestRepeatsAParameter() async throws {
        let recorder = FullRequestRecorder()
        MockURLProtocol.register(host: "artist-dupes.test") { request in recorder.record(request); return (httpResponse(request.url), listJSON([], total: 0)) }
        _ = try await library("artist-dupes.test").artistContent(artistID: "ar-1")
        #expect(recorder.recorded.count == 2)
        for entry in recorder.recorded {
            let names = (URLComponents(url: entry.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []).map(\.name)
            #expect(Set(names).count == names.count, "repeated parameter in \(entry.url!.absoluteString)")
        }
    }
}

/// A source whose answer can be late and can ignore cancellation, like a request past the point of no return.
private final class Source: @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0
    private var failures = 0
    let delay: Duration
    let ignoresCancellation: Bool
    init(delay: Duration = .zero, ignoresCancellation: Bool = false, failures: Int = 0) {
        self.delay = delay
        self.ignoresCancellation = ignoresCancellation
        self.failures = failures
    }
    var callCount: Int { lock.withLock { calls } }
    private func begin() -> Bool { lock.withLock { calls += 1; if failures > 0 { failures -= 1; return true }; return false } }

    func fetch() async throws -> [Int] {
        let shouldFail = begin()
        if delay > .zero {
            if ignoresCancellation { let wait = delay; await Task.detached { try? await Task.sleep(for: wait) }.value }
            else { try await Task.sleep(for: delay) }
        }
        if shouldFail { throw LibraryError.unreachable(.notConnectedToInternet) }
        return [1, 2, 3]
    }
}

@MainActor @Suite struct LoadableTests {
    @Test func loadsOnceAndKeepsTheValue() async {
        let source = Source()
        let loadable = Loadable { try await source.fetch() }
        #expect(loadable.phase == .idle)
        await loadable.loadIfNeeded()
        await loadable.loadIfNeeded()
        #expect(loadable.phase == .loaded)
        #expect(loadable.value == [1, 2, 3])
        #expect(source.callCount == 1)
    }

    @Test func showsLoadingWhileTheFirstAnswerIsOnItsWay() async {
        let source = Source(delay: .milliseconds(80))
        let loadable = Loadable { try await source.fetch() }
        let task = Task { await loadable.loadIfNeeded() }
        try? await Task.sleep(for: .milliseconds(20))
        #expect(loadable.phase == .loading)
        #expect(loadable.value == nil)
        await task.value
        #expect(loadable.phase == .loaded)
    }

    @Test func aFailureCanBeRetried() async {
        let source = Source(failures: 1)
        let loadable = Loadable { try await source.fetch() }
        await loadable.loadIfNeeded()
        #expect(loadable.phase == .failed)
        #expect(loadable.value == nil)

        await loadable.reload()
        #expect(loadable.phase == .loaded)
        #expect(loadable.value == [1, 2, 3])
    }

    @Test func aFailedRefreshKeepsWhatWasAlreadyShown() async {
        final class Switch: @unchecked Sendable { var fail = false }
        let toggle = Switch()
        let loadable = Loadable<[Int]> { if toggle.fail { throw LibraryError.invalidResponse }; return [7] }
        await loadable.loadIfNeeded()

        toggle.fail = true
        await loadable.reload()

        #expect(loadable.value == [7])
        #expect(loadable.phase == .loaded, "an old answer is better than an error screen")
    }

    @Test func concurrentRequestsShareOneFetch() async {
        let source = Source(delay: .milliseconds(60))
        let loadable = Loadable { try await source.fetch() }
        async let first: Void = loadable.loadIfNeeded()
        async let second: Void = loadable.loadIfNeeded()
        async let third: Void = loadable.reload()
        _ = await (first, second, third)
        #expect(source.callCount == 1)
        #expect(loadable.phase == .loaded)
    }

    @Test func anAnswerThatArrivesAfterInvalidationIsThrownAway() async {
        // Cancelling is a request, not a guarantee: this source finishes anyway, so only the generation check helps.
        let source = Source(delay: .milliseconds(120), ignoresCancellation: true)
        let loadable = Loadable { try await source.fetch() }
        let task = Task { await loadable.loadIfNeeded() }
        try? await Task.sleep(for: .milliseconds(30))

        loadable.invalidate()
        await task.value
        try? await Task.sleep(for: .milliseconds(250))

        #expect(source.callCount == 1, "the request really ran to the end")
        #expect(loadable.phase == .idle)
        #expect(loadable.value == nil, "late data must not reappear after sign-out")
    }

    @Test func anInvalidatedScreenStaysDead() async {
        let source = Source()
        let loadable = Loadable { try await source.fetch() }
        loadable.invalidate()
        await loadable.loadIfNeeded()
        await loadable.reload()
        #expect(source.callCount == 0)
        #expect(loadable.phase == .idle)
    }
}
