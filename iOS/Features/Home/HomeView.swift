import SwiftUI
import JellyCore

/// Everything a screen can ask the shell to start playing. The shell loads what is needed (it may be a network
/// request) and checks that the session is still the same before touching the player.
enum PlaybackRequest {
    case shuffle
    case track(Track)
    case artistMix(Artist)
    /// An artist radio that begins with one of the artist's own songs and goes on with the server's mix.
    case artistRadio(Artist, firstSong: Track)
    /// The track at `index` of a library list, followed by the rows after it (the list's own order).
    case libraryTrack(PagedList, index: Int)
    /// Songs a screen already has (an album, a playlist, an artist's top songs). `startingAt` nil with `shuffled` starts anywhere.
    case tracks([Track], startingAt: Int?, shuffled: Bool)
    case playNext([Track])
    case addToQueue([Track])
    /// Queue a collection (loaded first) right after the current song, or at the end.
    case enqueue(EnqueueSource, next: Bool)
}

struct HomeView: View {
    /// Width of an artist card (and of its round picture).
    private static let artistWidth: CGFloat = 132

    let model: HomeModel
    let player: PlayerEngine
    let isStartingPlayback: Bool
    let playbackError: String?
    let play: (PlaybackRequest) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                hero.padding(.horizontal, 20)
                if let playbackError {
                    Text(playbackError).font(.callout).foregroundStyle(Theme.muted)
                        .padding(.horizontal, 20).accessibilityIdentifier("home.loadError")
                }
                if !model.failedSections.isEmpty {
                    HStack(alignment: .top) {
                        Text(model.snapshot?.isEmpty == false
                             ? "Some music couldn't refresh. Your saved selections are still here."
                             : "Couldn't load your music. Check your connection and try again.")
                            .font(.callout).foregroundStyle(Theme.muted)
                        Spacer(minLength: 8)
                        Button("Retry") { Task { await model.refresh() } }
                            .disabled(model.isRefreshing)
                            .accessibilityIdentifier("home.retry")
                    }
                    .padding(.horizontal, 20)
                }
                if let snapshot = model.snapshot, !snapshot.isEmpty {
                    shelves(snapshot)
                } else if model.isRefreshing || (model.snapshot == nil && model.failedSections.isEmpty) {
                    ProgressView("Loading your music…")
                        .frame(maxWidth: .infinity).padding(.vertical, 40)
                } else if model.failedSections.isEmpty {
                    ContentUnavailableView("Make yourself at home", systemImage: "music.note.house",
                                           description: Text("Add music to your Jellyfin library to find it here."))
                        .accessibilityIdentifier("home.empty")
                }
            }
            .padding(.vertical, 20)
        }
        .accessibilityIdentifier("home.scroll")
        .task { await model.loadIfNeeded() }
        .refreshable { await model.refresh() }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("A fresh mix, just for you.")
                .font(.title2.bold()).foregroundStyle(Theme.text)
            Text("Rediscover your favorites and take a different turn.")
                .font(.subheadline).foregroundStyle(Theme.muted)
            Button { play(.shuffle) } label: {
                HStack(spacing: 10) {
                    if isStartingPlayback { ProgressView().tint(Theme.ink) }
                    else { Image(systemName: "shuffle") }
                    Text(isStartingPlayback ? "Loading your music…" : "Shuffle your music").fontWeight(.semibold)
                }
                .padding(.horizontal, 18).padding(.vertical, 12)
                .foregroundStyle(Theme.ink).background(Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain).disabled(isStartingPlayback)
            .accessibilityIdentifier("home.playMix")
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.ink2, in: RoundedRectangle(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.line, lineWidth: 1) }
    }

    @ViewBuilder
    private func shelves(_ snapshot: HomeSnapshot) -> some View {
        if !snapshot.recentlyPlayed.isEmpty {
            SectionCarousel("Recently played") {
                ForEach(snapshot.recentlyPlayed) { track in
                    Button { play(.track(track)) } label: { trackCard(track) }
                        .accessibilityLabel("Play \(track.title) by \(track.artistName)")
                        .accessibilityIdentifier("home.recent.\(track.id)")
                        .trackMenu(track)
                }
            }
            .buttonStyle(.plain).disabled(isStartingPlayback)
        }
        if !snapshot.recentlyAdded.isEmpty {
            SectionCarousel("Recently added") {
                ForEach(snapshot.recentlyAdded) { album in
                    NavigationLink(value: album) { AlbumCard(album: album) }
                        .accessibilityLabel("Open album \(album.title) by \(album.artistName)")
                        .accessibilityIdentifier("home.new.\(album.id)")
                        .albumMenu(album)
                }
            }
            .buttonStyle(.plain).disabled(isStartingPlayback)
        }
        if !snapshot.favorites.isEmpty {
            SectionCarousel("Your favorites") {
                ForEach(snapshot.favorites) { favorite in
                    favoriteCard(favorite).accessibilityIdentifier("home.favorite.\(favorite.id)")
                }
            }
            .buttonStyle(.plain).disabled(isStartingPlayback)
        }
        if !snapshot.mixes.isEmpty {
            // One shelf for both: the card opens the artist, the small play button on the picture starts a mix of them.
            SectionCarousel("Your artists", itemWidth: Self.artistWidth) {
                ForEach(snapshot.mixes) { artist in
                    NavigationLink(value: artist) { ArtistCircle(artist: artist) }
                        .accessibilityLabel("Open artist \(artist.name)")
                        .accessibilityIdentifier("home.artist.\(artist.id)")
                        .artistMenu(artist)
                        .overlay(alignment: .topTrailing) {
                            Button { play(.artistMix(artist)) } label: {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(Theme.ink)
                                    .frame(width: 40, height: 40)
                                    .background(Theme.accent, in: Circle())
                                    .overlay { Circle().strokeBorder(Theme.ink, lineWidth: 3) }
                                    .frame(width: 48, height: 48)
                                    .contentShape(Rectangle())
                            }
                            // The picture is as wide as the card, so its bottom right corner is this far down.
                            .padding(.top, Self.artistWidth - 48)
                            .accessibilityLabel("Play a mix inspired by \(artist.name)")
                            .accessibilityIdentifier("home.mix.\(artist.id)")
                        }
                }
            }
            .buttonStyle(.plain).disabled(isStartingPlayback)
        }
        if !snapshot.randomAlbums.isEmpty {
            SectionCarousel("Explore your albums") {
                ForEach(snapshot.randomAlbums) { album in
                    NavigationLink(value: album) { AlbumCard(album: album) }
                        .albumMenu(album)
                        .accessibilityLabel("Open album \(album.title) by \(album.artistName)")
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
