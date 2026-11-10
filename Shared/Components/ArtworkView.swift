import SwiftUI
import JellyCore

/// Square artwork that fills the size proposed by its parent. Use `.frame(width:height:)` for a fixed cover size.
/// Missing, loading and failed covers keep the same neutral placeholder and never collapse the layout.
struct ArtworkView: View {
    let image: ImageRef?
    var cornerRadius: CGFloat = 10
    var placeholderSymbol = "music.note"
    var pixelWidth = 600

    @Environment(\.artworkStore) private var store
    @State private var loaded: Image?
    @State private var loadedRequest: Request?

    private struct Request: Hashable {
        let image: ImageRef?
        let width: Int
        let storeID: ObjectIdentifier?
    }

    private var request: Request {
        Request(image: image, width: pixelWidth, storeID: store.map(ObjectIdentifier.init))
    }

    var body: some View {
        let current = request
        let displayed = loadedRequest == current ? loaded : image.flatMap { store?.cachedImage(for: $0, width: pixelWidth) }
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let displayed {
                    displayed.resizable().scaledToFill()
                } else {
                    Rectangle().fill(Theme.ink3)
                        .overlay {
                            Image(systemName: placeholderSymbol)
                                .font(.title2)
                                .foregroundStyle(Theme.muted)
                        }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .accessibilityHidden(true) // The containing row/card supplies the title, avoiding duplicate announcements.
            .task(id: current) {
                loaded = nil
                loadedRequest = nil
                guard let image = current.image, let store else { return }
                let result = await store.image(for: image, width: current.width)
                guard !Task.isCancelled else { return }
                loaded = result
                loadedRequest = current
            }
    }
}

#if DEBUG
#Preview("Artwork · loaded and missing") {
    HStack(spacing: 16) {
        ArtworkView(image: ComponentPreviewData.albums[0].image)
        ArtworkView(image: nil)
    }
    .frame(width: 340)
    .padding()
    .environment(\.artworkStore, ComponentPreviewData.artwork)
    .jellyBeatTheme()
}
#endif
