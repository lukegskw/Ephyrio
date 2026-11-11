import SwiftUI
import JellyCore

/// The Library tab: a segment bar (Playlists, Artists, Albums, Songs, Genres, Favorites), a sort control and the list.
struct LibraryView: View {
    @Bindable var model: LibraryModel
    let player: PlayerEngine
    let play: (PlaybackRequest) -> Void

    var body: some View {
        VStack(spacing: 0) {
            SegmentChips(selection: $model.segment)
            if model.segment == .favorites {
                Picker("Favorites", selection: $model.favoriteKind) {
                    ForEach(LibraryModel.FavoriteKind.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .accessibilityIdentifier("library.favoriteKind")
            }
            sortBar
            // A new identity per content gives each segment, sort and favorites kind its own list and scroll position.
            LibraryListView(model: model, content: model.content, player: player, play: play)
                .id(model.content)
        }
        .navigationDestination(for: Genre.self) { genre in
            LibraryListView(model: model, content: model.albums(in: genre), player: player, play: play)
                .navigationTitle(genre.name)
                .navigationBarTitleDisplayMode(.inline)
                .background(Theme.ink)
        }
    }

    @ViewBuilder
    private var sortBar: some View {
        let kind = model.content.kind
        if kind.sortFields.count > 1 {
            HStack {
                Menu {
                    ForEach(kind.sortFields, id: \.self) { field in
                        Button { choose(field, for: kind) } label: {
                            if model.sort(for: kind).field == field {
                                Label(field.menuTitle, systemImage: model.sort(for: kind).descending ? "chevron.down" : "chevron.up")
                            } else {
                                Text(field.menuTitle)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.arrow.down").font(.caption)
                        Text(model.sort(for: kind).title).font(.subheadline.weight(.medium))
                    }
                    .foregroundStyle(Theme.accent)
                }
                .accessibilityLabel("Sort: \(model.sort(for: kind).title)")
                .accessibilityIdentifier("library.sort")
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
        }
    }

    /// Picking the current field again flips its direction; picking another starts in that field's natural direction.
    private func choose(_ field: LibrarySort.Field, for kind: LibraryKind) {
        let current = model.sort(for: kind)
        model.setSort(current.field == field ? LibrarySort(field: field, descending: !current.descending) : .natural(field), for: kind)
    }
}

/// A scrolling row of capsules instead of a segmented control: six labels do not fit a phone.
private struct SegmentChips: View {
    @Binding var selection: LibraryModel.Segment

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(LibraryModel.Segment.allCases, id: \.self) { segment in
                    Button { selection = segment } label: {
                        Text(segment.title)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .foregroundStyle(selection == segment ? Theme.ink : Theme.text)
                            .background(selection == segment ? Theme.accent : Theme.ink3, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selection == segment ? .isSelected : [])
                    .accessibilityIdentifier("library.segment.\(segment.rawValue)")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }
}
