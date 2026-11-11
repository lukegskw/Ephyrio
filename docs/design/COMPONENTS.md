# Shared SwiftUI components (P3.2)

Open `Shared/Components/` in Xcode. Each component has a named `#Preview` with fictional local data;
no server, credentials or running playback engine is needed. `SectionCarousel.swift` previews the whole gallery.
Preview-only artwork is drawn in SwiftUI and is excluded from Release builds.

- `ArtworkView`: square artwork, neutral placeholder for missing/loading/failed images, configurable corners and pixel width.
- `TrackRow`: title, artist, duration, favorite, and current playing/paused state; optional artwork or track number.
- `AlbumCard`: cover, title, artist, favorite indicator. The parent supplies the width.
- `ArtistCircle`: circular artwork and artist name, with a person placeholder.
- `SectionCarousel`: heading and lazy, horizontally scrolling cards, with consistent insets and aligned scrolling.

Rows and cards are labels. Screens wrap them in `Button` or `NavigationLink` and provide their actions/context menus.
They do not create their own player or make library queries. For example:

```swift
SectionCarousel("Recently played") {
    ForEach(albums) { album in
        NavigationLink(value: album.id) { AlbumCard(album: album) }
            .buttonStyle(.plain)
    }
}
```

`RootView` injects the signed-in account's `ArtworkImageStore` through `environment(\.artworkStore, ...)`.
It uses `ArtworkLoader` (Authorization header), a 32 MiB/200-item decoded memory cache and a 256 MiB HTTP disk
cache partitioned by server/account. HTTP reuse follows server cache headers. Image tags and requested pixel widths
are part of image identity; concurrent views share a request. Images are downsampled to at most 1600 pixels.
Sign-out cancels pending requests and drops decoded images; late completions cannot refill a cleared cache.
The disk cache is disposable and remains available for the same account's next session (clear-cache UI is P3.9).

`Shared/Theme.swift` contains the ADR-001 palette. Apply `.jellyBeatTheme()` at the root of a screen or preview.
Brand tint includes its 30% opacity and is reserved for album headers and Now Playing. Missing production covers
use graphite placeholders; the gradients belong only to the previews.

## Library screens (P3.4, iOS)

Under `iOS/Features/Library/`. `LibraryView` is the tab (segment capsules, sort menu, favorites kind picker);
`LibraryListView` is one long list. They are not shared components yet: tvOS and macOS will have their own screens over the
same `LibraryModel`/`PagedList` in `JellyCore`.

- `LibraryRow`: artwork (square, or circular for artists, or a symbol for playlists and genres), title, one line of detail,
  optional heart and chevron. Built from an `Album`, `Artist`, `Playlist` or `Genre`; songs reuse `TrackRow`.
- `SkeletonRow` and `RetryRow`: a row whose page has not arrived yet, and a row whose page failed.
- `LetterIndex`: the A to Z strip. Touch or drag to jump; for VoiceOver it is one adjustable control that steps letter by letter.
- `LibraryPreviewData` (DEBUG only): a silent, deterministic library. `--large-library` gives 12 000 songs, 3 000 albums and
  1 200 artists; `--start-tab library` and `--library-segment tracks` open the preview shell on a given screen.
