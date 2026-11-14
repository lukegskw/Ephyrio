import SwiftUI

/// Lazy, horizontal content with consistent page insets. Cards can be Buttons or NavigationLinks.
struct SectionCarousel<Content: View>: View {
    let title: LocalizedStringKey
    var itemWidth: CGFloat = 152
    private let content: Content

    init(_ title: LocalizedStringKey, itemWidth: CGFloat = 152, @ViewBuilder content: () -> Content) {
        self.title = title
        self.itemWidth = itemWidth
        self.content = content()
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title3.bold())
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 20)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 14) {
                    Group(subviews: content) { subviews in
                        ForEach(subviews) { subview in
                            subview.frame(width: dynamicTypeSize.isAccessibilitySize ? max(itemWidth, 230) : itemWidth)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
        }
    }
}

#if DEBUG
#Preview("Carousels · albums and artists") {
    ComponentGallery()
}
#endif
