<p align="center">
  <img src="docs/design/logo/ephyrio-mark.svg" width="96" alt="Ephyrio logo" />
</p>

<h1 align="center">Ephyrio</h1>

<p align="center">
  Native <a href="https://jellyfin.org">Jellyfin</a> music player for iPhone, iPad, CarPlay, Mac, Apple TV, and Apple Watch.<br />
  Built with Swift 6, SwiftUI, and <code>@Observable</code> — free, no ads, no tracking.
</p>

## Download

- **macOS (Direct Download — Universal Apple Silicon & Intel, macOS 15+):**
  Signed with Developer ID and notarized by Apple. Grab the latest `.dmg` from **[GitHub Releases](https://github.com/lukegskw/Ephyrio/releases/latest)** or the **[Ephyrio website](https://lukegskw.github.io/Ephyrio/)**.
- **iPhone, iPad, CarPlay, Apple Watch & Apple TV:**
  Download on the **[App Store](https://apps.apple.com/app/id6835109205)**.

## Features

- **Direct play & smart transcoding:** FLAC, ALAC, WAV, MP3, and AAC direct play, with configurable HLS/AAC transcoding per network (Wi-Fi vs. cellular).
- **Home & discovery:** Recently played (deduplicated by album), recently added albums, favorites, top artists, random albums, balanced Artist Mixes, and automatic continuous playback (Autoplay via `InstantMix`).
- **Full library & search:** Browse albums, artists, songs, playlists, genres, and favorites with sparse paging, sorting, an A–Z index, and debounced grouped search.
- **Synced lyrics (iOS, macOS, tvOS):** Fetches lyrics directly from your Jellyfin server (`GET /Audio/{id}/Lyrics`) with zero third-party network calls, line-by-line sync, scroll takeover, tap/click/select-to-seek, plain-text fallback, and offline disk cache.
- **Offline downloads (iOS/iPadOS & CarPlay):** Background `URLSession` transfers with per-account isolation, Wi-Fi-only/cellular toggle, and seamless local playback.
- **CarPlay & Siri:** Native CarPlay tabs (Home, Library with in-list A–Z paging, Playlists, Search) and in-app Siri media intents (`INPlayMediaIntent`).
- **Casting & output routing:** Chromecast audio casting (Wi-Fi/Bonjour only, no Bluetooth prompt) alongside AirPlay on iOS.
- **Apple Watch companion remote:** `WatchConnectivity` remote with Now Playing, Digital Crown volume, Up Next queue, and quick library browsing.
- **Mac workspace:** Native `NavigationSplitView` sidebar, sortable track `Table`, trailing queue/lyrics inspector, expanded player, drag-and-drop into queue/playlists, keyboard shortcuts, and media-key support.
- **Apple TV experience:** Focus-driven shelves, timeline seeking, queue sheet, synced lyrics, and QR links for support/privacy.
- **6 languages:** English, Brazilian Portuguese, Spanish, German, French, and Italian (system default or in-app override).

## Quick start (build from source)

```bash
brew install xcodegen
xcodegen generate
open Ephyrio.xcodeproj
swift test --package-path Packages/JellyCore
```

Simulator builds work with no Apple Developer Team. See [CONTRIBUTING.md](CONTRIBUTING.md) for physical device signing, CarPlay entitlement notes, and test commands.

## Architecture

```text
Packages/JellyCore/   UI-free Swift 6 core (API, auth, models, library, playback, lyrics, downloads)
Shared/               AppEnvironment, theming, onboarding, localization, shared components, Watch wire models
iOS/                  iPhone/iPad app, CarPlay scenes, Siri intents, Chromecast, Watch bridge
macOS/                Native macOS shell, track table, queue/lyrics inspector, commands, drag-and-drop
tvOS/                 Apple TV shell, focus-driven shelves, Now Playing, lyrics, settings
watchOS/              Tier 1 Apple Watch companion remote
Configs/              Optional local signing overrides (Local.xcconfig.example)
scripts/              Build, DMG notarization, localization, notices, and store-material scripts
website/              Static landing, privacy, and support site deployed to GitHub Pages
```

The code is the primary documentation — see [CLAUDE.md](CLAUDE.md) for repository invariants and verification commands, and [docs/RELEASING.md](docs/RELEASING.md) for release automation.

## License & trademarks

Source code is licensed under the **[Mozilla Public License 2.0 (MPL-2.0)](LICENSE)**.

The **Ephyrio** name, bundle identifier (`com.gigliodev.ephyrio`), and jellyfish logo assets are reserved trademarks and may not be used to redistribute modified builds on the App Store or elsewhere. Ephyrio is an independent third-party client and is not affiliated with or endorsed by Jellyfin.
