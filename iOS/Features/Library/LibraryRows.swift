import SwiftUI
import JellyCore

/// One row of a library list: artwork (or a symbol), a title and a line of detail.
struct LibraryRow: View {
    let image: ImageRef?
    var circular = false
    var placeholderSymbol: String?
    let title: String
    let subtitle: String
    var isFavorite = false
    var showsChevron = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 12) {
            artwork.frame(width: 56, height: 56).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.body.weight(.medium)).foregroundStyle(Theme.text).lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.subheadline).foregroundStyle(Theme.muted).lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isFavorite {
                Image(systemName: "heart.fill").font(.caption).foregroundStyle(Theme.gold).accessibilityHidden(true)
            }
            if showsChevron {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(isFavorite ? L10n.text("Favorite") : "")
    }

    @ViewBuilder
    private var artwork: some View {
        if let placeholderSymbol, image == nil {
            RoundedRectangle(cornerRadius: 10).fill(Theme.ink3)
                .overlay { Image(systemName: placeholderSymbol).font(.title3).foregroundStyle(Theme.accent) }
        } else {
            ArtworkView(image: image, cornerRadius: circular ? 28 : 10, pixelWidth: 168)
        }
    }
}

extension LibraryRow {
    init(album: Album) {
        self.init(image: album.image, title: album.title,
                  subtitle: [album.artistName, album.year.map(String.init)].compactMap { $0 }.joined(separator: " · "),
                  isFavorite: album.isFavorite)
    }

    init(artist: Artist) {
        let albums = artist.albumCount.map { "\($0) album\($0 == 1 ? "" : "s")" } ?? ""
        self.init(image: artist.image, circular: true, title: artist.name, subtitle: albums, isFavorite: artist.isFavorite)
    }

    init(playlist: Playlist) {
        let songs = playlist.trackCount.map { "\($0) song\($0 == 1 ? "" : "s")" } ?? ""
        self.init(image: playlist.image, placeholderSymbol: "music.note.list", title: playlist.name, subtitle: songs,
                  isFavorite: playlist.isFavorite)
    }

    init(genre: Genre) {
        self.init(image: genre.image, placeholderSymbol: "guitars", title: genre.name, subtitle: "", showsChevron: true)
    }
}

/// A row whose page has not arrived yet.
struct SkeletonRow: View {
    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 10).fill(Theme.ink3).frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 8) {
                RoundedRectangle(cornerRadius: 4).fill(Theme.ink3).frame(width: 160, height: 14)
                RoundedRectangle(cornerRadius: 4).fill(Theme.ink3).frame(width: 100, height: 12)
            }
            Spacer()
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.text("Loading"))
    }
}

struct RetryRow: View {
    let retry: () -> Void

    var body: some View {
        HStack {
            Image(systemName: "wifi.exclamationmark").foregroundStyle(Theme.muted)
            Text(L10n.text("Couldn't load these items")).font(.subheadline).foregroundStyle(Theme.muted)
            Spacer()
            Button(L10n.text("Retry"), action: retry).accessibilityIdentifier("library.retryPage")
        }
        .padding(.vertical, 14)
    }
}
