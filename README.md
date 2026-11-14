# JellyBeat

A native music player for a self-hosted [Jellyfin](https://jellyfin.org) server, for iPhone, CarPlay, Apple TV and Mac.
Swift 6, SwiftUI, one shared Swift package (`Packages/JellyCore`).

**Status:** early development. Sign-in, streaming, the playback engine, lock-screen controls and server reporting work.
iOS has four tabs, a persistent mini-player, and Home carousels for listening history, new albums, favorites, artist mixes
and random albums, with a cached snapshot for fast opening. Library browsing, detail screens, Search, Now Playing,
context menus, Settings and the launch animation are implemented and owner-confirmed. CarPlay has a registered scene
and a native Home/Library/Playlists/Search tab bar. CarPlay Home has the same six shelves as the phone's Home (recent music, recently added albums, favorites, your artists, mixes and random albums) with covers
and shared playback. All CarPlay tasks are owner-confirmed, including real-car tests. Search opens its keyboard immediately when permitted. Library albums/playlists open their songs; pagination now adapts to vehicle list limits and has header Previous/Next controls (ADR-025). tvOS now has five native tabs, shelves/paged grids, collection details, remote-controlled Now Playing, native Search and Settings; physical Apple TV checks remain open. Mac P8.1 now supplies the sidebar and persistent player; real Mac content and sign-in follow in P8.2/P8.5. Phases 6/7 are deferred at the owner's request.
See `PLAN.md` ("0.1 Current state") for exactly
where things stand and what to do next.

## Start

```bash
brew install xcodegen          # the Xcode project is generated, not committed
xcodegen generate
open JellyBeat.xcodeproj       # schemes: JellyBeat-iOS, JellyBeat-tvOS, JellyBeat-macOS
swift test --package-path Packages/JellyCore
```

You need Xcode (developed with 27.2) and a Jellyfin server. Sign in with a password or Quick Connect (Jellyfin: user menu,
Quick Connect). Both `http://` and `https://` servers work.

## Where to read

| File | What it is |
|---|---|
| `PLAN.md` | Source of truth: scope, architecture, tasks, progress, current state and traps |
| `CLAUDE.md` | Rules and the verification commands for agents |
| `docs/DECISIONS.md` | Architecture decision records (ADR-001 to ADR-025) |
| `docs/design/` | HTML mockups for every platform and the logo (open `index-green.html`) |

Tests against a real server are opt-in and need you to approve a Quick Connect code; see `PLAN.md` ("Live tests").
No server address, username, password or token is ever stored in the repository.

For launch timing on an iPhone, use the `JellyBeat-iOS-Startup` scheme: it runs the same Debug app without attaching
LLDB or injecting diagnostics, and keeps `Library/Caches/startup-trace.log` in the app container. The normal
`JellyBeat-iOS` scheme keeps the debugger. A fresh-install check means deleting the app first; installing over it
does not test that case. The owner confirmed two fresh installs with this scheme; see `PLAN.md` for the measurements.

CarPlay on Xcode 27.2 uses a **physical iPhone connected by USB**. Build/run `JellyBeat-iOS-Startup` on the phone,
select it in Device Hub, then choose **Device > CarPlay Simulator**. Home uses the signed-in account's cached feed,
refreshes it when stale and starts songs, albums and artist mixes through the same player as the phone.
Library and Playlists use paged lists; Now Playing shares Shuffle/Repeat/Favorite and Up Next with the phone.
Selecting Search opens the native keyboard immediately on **iOS 27+**, with results grouped by type after pressing Search.
Apple permits search templates for audio apps starting at iOS 27; earlier releases direct search to the iPhone (ADR-022).
When the vehicle restricts the keyboard, new text entry is unavailable; existing Search Results remain playable.
The app observes these changes and restores text entry when permitted. Apple also shortens lists automatically while the vehicle imposes restrictions; the number of visible entries varies by vehicle/system. Voice/Siri search is not implemented yet. The virtual iPhone is not supported for CarPlay in this
Xcode version (ADR-016).

The iOS scheme also runs UI tests for navigation and the mini-player using a silent local backend, without a server or
Keychain access. SwiftUI previews for the shell are in `iOS/Features/Shell/`; shared component previews and their usage
are documented in `docs/design/COMPONENTS.md`. The DEBUG-only `--ui-testing-shell` launch argument opens the local shell
fixture (`--empty-queue` starts playback empty; `--home-empty`, `--home-failure` and `--home-stale` exercise Home states).
Release builds always use normal onboarding and authentication. The Home cache design is ADR-009.

The `JellyBeat-tvOS` scheme runs remote-driven UI tests on Apple TV 4K (4th generation). Its DEBUG-only
`--ui-testing-tv` fixture uses local artwork and a silent backend (`--tv-tab home|library|search|nowPlaying|settings`,
`--tv-query Nova`, `--tv-empty-queue`). Release always uses real onboarding/account services. Physical Apple TV
streaming, Siri Remote dictation and Control Center acceptance remain in the owner checklist in `PLAN.md`.

Mac P8.1 uses `NavigationSplitView` and the shared engine for a persistent bottom player (transport, seek, app volume,
read-only queue popover). Normal destinations currently show an empty state; content is P8.2 and login/Settings P8.5.
For a silent local preview, add `--ui-testing-mac` to the Mac scheme's Run Arguments; `--long-title`, `--empty-queue`
and `--minimum-window` cover layout variants. Remove these arguments for normal use. The native Mac UI suite compiles,
but its runner could not enable automation on this machine (Developer mode is disabled); direct UI verification is
recorded in PLAN. The consolidated owner checklist is [docs/OWNER-TEST-CHECKLIST.md](docs/OWNER-TEST-CHECKLIST.md).

Vehicle restrictions, the pagination fix and Apple Music/Spotify comparisons are documented in [docs/CARPLAY-LIMITS.md](docs/CARPLAY-LIMITS.md). Apple TV pairing/install steps are in section 3 of the owner checklist.
