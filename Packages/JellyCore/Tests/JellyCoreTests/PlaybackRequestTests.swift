import Foundation
import Testing
@testable import JellyCore

@MainActor @Suite struct PlaybackRequestTests {
    private let first = Track(id: "first", title: "First", artistName: "Artist")
    private let second = Track(id: "second", title: "Second", artistName: "Artist")
    private let album = Album(id: "album", title: "Album", artistName: "Artist")

    private func library(_ host: String, handler: @escaping MockURLProtocol.Handler) -> LibraryClient {
        MockURLProtocol.register(host: host, handler: handler)
        let session = UserSession(serverURL: URL(string: "https://\(host)")!, serverID: "server", userID: "user",
                                  userName: "Test", accessToken: "fixture-token")
        return LibraryClient(session: session, client: ClientInfo(deviceName: "Test", deviceId: "test", version: "1"),
                             urlSession: MockURLProtocol.makeSession())
    }

    private func player() -> PlayerEngine {
        PlayerEngine(backend: FakeBackend()) { URL(string: "https://audio.invalid/\($0.id)") }
    }

    @Test func explicitLibrarySelectionFetchesUnloadedPagesAndPreservesRepeatedSongs() async throws {
        let duplicate = Track(id: "same", title: "Repeated", artistName: "Artist")
        let rows: [LibraryEntry?] = [.track(first), nil, .track(second), .track(duplicate), .track(second), nil, .track(first), .track(duplicate)]
        let list = PagedList(pageSize: 2) { start, limit in
            LibraryPage(items: Array(rows.dropFirst(start).prefix(limit)), startIndex: start, totalCount: rows.count)
        }
        let library = library("selection.test") { _ in throw URLError(.badURL) }
        let player = player()
        let request = PlaybackRequest.librarySelection(list, indices: [7, 0, 3, 1, 7], shuffled: false)
        #expect(try await request.perform(on: player, using: library, isCurrent: { true }))
        #expect(player.queue.map(\.id) == ["first", "same", "same"])
        try #require(player.queueItems.count == 3)
        #expect(player.queueItems[1].id != player.queueItems[2].id)
        #expect(player.currentTrack?.id == "first" && request.replacesQueue)
        let shuffled = PlaybackRequest.librarySelection(list, indices: [0, 3, 7], shuffled: true)
        #expect(try await shuffled.perform(on: player, using: library, isCurrent: { true }))
        #expect(player.isShuffled && player.queue.count == 3)
    }

    @Test func directPlaybackAndQueueActionsKeepTheirMeaningWithoutFetchingAnything() async throws {
        let requests = RequestRecorder()
        let library = library("dispatch-direct.test") { request in
            requests.record(request.url)
            throw URLError(.badServerResponse)
        }
        let player = player()
        let started = try await PlaybackRequest.track(first).perform(on: player, using: library, isCurrent: { true })
        #expect(started && player.currentTrack == first && player.isPlaying)
        _ = try await PlaybackRequest.addToQueue([second]).perform(on: player, using: library, isCurrent: { true })
        #expect(player.queue == [first, second] && player.currentTrack == first)
        _ = try await PlaybackRequest.playNext([first]).perform(on: player, using: library, isCurrent: { true })
        #expect(player.queue == [first, first, second])
        _ = try await PlaybackRequest.tracks([first, second], startingAt: 1, shuffled: false)
            .perform(on: player, using: library, isCurrent: { true })
        #expect(player.queue == [first, second] && player.currentTrack == second)
        let empty = try await PlaybackRequest.tracks([], startingAt: nil, shuffled: false)
            .perform(on: player, using: library, isCurrent: { true })
        #expect(!empty && player.currentTrack == second)
        #expect(requests.recorded.isEmpty)
        #expect(!PlaybackRequest.enqueue(.album(album), next: true).replacesQueue)
    }

    @Test func anAlbumTapLoadsEveryPageAndReplacesTheExistingQueue() async throws {
        let requests = RequestRecorder()
        let library = library("dispatch-album.test") { request in
            requests.record(request.url)
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let offset = query.first { $0.name == "StartIndex" }?.value
            let id = offset == "0" ? "one" : "two"
            let data = Data("{\"Items\":[{\"Id\":\"\(id)\",\"Name\":\"Song\",\"Type\":\"Audio\"}],\"TotalRecordCount\":2}".utf8)
            return (httpResponse(request.url), data)
        }
        let player = player()
        player.play([first])
        let played = try await PlaybackRequest.album(album).perform(on: player, using: library, isCurrent: { true })
        #expect(played && player.queue.map(\.id) == ["one", "two"] && player.currentTrack?.id == "one")
        #expect(requests.recorded.count == 2)
        _ = try await PlaybackRequest.enqueue(.album(album), next: false)
            .perform(on: player, using: library, isCurrent: { true })
        #expect(player.queue.map(\.id) == ["one", "two", "one", "two"])
    }

    @Test func shuffledCollectionsLoadTheWholeCollectionAndEnableShuffleBeforePlayback() async throws {
        let library = library("dispatch-siri-shuffle.test") { request in
            let items = (0..<8).map { ["Id": "song-\($0)", "Name": "Song \($0)", "Type": "Audio"] }
            return (httpResponse(request.url), try JSONSerialization.data(withJSONObject: ["Items": items, "TotalRecordCount": 8]))
        }
        let player = player()
        let started = try await PlaybackRequest.shuffledCollection(.album(album)).perform(on: player, using: library, isCurrent: { true })
        #expect(started && player.isPlaying && player.isShuffled)
        #expect(Set(player.queue.map(\.id)) == Set((0..<8).map { "song-\($0)" }))
        #expect(player.queue.count == 8 && player.currentTrack != nil)
    }

    @Test func mixesStartWithTheArtistsOwnSongWithoutDuplicatingIt() async throws {
        let library = library("dispatch-mix.test") { request in
            let ids = request.url!.path.contains("InstantMix") ? ["other", "own", "last"] : ["own"]
            let items = ids.map { ["Id": $0, "Name": $0, "Type": "Audio"] }
            return (httpResponse(request.url), try JSONSerialization.data(withJSONObject: ["Items": items]))
        }
        let player = player()
        _ = try await PlaybackRequest.artistMix(Artist(id: "artist", name: "Artist"))
            .perform(on: player, using: library, isCurrent: { true })
        #expect(player.queue.map(\.id) == ["own", "other", "last"])
    }

    @Test func blendArtistMixInterleavesFeaturedArtistTracksWithoutDuplicatesAndFallsBack() {
        let own = (1...3).map { Track(id: "own-\($0)", title: "Own \($0)", artistName: "Artist") }
        let mix = [Track(id: "own-2", title: "Dup", artistName: "Artist")]
            + (1...5).map { Track(id: "mix-\($0)", title: "Mix \($0)", artistName: "Other") }
        let blended = PlaybackRequest.blendArtistMix(own: own, mix: mix)
        #expect(blended.map(\.id) == ["own-1", "mix-1", "mix-2", "own-2", "mix-3", "mix-4", "own-3", "mix-5"])

        #expect(PlaybackRequest.blendArtistMix(own: [], mix: mix).map(\.id) == ["own-2", "mix-1", "mix-2", "mix-3", "mix-4", "mix-5"])
        #expect(PlaybackRequest.blendArtistMix(own: own, mix: []).map(\.id) == ["own-1", "own-2", "own-3"])
    }

    @Test func artistMixBlendsMultipleOwnTracksAcrossTheQueue() async throws {
        let library = library("dispatch-blended-mix.test") { request in
            let ids = request.url!.path.contains("InstantMix")
                ? ["sim-1", "own-1", "sim-2", "sim-3", "sim-4"]
                : ["own-1", "own-2"]
            let items = ids.map { ["Id": $0, "Name": $0, "Type": "Audio"] }
            return (httpResponse(request.url), try JSONSerialization.data(withJSONObject: ["Items": items]))
        }
        let player = player()
        _ = try await PlaybackRequest.artistMix(Artist(id: "artist", name: "Artist"))
            .perform(on: player, using: library, isCurrent: { true })
        #expect(player.queue.map(\.id) == ["own-1", "sim-1", "sim-2", "own-2", "sim-3", "sim-4"])
    }

    @Test func anArtistTapPlaysTheirMostPlayedSongsAndReplacesTheQueue() async throws {
        let requests = RequestRecorder()
        let library = library("dispatch-artist.test") { request in
            requests.record(request.url)
            let items = ["hit1", "hit2"].map { ["Id": $0, "Name": $0, "Type": "Audio"] }
            return (httpResponse(request.url), try JSONSerialization.data(withJSONObject: ["Items": items, "TotalRecordCount": 2]))
        }
        let player = player()
        player.play([first])
        let played = try await PlaybackRequest.artist(Artist(id: "artist", name: "Artist"))
            .perform(on: player, using: library, isCurrent: { true })
        #expect(played && player.queue.map(\.id) == ["hit1", "hit2"] && player.currentTrack?.id == "hit1")
        let query = URLComponents(url: try #require(requests.recorded.first), resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(query.first { $0.name == "ArtistIds" }?.value == "artist")
        #expect(query.first { $0.name == "SortBy" }?.value?.hasPrefix("PlayCount") == true, "the most played songs")
        #expect(PlaybackRequest.artist(Artist(id: "artist", name: "Artist")).replacesQueue)
    }

    @Test func aChangedSessionRejectsAResolvedAlbumWithoutTouchingThePlayer() async throws {
        let requests = RequestRecorder()
        let library = library("dispatch-session.test") { request in
            requests.record(request.url)
            return (httpResponse(request.url), Data(#"{"Items":[{"Id":"late","Name":"Late","Type":"Audio"}],"TotalRecordCount":1}"#.utf8))
        }
        let player = player()
        player.play([first])
        var checks = 0
        do {
            _ = try await PlaybackRequest.album(album).perform(on: player, using: library) {
                checks += 1
                return checks == 1 // account valid before loading, gone when the response arrives
            }
            Issue.record("an obsolete request must be cancelled")
        } catch is CancellationError {} catch { Issue.record("unexpected error: \(error)") }
        #expect(requests.recorded.count == 1 && player.queue == [first])
        let before = requests.recorded.count
        await #expect(throws: CancellationError.self) {
            try await PlaybackRequest.album(album).perform(on: player, using: library, isCurrent: { false })
        }
        #expect(requests.recorded.count == before)
    }

    @Test func cancelledRequestsAndNetworkFailuresPreserveTheQueue() async {
        let library = library("dispatch-error.test") { _ in throw URLError(.notConnectedToInternet) }
        let player = player()
        player.play([first])
        await #expect(throws: (any Error).self) {
            try await PlaybackRequest.album(album).perform(on: player, using: library, isCurrent: { true })
        }
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await #expect(throws: CancellationError.self) {
                try await PlaybackRequest.track(second).perform(on: player, using: library, isCurrent: { true })
            }
        }
        await task.value
        #expect(player.queue == [first])
    }
}
