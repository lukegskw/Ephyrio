import SwiftUI
import JellyCore

/// Square mix card for "Made for you" so mixes look distinct from artist profile circles.
struct ArtistMixCard: View {
    let artist: Artist

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ArtworkView(image: artist.image, placeholderSymbol: "waveform")
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(8)
                        .background(Theme.ink2.opacity(0.92), in: Circle())
                        .overlay { Circle().strokeBorder(Theme.line, lineWidth: 1) }
                        .padding(8)
                        .accessibilityHidden(true)
                }
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.text("\(artist.name) Mix"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.text)
                Text(L10n.text("\(artist.name) & similar"))
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
            }
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Artist mix card") {
    HStack(alignment: .top, spacing: 16) {
        ArtistMixCard(artist: ComponentPreviewData.artists[0])
        ArtistMixCard(artist: ComponentPreviewData.artists[1])
    }
    .frame(width: 340)
    .padding()
    .environment(\.artworkStore, ComponentPreviewData.artwork)
    .ephyrioTheme()
}
#endif
