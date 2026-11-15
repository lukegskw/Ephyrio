#if DEBUG
import SwiftUI
import JellyCore
import ImageIO
import UniformTypeIdentifiers

/// Fictional local content. Preview artwork is drawn in SwiftUI; production artwork always comes from Jellyfin.
@MainActor
enum ComponentPreviewData {
    private static let baseAlbums: [Album] = [
        Album(id: "glass-tides", title: "Glass Tides", artistName: "Nova Reyes", year: 2024,
              isFavorite: true, image: ImageRef(itemID: "glass-tides")),
        Album(id: "ember-hours", title: "Ember Hours", artistName: "The Parallels", year: 2022,
              image: ImageRef(itemID: "ember-hours")),
        Album(id: "static-bloom", title: "Static Bloom", artistName: "Okaro", year: 2021),
        Album(id: "fieldnotes", title: "Fieldnotes from the Northern Coast", artistName: "Mira Vale",
              image: ImageRef(itemID: "fieldnotes"))
    ]
    private static let baseArtists: [Artist] = [
        Artist(id: "nova", name: "Nova Reyes", image: ImageRef(itemID: "nova")),
        Artist(id: "parallels", name: "The Parallels"),
        Artist(id: "mira", name: "Mira Vale", image: ImageRef(itemID: "mira"))
    ]
    static var albums: [Album] {
        guard StoreCaptureMode.isActive else { return baseAlbums }
        return baseAlbums.map { Album(id: $0.id, title: $0.title, artistName: $0.artistName, year: $0.year,
                                      isFavorite: $0.isFavorite, image: ImageRef(itemID: $0.id)) }
    }
    static var artists: [Artist] {
        guard StoreCaptureMode.isActive else { return baseArtists }
        return baseArtists.map { Artist(id: $0.id, name: $0.name, image: ImageRef(itemID: $0.id)) }
    }

    private static let baseTracks: [Track] = [
        Track(id: "low-tide", title: "Low Tide", artistName: "Nova Reyes", trackNumber: 1, duration: 222,
              image: ImageRef(itemID: "glass-tides")),
        Track(id: "glass-tides", title: "Glass Tides", artistName: "Nova Reyes", trackNumber: 2,
              duration: 248, isFavorite: true, image: ImageRef(itemID: "glass-tides")),
        Track(id: "harbor", title: "Harbor Lights over the Northern Coast", artistName: "Nova Reyes & Mira Vale",
              trackNumber: 3, duration: 195)
    ]
    static var tracks: [Track] {
        guard StoreCaptureMode.isActive else { return baseTracks }
        return baseTracks.map {
            Track(id: $0.id, title: $0.title, artistName: "Nova Reyes",
                  artists: [EntityRef(id: "nova", name: "Nova Reyes")],
                  album: EntityRef(id: "glass-tides", name: "Glass Tides"), trackNumber: $0.trackNumber,
                  duration: $0.duration, year: 2024, container: $0.id == "low-tide" ? "flac" : "m4a",
                  isFavorite: $0.isFavorite, image: ImageRef(itemID: "glass-tides"))
        }
    }

    static let artwork = ArtworkImageStore { image, _ in
        if let bytes = StoreCaptureMode.artwork(image.itemID) { return bytes }
        let gold = image.itemID == "ember-hours"
        let renderer = ImageRenderer(content:
            ZStack {
                LinearGradient(colors: [gold ? Theme.gold : Theme.accent, Theme.ink3],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().stroke(Theme.text.opacity(0.45), lineWidth: 2)
                    .padding(44).offset(x: 42, y: -30)
                Circle().stroke(Theme.text.opacity(0.25), lineWidth: 1).padding(20)
            }.frame(width: 300, height: 300)
        )
        guard let cgImage = renderer.cgImage else { return nil }
        let bytes = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return bytes as Data
    }
}

/// Preview gallery for visual inspection without a server or a special app launch mode.
struct ComponentGallery: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Ephyrio").font(.largeTitle.bold())
                    Text(L10n.text("Shared components · Verdão")).font(.subheadline).foregroundStyle(Theme.muted)
                }
                .padding(.horizontal, 20)
                SectionCarousel(L10n.text("Recently played")) {
                    ForEach(ComponentPreviewData.albums) { AlbumCard(album: $0) }
                }
                SectionCarousel(L10n.text("Artists"), itemWidth: 112) {
                    ForEach(ComponentPreviewData.artists) { ArtistCircle(artist: $0) }
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(L10n.text("Tracks")).font(.title3.bold()).padding(.bottom, 8)
                    TrackRow(track: ComponentPreviewData.tracks[0])
                    Rectangle().fill(Theme.line).frame(height: 1)
                    TrackRow(track: ComponentPreviewData.tracks[1], isCurrent: true, isPlaying: true)
                    Rectangle().fill(Theme.line).frame(height: 1)
                    TrackRow(track: ComponentPreviewData.tracks[2], isCurrent: true, showsArtwork: false)
                }
                .padding(.horizontal, 20)
            }
            .padding(.vertical, 24)
        }
        .environment(\.artworkStore, ComponentPreviewData.artwork)
        .ephyrioTheme()
    }
}
#endif
