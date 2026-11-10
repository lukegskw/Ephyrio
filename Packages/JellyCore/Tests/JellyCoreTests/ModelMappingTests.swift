import Foundation
import JellyfinAPI
import Testing
@testable import JellyCore

/// Decodes fixtures the way the SDK client does. The SDK's own date strategy is internal, and Jellyfin sends
/// 7 fractional digits, so fractions are dropped before parsing (precision is irrelevant to these tests).
private func decoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .custom { decoder in
        let raw = try decoder.singleValueContainer().decode(String.self)
        let whole = raw.replacing(/\.\d+/, with: "")
        guard let date = try? Date(whole, strategy: .iso8601) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: raw))
        }
        return date
    }
    return decoder
}

private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

private func item(_ name: String) throws -> BaseItemDto {
    try decoder().decode(BaseItemDto.self, from: fixture(name))
}

@Suite struct TrackMappingTests {
    @Test func mapsAFullTrack() throws {
        let track = try #require(Track(try item("track")))

        #expect(track.id == "trk-0002")
        #expect(track.title == "Glass Tides")
        #expect(track.artistName == "Nova Reyes")
        #expect(track.artists == [EntityRef(id: "art-0001", name: "Nova Reyes")])
        #expect(track.albumArtistName == "Nova Reyes")
        #expect(track.album == EntityRef(id: "alb-0001", name: "Glass Tides"))
        #expect(track.trackNumber == 2)
        #expect(track.discNumber == 1)
        #expect(track.duration == 248)            // 2_480_000_000 ticks of 100 ns
        #expect(track.year == 2024)
        #expect(track.genres == ["Electronic", "Ambient"])
        #expect(track.container == "flac")
        #expect(track.isFavorite)
        #expect(track.playCount == 7)
    }

    @Test func fallsBackToTheAlbumArtworkWhenTheTrackHasNone() throws {
        let track = try #require(Track(try item("track")))
        #expect(track.image == ImageRef(itemID: "alb-0001", tag: "tag-album", blurHash: "LKO2?U%2Tw=w]~RBVZRi};RPxuwH"))
    }

    @Test func prefersTheTracksOwnArtwork() throws {
        let track = try #require(Track(try item("track-collab")))
        #expect(track.image == ImageRef(itemID: "trk-0104", tag: "tag-own", blurHash: "L6PZfSi_.AyE_3t7t7R**0o#DgR4"))
    }

    @Test func joinsMultipleArtistsAndKeepsTheirIds() throws {
        let track = try #require(Track(try item("track-collab")))
        #expect(track.artistName == "Nova Reyes, Okaro")
        #expect(track.artists.map(\.id) == ["art-0001", "art-0003"])
        #expect(track.albumArtistName == "Various Artists")
    }

    @Test func yearComesFromPremiereDateInUTCWhenProductionYearIsMissing() throws {
        // 2023-12-31T23:30Z is still 2023 in UTC, whatever the machine's time zone is.
        #expect(try #require(Track(try item("track-collab"))).year == 2023)
    }

    @Test func aBareTrackGetsSafeDefaults() throws {
        let track = try #require(Track(try item("track-minimal")))
        #expect(track.title == "Untitled")
        #expect(track.artistName == "Unknown Artist")
        #expect(track.artists.isEmpty)
        #expect(track.album == nil)
        #expect(track.duration == 0)
        #expect(track.year == nil)
        #expect(track.genres.isEmpty)
        #expect(!track.isFavorite)
        #expect(track.playCount == 0)
        #expect(track.image == nil)
    }

    @Test func usesTheAlbumArtistWhenNoPerformerIsListed() throws {
        let page = try decoder().decode(BaseItemDtoQueryResult.self, from: fixture("items-mixed"))
        let afterglow = try #require(page.items?.tracks.first { $0.id == "trk-0005" })
        #expect(afterglow.artistName == "Nova Reyes")
    }

    @Test func rejectsOtherKindsAndItemsWithoutIdOrName() throws {
        #expect(Track(try item("album")) == nil)
        #expect(Track(BaseItemDto(id: "x", type: .audio)) == nil, "no name")
        #expect(Track(BaseItemDto(name: "x", type: .audio)) == nil, "no id")
        #expect(Track(BaseItemDto(id: "", name: "x", type: .audio)) == nil, "empty id")
    }
}

@Suite struct CollectionMappingTests {
    @Test func mapsAnAlbum() throws {
        let album = try #require(Album(try item("album")))
        #expect(album.id == "alb-0001")
        #expect(album.title == "Glass Tides")
        #expect(album.artistName == "Nova Reyes")
        #expect(album.artists == [EntityRef(id: "art-0001", name: "Nova Reyes")])
        #expect(album.year == 2024)
        #expect(album.trackCount == 11)
        #expect(album.duration == 2580)
        #expect(album.genres == ["Electronic"])
        #expect(!album.isFavorite)
        #expect(album.image?.itemID == "alb-0001")
        #expect(album.image?.tag == "tag-album")
    }

    @Test func mapsAnArtist() throws {
        let artist = try #require(Artist(try item("artist")))
        #expect(artist.id == "art-0001")
        #expect(artist.name == "Nova Reyes")
        #expect(artist.albumCount == 3)
        #expect(artist.trackCount == 31)
        #expect(artist.genres == ["Electronic", "Ambient"])
        #expect(artist.isFavorite)
        #expect(artist.image == ImageRef(itemID: "art-0001", tag: "tag-artist", blurHash: nil))
    }

    @Test func mapsAPlaylist() throws {
        let playlist = try #require(Playlist(try item("playlist")))
        #expect(playlist.id == "pl-0001")
        #expect(playlist.name == "Late Night Drive")
        #expect(playlist.trackCount == 20)
        #expect(playlist.duration == 7200)
        #expect(playlist.image?.tag == "tag-pl")
    }

    @Test func mapsAGenre() throws {
        let genre = try #require(Genre(try item("genre")))
        #expect(genre.id == "gen-0001")
        #expect(genre.name == "Electronic")
        #expect(genre.image?.tag == "tag-genre")
    }

    @Test func eachMapperRejectsTheWrongKind() throws {
        let track = try item("track")
        #expect(Album(track) == nil)
        #expect(Artist(track) == nil)
        #expect(Playlist(track) == nil)
        #expect(Genre(track) == nil)
        #expect(Artist(try item("album")) == nil)
        #expect(Playlist(try item("artist")) == nil)
    }
}

@Suite struct MixedResponseTests {
    @Test func listHelpersKeepOnlyValidItemsOfTheirKind() throws {
        let page = try decoder().decode(BaseItemDtoQueryResult.self, from: fixture("items-mixed"))
        let items = try #require(page.items)
        #expect(items.count == 6)
        #expect(items.tracks.map(\.id) == ["trk-0001", "trk-0005"], "movie, nameless and id-less items are skipped")
        #expect(items.albums.map(\.id) == ["alb-0001"])
        #expect(items.artists.isEmpty)
        #expect(items.playlists.isEmpty)
        #expect(items.genres.isEmpty)
    }

    @Test func modelsRoundTripThroughCodable() throws {
        let track = try #require(Track(try item("track-collab")))
        let data = try JSONEncoder().encode(track)
        #expect(try JSONDecoder().decode(Track.self, from: data) == track)
    }
}
