import Testing
@testable import JellyCore

@Suite struct CarPlayHomeTests {
    private let track = Track(id: "song", title: "Song", artistName: "Artist")
    private let album = Album(id: "album", title: "Album", artistName: "Artist")
    private let artist = Artist(id: "artist", name: "Artist")

    @Test func shelvesKeepPriorityAndClipToAllThreeSystemLimits() {
        let snapshot = HomeSnapshot(recentlyPlayed: [track, track], favorites: [.album(album)], mixes: [artist])
        let all = CarPlayHomeShelf.project(snapshot, maximumSections: 10, maximumRows: 10, maximumImages: 1)
        #expect(all.map(\.kind) == [.recentlyPlayed, .favorites, .mixes])
        #expect(all.map(\.items.count) == [1, 1, 1])
        #expect(CarPlayHomeShelf.project(snapshot, maximumSections: 1, maximumRows: 5, maximumImages: 3).count == 1)
        #expect(CarPlayHomeShelf.project(snapshot, maximumSections: 5, maximumRows: 2, maximumImages: 3).count == 2)
        for zero in [-1, 0] {
            #expect(CarPlayHomeShelf.project(snapshot, maximumSections: zero, maximumRows: 5, maximumImages: 3).isEmpty)
            #expect(CarPlayHomeShelf.project(snapshot, maximumSections: 5, maximumRows: zero, maximumImages: 3).isEmpty)
            #expect(CarPlayHomeShelf.project(snapshot, maximumSections: 5, maximumRows: 5, maximumImages: zero).isEmpty)
        }
    }

    @Test func emptyShelvesDoNotConsumeCapacityAndAllFavoritesHavePlayableTargets() throws {
        let snapshot = HomeSnapshot(favorites: [.track(track), .album(album), .artist(artist)])
        let shelves = CarPlayHomeShelf.project(snapshot, maximumSections: 1, maximumRows: 1, maximumImages: 10)
        #expect(shelves.map(\.kind) == [.favorites])
        let items = try #require(shelves.first?.items)
        #expect(items == [.track(track), .album(album), .mix(artist)])
        #expect(items.map(\.title) == ["Song", "Album", "Artist"])
        guard case .track(let song) = items[0].request,
              case .album(let record) = items[1].request,
              case .artistMix(let seed) = items[2].request else {
            Issue.record("a Home tap must start the selection, including albums rather than appending them")
            return
        }
        #expect(song == track && record == album && seed == artist)
        #expect(items.allSatisfy { $0.request.replacesQueue })
    }

    @Test func everyShelfOfThePhoneHomeIsThereInThePhonesOrderWithTheRightTapTargets() throws {
        let other = Artist(id: "other", name: "Other")
        let snapshot = HomeSnapshot(recentlyPlayed: [track], recentlyAdded: [album], favorites: [.track(track)],
                                    artists: [artist], mixes: [other], randomAlbums: [album])
        let shelves = CarPlayHomeShelf.project(snapshot, maximumSections: 20, maximumRows: 20, maximumImages: 10)
        #expect(shelves.map(\.kind) == [.recentlyPlayed, .recentlyAdded, .favorites, .artists, .mixes, .randomAlbums],
                "the same shelves in the same order as the phone's Home")
        let byKind = Dictionary(uniqueKeysWithValues: shelves.map { ($0.kind, $0.items) })
        guard case .album(let added) = byKind[.recentlyAdded]?.first?.request,
              case .artist(let played) = byKind[.artists]?.first?.request,
              case .artistMix(let seed) = byKind[.mixes]?.first?.request,
              case .album(let explored) = byKind[.randomAlbums]?.first?.request else {
            Issue.record("each shelf must map its items to the intended request")
            return
        }
        #expect(added == album && explored == album, "an album card plays the album")
        #expect(played == artist, "an artist of Your Artists plays that artist's most played songs")
        #expect(seed == other, "an artist of Made for You starts a mix")
        #expect(shelves.flatMap(\.items).allSatisfy { $0.request.replacesQueue })
        // The tight limits still keep the priority order and clip the rest.
        let three = CarPlayHomeShelf.project(snapshot, maximumSections: 3, maximumRows: 20, maximumImages: 10)
        #expect(three.map(\.kind) == [.recentlyPlayed, .recentlyAdded, .favorites])
    }

    @Test func onlyArtistHomeItemsAreCircular() {
        #expect(CarPlayHomeItem.artist(artist).isCircular)
        #expect(!CarPlayHomeItem.mix(artist).isCircular)
        #expect(!CarPlayHomeItem.track(track).isCircular)
        #expect(!CarPlayHomeItem.album(album).isCircular)
    }
}
