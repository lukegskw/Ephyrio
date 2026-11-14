import SwiftUI
import JellyCore

struct ArtistCircle: View {
    let artist: Artist

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 8) {
            ArtworkView(image: artist.image, cornerRadius: 0, placeholderSymbol: "person.fill")
                .clipShape(Circle())
            Text(artist.name)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.text)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .frame(maxWidth: .infinity)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Artist circle") {
    HStack(alignment: .top, spacing: 16) {
        ArtistCircle(artist: ComponentPreviewData.artists[0])
        ArtistCircle(artist: ComponentPreviewData.artists[1])
    }
    .frame(width: 340)
    .padding()
    .environment(\.artworkStore, ComponentPreviewData.artwork)
    .jellyBeatTheme()
}
#endif
