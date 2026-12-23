#if DEBUG
import Foundation
import JellyCore

/// Silent, deterministic detail content for previews and UI tests: no network.
enum DetailPreviewData {
    static var provider: DetailsProvider {
        DetailsProvider(
            albumTracks: { album in
                // Two discs of six songs, so the disc headings and the order are exercised.
                (1...12).map { number in
                    Track(id: "\(album.id)-\(number)", title: "\(album.title) · Track \(number)", artistName: album.artistName,
                          trackNumber: number > 6 ? number - 6 : number, discNumber: number > 6 ? 2 : 1,
                          duration: TimeInterval(180 + number * 7), image: album.image)
                }
            },
            artistContent: { artist in
                ArtistContent(
                    topTracks: (1...6).map { number in
                        Track(id: "\(artist.id)-hit-\(number)", title: "\(artist.name) Hit \(number)", artistName: artist.name,
                              duration: TimeInterval(200 + number), playCount: 40 - number, image: artist.image)
                    },
                    albums: [
                        Album(id: "\(artist.id)-album-1", title: "\(artist.name) Live", artistName: artist.name, year: 2023,
                              image: ImageRef(itemID: "preview-1")),
                        Album(id: "\(artist.id)-album-2", title: "\(artist.name) Debut", artistName: artist.name, year: 2018,
                              image: ImageRef(itemID: "preview-2")),
                    ])
            },
            playlistTracks: { playlist in
                (1...20).map { number in
                    Track(id: "\(playlist.id)-\(number)", title: "\(playlist.name) · Song \(number)", artistName: "Artist \(number % 5)",
                          duration: TimeInterval(160 + number), image: ImageRef(itemID: "preview-\(number % 7)"),
                          playlistItemID: "\(playlist.id)-entry-\(number)")
                }
            })
    }
}
#endif
