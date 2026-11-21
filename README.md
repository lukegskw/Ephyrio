# Ephyrio

A native music player for a self-hosted [Jellyfin](https://jellyfin.org) server, for iPhone/iPad, CarPlay, Apple TV and Mac.
Swift 6, SwiftUI, one shared Swift package (`Packages/JellyCore`).

**Status:** the first free App Store release, **1.0**, is in platform review. The owner accepts the implemented iPhone/iPad,
CarPlay, Apple TV and Mac functionality, including Phase 6 downloads/cache/recovery and the latest corrections.
The public identity is **Ephyrio**, bundle **com.gigliodev.ephyrio**, App Store Connect ID **6835109205**.
The old JellyBeat installation is a separate app and remains intact; sign in again in the new app. Downloads stay
inside the installation that created them. The new development profile has been verified for CarPlay Audio and Siri.

The owner reports iOS 1.0 is ready for distribution; macOS 1.0 was rejected under Guideline 4.1(c) because its
subtitle named Jellyfin; the last shared App Store Connect view showed tvOS awaiting review. The owner chose a new
subtitle and localized versions, now recorded in the release source. App Store Connect still needs the metadata
update and Mac resubmission; public release is not confirmed. All three platform builds were reported in TestFlight.
Six app languages, system/manual language selection, support/privacy links, privacy resources and validated Release
archives are prepared. Phase 7 subscriptions and dynamic TV Top Shelf remain deferred. See [the release guide](docs/release/README.md)
and PLAN.md for current evidence and remaining work.

## Start

```bash
brew install xcodegen          # the Xcode project is generated, not committed
xcodegen generate
open Ephyrio.xcodeproj       # schemes: Ephyrio-iOS, Ephyrio-tvOS, Ephyrio-macOS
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

For launch timing on an iPhone, use the `Ephyrio-iOS-Startup` scheme: it runs the same Debug app without attaching
LLDB or injecting diagnostics, and keeps `Library/Caches/startup-trace.log` in the app container. The normal
`Ephyrio-iOS` scheme keeps the debugger. A fresh-install check means deleting the app first; installing over it
does not test that case. The owner confirmed two fresh installs with this scheme; see `PLAN.md` for the measurements.

CarPlay on Xcode 27.2 uses a **physical iPhone connected by USB**. Build/run `Ephyrio-iOS-Startup` on the phone,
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

The `Ephyrio-tvOS` scheme runs remote-driven UI tests on Apple TV 4K (4th generation). Its DEBUG-only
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
