import SwiftUI
import JellyCore

struct HomeView: View {
    let model: HomeModel
    let player: PlayerEngine
    let isStartingPlayback: Bool
    let playbackError: String?
    let play: (PlaybackRequest) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                if let playbackError {
                    Text(playbackError).font(.callout).foregroundStyle(Theme.muted)
                        .padding(.horizontal, 20).accessibilityIdentifier("home.loadError")
                }
                if !model.failedSections.isEmpty {
                    HStack(alignment: .top) {
                        Text(model.snapshot?.isEmpty == false
                             ? L10n.text("Some music couldn't refresh. Your saved selections are still here.")
                             : L10n.text("Couldn't load your music. Check your connection and try again."))
                            .font(.callout).foregroundStyle(Theme.muted)
                        Spacer(minLength: 8)
                        Button(L10n.text("Retry")) { Task { await model.refresh() } }
                            .disabled(model.isRefreshing)
                            .accessibilityIdentifier("home.retry")
                    }
                    .padding(.horizontal, 20)
                }
                if let snapshot = model.snapshot, !snapshot.isEmpty {
                    shelves(snapshot)
                } else if model.isRefreshing || (model.snapshot == nil && model.failedSections.isEmpty) {
                    ProgressView(L10n.text("Loading your music…"))
                        .frame(maxWidth: .infinity).padding(.vertical, 40)
                } else if model.failedSections.isEmpty {
                    ContentUnavailableView(L10n.text("Make yourself at home"), systemImage: "music.note.house",
                                           description: Text(L10n.text("Add music to your Jellyfin library to find it here.")))
                        .accessibilityIdentifier("home.empty")
                }
            }
            .padding(.vertical, 20)
        }
        .accessibilityIdentifier("home.scroll")
        .task { await model.loadIfNeeded() }
        .refreshable { await model.refresh() }
    }

    @ViewBuilder
    private func shelves(_ snapshot: HomeSnapshot) -> some View {
        if !snapshot.recentlyPlayed.isEmpty {
            SectionCarousel(L10n.text("Recently played")) {
                ForEach(snapshot.recentlyPlayed) { track in
                    Button { play(.track(track)) } label: { trackCard(track) }
                        .accessibilityLabel(L10n.text("Play \(track.title) by \(track.artistName)"))
                        .accessibilityIdentifier("home.recent.\(track.id)")
                        .trackMenu(track)
                }
            }
            .buttonStyle(.plain).disabled(isStartingPlayback)
        }
        if !snapshot.recentlyAdded.isEmpty {
            SectionCarousel(L10n.text("Recently added")) {
                ForEach(snapshot.recentlyAdded) { album in
                    NavigationLink(value: album) { AlbumCard(album: album) }
                        .accessibilityLabel(L10n.text("Open album \(album.title) by \(album.artistName)"))
                        .accessibilityIdentifier("home.new.\(album.id)")
                        .albumMenu(album)
                }
            }
            .buttonStyle(.plain).disabled(isStartingPlayback)
        }
        if !snapshot.favorites.isEmpty {
            SectionCarousel(L10n.text("Your favorites")) {
                ForEach(snapshot.favorites) { favorite in
                    favoriteCard(favorite).accessibilityIdentifier("home.favorite.\(favorite.id)")
                }
            }
            .buttonStyle(.plain).disabled(isStartingPlayback)
        }
        if !snapshot.artists.isEmpty {
            SectionCarousel(L10n.text("Your artists"), itemWidth: 132) {
                ForEach(snapshot.artists) { artist in
                    NavigationLink(value: artist) { ArtistCircle(artist: artist) }
                        .accessibilityLabel(L10n.text("Open artist \(artist.name)"))
                        .accessibilityIdentifier("home.artist.\(artist.id)")
                        .artistMenu(artist)
                }
            }
            .buttonStyle(.plain).disabled(isStartingPlayback)
        }
        if !snapshot.mixes.isEmpty {
            // Other artists than the shelf above, so the two do not repeat; a tap starts a mix of them.
            SectionCarousel(L10n.text("Made for you"), itemWidth: 132) {
                ForEach(snapshot.mixes) { artist in
                    Button { play(.artistMix(artist)) } label: {
                        VStack(spacing: 6) {
                            ArtistCircle(artist: artist)
                            Text(L10n.text("Artist mix")).font(.caption).foregroundStyle(Theme.muted)
                        }
                    }
                    .accessibilityLabel(L10n.text("Play a mix inspired by \(artist.name)"))
                    .accessibilityIdentifier("home.mix.\(artist.id)")
                }
            }
            .buttonStyle(.plain).disabled(isStartingPlayback)
        }
        if !snapshot.randomAlbums.isEmpty {
            SectionCarousel(L10n.text("Explore your albums")) {
                ForEach(snapshot.randomAlbums) { album in
                    NavigationLink(value: album) { AlbumCard(album: album) }
                        .albumMenu(album)
                        .accessibilityLabel(L10n.text("Open album \(album.title) by \(album.artistName)"))
                        .accessibilityIdentifier("home.random.\(album.id)")
                }
            }
            .buttonStyle(.plain).disabled(isStartingPlayback)
        }
    }

    private func trackCard(_ track: Track) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ArtworkView(image: track.image)
                .overlay(alignment: .bottomTrailing) {
                    if track.isFavorite {
                        Image(systemName: "heart.fill").font(.caption).foregroundStyle(Theme.gold)
                            .padding(8).background(Theme.ink2, in: Circle()).padding(8)
                    }
                }
            Text(track.title).font(.subheadline.weight(.semibold))
                .foregroundStyle(player.currentTrack?.id == track.id ? Theme.accent : Theme.text)
            Text(track.artistName).font(.caption).foregroundStyle(Theme.muted)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func favoriteCard(_ favorite: HomeFavorite) -> some View {
        switch favorite {
        case .track(let track): Button { play(.track(track)) } label: { trackCard(track) }.trackMenu(track)
        case .album(let album): NavigationLink(value: album) { AlbumCard(album: album) }.albumMenu(album)
        case .artist(let artist): NavigationLink(value: artist) { ArtistCircle(artist: artist) }.artistMenu(artist)
        }
    }
}

#if DEBUG
#Preview("Home · carousels") { ShellPreview(queued: true) }
#endif
