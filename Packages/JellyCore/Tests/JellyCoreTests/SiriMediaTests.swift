import Testing
@testable import JellyCore

@Suite struct SiriMediaTests {
    @Test func exactNamesWinButSameNamedAlbumsStayAmbiguous() {
        let results = SearchResults(albums: [Album(id: "a", title: "Écho", artistName: "One"),
                                             Album(id: "b", title: "Echo", artistName: "Two"),
                                             Album(id: "c", title: "Echoes", artistName: "Three")])
        let choices = SiriMediaSelection.matches(in: results, name: " echo ", kind: .album, artist: nil)
        #expect(choices.count == 2)
        #expect(choices.map(\.artist) == ["One", "Two"])
        let selected = SiriMediaSelection.matches(in: results, name: "Echo", kind: .album, artist: "TWO")
        #expect(selected.count == 1)
        guard case .album(let album) = selected.first?.request else { Issue.record("the selected album must be played"); return }
        #expect(album.id == "b")
        #expect(SiriMediaSelection.matches(in: results, name: "Echo", kind: .song, artist: nil).isEmpty)
        #expect(SiriMediaSelection.matches(in: results, name: "Echo", kind: .album, artist: "Missing").isEmpty)
    }
    @Test func spokenPunctuationCollaboratorsAndAlbumQualifiersSelectTheRightSong() {
        let track = Track(id: "right", title: "Rock & Roll", artistName: "AC/DC, Guest", artists: [EntityRef(id: "acdc", name: "AC/DC")],
                          album: EntityRef(id: "studio", name: "Studio"))
        let wrong = Track(id: "wrong", title: "Rock & Roll", artistName: "AC/DC", album: EntityRef(id: "live", name: "Live"))
        let results = SearchResults(tracks: [wrong, track])
        let matches = SiriMediaSelection.matches(in: results, name: "Rock Roll", kind: .song, artist: "ACDC", album: "Studio")
        #expect(matches.count == 1)
        guard case .song(let chosen) = matches.first else { Issue.record("must match song and qualifiers"); return }
        #expect(chosen.id == "right")
    }
    @Test func everySupportedKindKeepsItsPlaybackRequestAndChoicesAreBounded() {
        let results = SearchResults(tracks: [Track(id: "t", title: "Echo", artistName: "One")],
                                   artists: [Artist(id: "ar", name: "Echo")], playlists: [Playlist(id: "p", name: "Echo")])
        let matches = SiriMediaSelection.matches(in: results, name: "Echo", kind: nil, artist: nil)
        #expect(matches.count == 3)
        guard case .track = matches[0].request, case .artist = matches[1].request, case .playlist = matches[2].request else {
            Issue.record("Siri must preserve item kinds"); return
        }
        let many = SearchResults(tracks: (0..<40).map { Track(id: "\($0)", title: "Song \($0)", artistName: "One") })
        #expect(SiriMediaSelection.matches(in: many, name: "Song", kind: nil, artist: nil).count == 5)
    }
}
