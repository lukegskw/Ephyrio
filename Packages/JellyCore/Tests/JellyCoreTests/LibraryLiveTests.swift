import Foundation
import Testing
@testable import JellyCore

/// Opt-in and read-only: runs every library list (albums, artists, songs, playlists, genres, favorites, a genre's
/// albums) and the A to Z offsets against the real server. The offsets rely on the server's `NameLessThan` filter, which
/// only a real server can confirm. Approve the printed Quick Connect code in Jellyfin. Run:
/// `JELLYBEAT_LIVE_URL=http://your-server:8096 swift test --package-path Packages/JellyCore --filter libraryListsAgainstRealServer`
@MainActor @Suite struct LibraryLiveTests {
    @Test(.enabled(if: liveServerAddress != nil, "set JELLYBEAT_LIVE_URL to run against a real server"),
          .timeLimit(.minutes(10)))
    func libraryListsAgainstRealServer() async throws {
        let address = try #require(liveServerAddress)
        let discovered = try await ServerDiscovery().discover(address)
        print("\n[live] Server: \(discovered.info.serverName) \(discovered.info.version)")

        let store = InMemorySecretStore()
        let client = try DeviceIdentity.clientInfo(store: store, deviceName: "JellyBeat library test")
        let auth = AuthService(store: store, client: client)
        let challenge = try await auth.startQuickConnect(on: discovered.url)
        print("[live] Quick Connect code: \(challenge.code)  (approve it in Jellyfin; 2 minutes)\n")
        let session = try await auth.completeQuickConnect(challenge, pollInterval: .seconds(2), timeout: .seconds(120))
        defer { Task { await auth.signOut() } }
        let library = LibraryClient(session: session, client: client)

        // 1. Every list: its size, a first page, and a page from the middle (which must start where it was asked to).
        var totals: [LibraryKind: Int] = [:]
        for kind in LibraryKind.allCases {
            for favorites in [false, true] {
                let content = LibraryContent(kind: kind, favoritesOnly: favorites)
                let label = "\(kind.rawValue)\(favorites ? " (favorites)" : "")"
                let started = ContinuousClock.now
                do {
                    let first = try await library.libraryPage(content, startIndex: 0, limit: 100)
                    let usable = first.items.compactMap { $0 }.count
                    print("[live] \(label): total \(first.totalCount), first page \(first.items.count) rows (\(usable) usable) in \(ContinuousClock.now - started)")
                    #expect(first.items.count <= 100)
                    #expect(first.totalCount >= first.items.count)
                    #expect(first.items.isEmpty || usable > 0, "\(label): rows came back but none could be turned into items")
                    if let sample = first.items.compactMap({ $0 }).first { print("[live]   e.g. \(describe(sample))") }
                    if !favorites { totals[kind] = first.totalCount }

                    if first.totalCount > 150 {
                        let middle = first.totalCount / 2
                        let page = try await library.libraryPage(content, startIndex: middle, limit: 20)
                        #expect(page.startIndex == middle)
                        #expect(!page.items.isEmpty, "\(label): a page from the middle came back empty")
                        let ids = (first.items + page.items).compactMap { $0?.id }
                        #expect(Set(ids).count == ids.count, "\(label): the same row appears at two positions")
                    }
                } catch {
                    print("[live] \(label): FAILED with \(error)")
                    Issue.record("\(label) failed against the real server: \(error)")
                }
            }
        }

        // 2. Other orders must be accepted by the server (it is easy to name a sort field wrongly).
        for kind in [LibraryKind.albums, .tracks, .artists, .playlists] {
            for field in kind.sortFields where field != .name {
                let content = LibraryContent(kind: kind, sort: .natural(field))
                do {
                    let page = try await library.libraryPage(content, startIndex: 0, limit: 20)
                    print("[live] \(kind.rawValue) sorted by \(field.rawValue): \(page.items.count) rows")
                } catch {
                    print("[live] \(kind.rawValue) sorted by \(field.rawValue): FAILED with \(error)")
                    Issue.record("\(kind.rawValue) sorted by \(field.rawValue) failed: \(error)")
                }
            }
        }

        // 3. The A to Z offsets: ascending, inside the list, and each one must point at the first row of its letter.
        for kind in [LibraryKind.albums, .tracks, .artists] {
            guard let total = totals[kind], total > 40 else { print("[live] A-Z \(kind.rawValue): skipped (only \(totals[kind] ?? 0) rows)"); continue }
            let content = LibraryContent(kind: kind)
            var previous = 0
            var mismatches: [String] = []
            var distinctOffsets: Set<Int> = []
            for letter in LibraryIndex.letters {
                let offset: Int
                do { offset = try await library.libraryOffset(content, before: letter) } catch {
                    Issue.record("A-Z \(kind.rawValue) \(letter): offset failed: \(error)"); continue
                }
                #expect(offset >= previous, "A-Z \(kind.rawValue): \(letter) starts at \(offset), before the previous letter's \(previous)")
                #expect(offset <= total, "A-Z \(kind.rawValue): \(letter) starts at \(offset), past the end (\(total))")
                previous = offset
                distinctOffsets.insert(offset)
                guard letter != "#", offset > 0, offset < total else { continue }
                let rows = try await library.libraryPage(content, startIndex: offset - 1, limit: 2).items
                guard rows.count == 2, let before = rows[0], let at = rows[1] else { continue }
                let (beforeKey, atKey) = (sortKey(before), sortKey(at))
                if atKey < String(letter) || beforeKey >= String(letter) {
                    mismatches.append("\(letter): row \(offset - 1) '\(describe(before))' | row \(offset) '\(describe(at))'")
                }
            }
            // The first version of this check passed while every letter of Songs pointed at the last two rows (checked by
            // luck: those two rows straddle \"B\"). A real library spreads its letters over the whole list.
            if total > 500 { #expect(distinctOffsets.count >= 12, "A-Z \(kind.rawValue): only \(distinctOffsets.count) different offsets for 27 letters") }
            print("[live] A-Z \(kind.rawValue): 27 offsets, last one \(previous) of \(total); \(mismatches.isEmpty ? "every letter points at its first row" : "\(mismatches.count) letter(s) off:")")
            for line in mismatches.prefix(8) { print("[live]   \(line)") }
            // A leading article ("The ") may be sorted by the next word, so display names can disagree at the edges;
            // a systematic error would break most letters.
            #expect(mismatches.count <= 3, "A-Z \(kind.rawValue): \(mismatches.count) of 26 letters do not point at their first row")
        }

        // 3a. "A to Z" must be one ascending run over the whole list. Sampled, because reading 7 000 rows is slow: a list
        // made of several A-Z runs (what `SortBy=SortName` gave for songs) has its letters going down again and again.
        for kind in [LibraryKind.tracks, .albums] {
            guard let total = totals[kind], total > 300 else { continue }
            let content = LibraryContent(kind: kind)
            var letters: [Character] = []
            for step in 0..<40 {
                let position = (total - 25) * step / 39          // stay clear of the few odd rows at the very end
                if let entry = try await library.libraryPage(content, startIndex: position, limit: 1).items.first ?? nil {
                    var key = LibraryClient.titleKey(describe(entry).split(separator: "-", maxSplits: 1).last.map(String.init) ?? "")
                    // Albums are ordered by `SortName`, which drops a leading article ("The Foo" sits under F); songs by
                    // `Name`, which does not (checked live 2026-11-11).
                    if kind == .albums { for article in ["THE ", "AN ", "A "] where key.hasPrefix(article) { key.removeFirst(article.count); break } }
                    letters.append(key.first ?? " ")
                }
            }
            let drops = zip(letters, letters.dropFirst()).filter { $0 > $1 }.count
            print("[live] \(kind.rawValue) in name order, 40 samples: \(String(letters)) (\(drops) drop(s))")
            #expect(drops == 0, "\(kind.rawValue): the list in name order is not one A to Z run (sampled letters \(String(letters)))")
        }

        // 3b. Diagnostics for the Songs list (owner report: every letter jumps to the end on a real phone): the real
        // tail of the list, and the rows around some letters. Titles are printed to the terminal only.
        if let total = totals[.tracks], total > 40 {
            let content = LibraryContent(kind: .tracks)
            let tail = try await library.libraryPage(content, startIndex: max(total - 15, 0), limit: 15).items
            for (offset, entry) in tail.enumerated() {
                print("[live] tail \(total - 15 + offset): \(entry.map(describe) ?? "(empty slot)")")
            }
            for letter: Character in ["B", "M", "Z"] {
                let at = try await library.libraryOffset(content, before: letter)
                let rows = try await library.libraryPage(content, startIndex: max(at - 2, 0), limit: 4).items
                print("[live] letter \(letter) -> \(at) of \(total)")
                for (offset, entry) in rows.enumerated() { print("[live]   row \(max(at - 2, 0) + offset): \(entry.map(describe) ?? "(empty slot)")") }
            }
        }

        // 4. A genre's albums, and a playlist, if the library has them.
        if let genre = try await library.libraryPage(LibraryContent(kind: .genres), startIndex: 0, limit: 1).items.compactMap({ $0 }).first,
           case .genre(let value) = genre {
            let albums = try await library.libraryPage(LibraryContent(kind: .albums, genreID: value.id), startIndex: 0, limit: 50)
            print("[live] genre '\(value.name)': \(albums.totalCount) album(s)")
            #expect(albums.totalCount <= totals[.albums] ?? .max, "a genre cannot have more albums than the library")
        } else {
            print("[live] genres: none in this library")
        }
        if let playlist = try await library.libraryPage(LibraryContent(kind: .playlists), startIndex: 0, limit: 1).items.compactMap({ $0 }).first,
           case .playlist(let value) = playlist {
            let tracks = try await library.playlistTracks(playlistID: value.id)
            print("[live] playlist '\(value.name)': \(tracks.count) song(s) (the list says \(value.trackCount.map(String.init) ?? "?"))")
            if let claimed = value.trackCount { #expect(tracks.count == claimed, "the playlist's tracks do not match its count") }
        } else {
            print("[live] playlists: none in this library")
        }
        // 5. Search: a word taken from the library itself must find its own artist and song, in every group asked.
        if case .artist(let artist)? = try await library.libraryPage(LibraryContent(kind: .artists), startIndex: 0, limit: 1).items.first ?? nil {
            let word = String(artist.name.split(separator: " ").first ?? "")
            let started = ContinuousClock.now
            let found = try await library.search(word)
            print("[live] search '\(word)': \(found.tracks.count) song(s), \(found.albums.count) album(s), \(found.artists.count) artist(s), \(found.playlists.count) playlist(s), \(found.failedKinds) failed, in \(ContinuousClock.now - started)")
            #expect(found.failedKinds == 0, "search: some kinds failed")
            #expect(found.artists.contains { $0.id == artist.id }, "searching for part of an artist's name must find the artist")
            #expect((try await library.search("zzzxqjw")).isEmpty, "nonsense must find nothing")
        }
        print("[live] done; signing out.")
    }

    private func describe(_ entry: LibraryEntry) -> String {
        switch entry {
        case .track(let value): "\(value.artistName) - \(value.title)"
        case .album(let value): "\(value.artistName) - \(value.title)"
        case .artist(let value): value.name
        case .playlist(let value): value.name
        case .genre(let value): value.name
        }
    }

    /// What the server sorts by, approximately: the name without a leading article, upper case.
    private func sortKey(_ entry: LibraryEntry) -> String {
        let name: String
        switch entry {
        case .track(let value): name = value.title
        case .album(let value): name = value.title
        case .artist(let value): name = value.name
        case .playlist(let value): name = value.name
        case .genre(let value): name = value.name
        }
        var key = name.trimmingCharacters(in: .whitespaces).uppercased()
        for article in ["THE ", "AN ", "A "] where key.hasPrefix(article) { key.removeFirst(article.count); break }
        return key
    }

    /// Changes data, so it needs a second switch: makes a playlist, adds a song to it, checks the server's own count and
    /// deletes it again. `JELLYBEAT_LIVE_URL=... JELLYBEAT_LIVE_WRITE_PLAYLIST=1 swift test --package-path Packages/JellyCore --filter playlistWritesAgainstRealServer`
    @Test(.enabled(if: liveServerAddress != nil && ProcessInfo.processInfo.environment["JELLYBEAT_LIVE_WRITE_PLAYLIST"] == "1",
                   "set JELLYBEAT_LIVE_URL and JELLYBEAT_LIVE_WRITE_PLAYLIST=1 (this creates and deletes a playlist)"),
          .timeLimit(.minutes(5)))
    func playlistWritesAgainstRealServer() async throws {
        let address = try #require(liveServerAddress)
        let discovered = try await ServerDiscovery().discover(address)
        let store = InMemorySecretStore()
        let client = try DeviceIdentity.clientInfo(store: store, deviceName: "JellyBeat playlist test")
        let auth = AuthService(store: store, client: client)
        let challenge = try await auth.startQuickConnect(on: discovered.url)
        print("\n[live] Quick Connect code: \(challenge.code)  (approve it in Jellyfin; 2 minutes)\n")
        let session = try await auth.completeQuickConnect(challenge, pollInterval: .seconds(2), timeout: .seconds(120))
        defer { Task { await auth.signOut() } }
        let library = LibraryClient(session: session, client: client)

        let songs = try await library.libraryPage(LibraryContent(kind: .tracks), startIndex: 100, limit: 3).items.compactMap(\.self).compactMap { entry -> Track? in
            if case .track(let track) = entry { track } else { nil }
        }
        try #require(songs.count == 3, "the library needs at least a few songs")
        let name = "JellyBeat test \(Int(Date().timeIntervalSince1970))"

        let made = try await library.createPlaylist(name: name, trackIDs: [songs[0].id])
        print("[live] created playlist '\(name)' (\(made.id)) with 1 song")
        do {
            try await library.addToPlaylist(playlistID: made.id, trackIDs: [songs[1].id, songs[2].id])
            let tracks = try await library.playlistTracks(playlistID: made.id)
            print("[live] after adding two more the server lists \(tracks.count) songs")
            #expect(tracks.map(\.id) == songs.map(\.id), "the playlist must hold the three songs in the order they were added")
            let listed = try await PlaylistEditor.live(library).playlists()
            #expect(listed.contains { $0.id == made.id && $0.name == name }, "the new playlist must appear in the user's playlists")
        } catch {
            try? await library.deleteItem(id: made.id)
            throw error
        }
        try await library.deleteItem(id: made.id)
        let after = try await PlaylistEditor.live(library).playlists()
        print("[live] deleted; the playlist is gone: \(!after.contains { $0.id == made.id })")
        #expect(!after.contains { $0.id == made.id })
    }
}
