import SwiftUI
import JellyCore

/// Width is supplied by a grid or carousel; navigation belongs to the containing screen.
struct AlbumCard: View {
    let album: Album

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ArtworkView(image: album.image)
                .overlay(alignment: .bottomTrailing) {
                    if album.isFavorite {
                        Image(systemName: "heart.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.gold)
                            .padding(8)
                            .background(Theme.ink2, in: Circle())
                            .padding(8)
                            .accessibilityHidden(true)
                    }
                }
            VStack(alignment: .leading, spacing: 3) {
                Text(album.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.text)
                Text(album.artistName)
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
            }
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(album.isFavorite ? L10n.text("Favorite") : "")
    }
}

#if DEBUG
#Preview("Album card") {
    HStack(alignment: .top, spacing: 16) {
        AlbumCard(album: ComponentPreviewData.albums[0])
        AlbumCard(album: ComponentPreviewData.albums[1])
    }
    .frame(width: 340)
    .padding()
    .environment(\.artworkStore, ComponentPreviewData.artwork)
    .ephyrioTheme()
}
#endif
