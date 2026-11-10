# Implementation plan: Jellyfin music player for iOS, CarPlay, tvOS and macOS

> App name: **JellyBeat** (decided 2026-11-10, see ADR-002 in `docs/DECISIONS.md`). Logo files: `docs/design/logo/`.
> This file is the project's source of truth. Every agent **must** read this whole file before starting and update the [Progress](#progress) section before stopping.

---

## 0. Agent handoff protocol (read first)

1. Read this file (especially **0.1 Current state** right below), `CLAUDE.md` and `docs/DECISIONS.md`.
2. Go to [Progress](#progress). Take the **first `[ ]` task** with no open dependency. Mark it `[~] (in progress – <date>)`.
3. Implement **only that task**. Small commits, with the message format `P<phase>.<task>: <description>`, for example `P2.3: playback queue with shuffle`.
4. Before marking it `[x]`, meet the task's **acceptance criteria (AC)** and run:
   - `xcodebuild -scheme JellyBeat-iOS -destination 'platform=iOS Simulator,name=iPhone 17' build test`
   - `xcodebuild -scheme JellyBeat-tvOS -destination 'platform=tvOS Simulator,name=Apple TV 4K (4th generation)' build`
   - `xcodebuild -scheme JellyBeat-macOS -destination 'platform=macOS' build` (once the macOS target exists, P1.1)
   - `swift test --package-path Packages/JellyCore`
   - and, because some code only exists on iOS/tvOS, `cd Packages/JellyCore && xcodebuild -scheme JellyCore -destination 'platform=iOS Simulator,name=iPhone 17' test`
5. Update [Progress](#progress): `[x]`, date and a one-line note. If you made an architecture decision, record it in `docs/DECISIONS.md` as a short ADR (context, decision, consequence).
6. If blocked, mark `[!] BLOCKED: <reason>` and move on to the next independent task.
7. Never change the architecture described in section 2 without recording an ADR.
8. **Tasks that need the human.** Some acceptance criteria can only be met on a real iPhone, a real Apple TV or the owner's Jellyfin server. Finish and verify everything an agent can (tests, simulator), then leave the task as `[~]` with a note that starts with **"Built and verified ...; waiting for the owner's ..."** and gives the exact steps or command for the owner. Only mark `[x]` after the owner reports the result, and write the result in the note. Never mark `[x]` on the strength of tests alone when the AC says otherwise.

---

## 0.1 Current state (written 2026-11-10 for an agent with no prior context)

**What exists.** JellyBeat is a native Jellyfin music player. Today: an XcodeGen project with iOS, tvOS and macOS apps plus a shared Swift package `Packages/JellyCore`. After onboarding (server address, then password or Quick Connect), the iOS app shows a four-tab shell (Home, Search, Library, Downloads), with a mini-player whenever a track is queued (above the iPhone tab bar; at the bottom of content on iPad, whose native tabs are at the top). Home can start a 20-track shuffled mix using the existing random-tracks query; the other tabs have honest placeholders until their own tasks. Account > Sign out remains available. The tvOS app still shows the signed-in placeholder and a DEBUG-only developer player panel; macOS only shows "Hello". ADR-001 theme tokens and shared components with local previews exist (P3.2); there are **no full library screens yet**, no CarPlay (Phase 4), no tvOS/Mac UI beyond onboarding.

**What works end to end** (all verified by the owner on a real Jellyfin 12.4.0 server, and mostly on a real iPhone): server discovery, password and Quick Connect login with the token in the Keychain, streaming (direct play and forced HLS/AAC transcode), the playback engine with a full queue (shuffle, repeat, play next, reorder, remove), audio session and background audio, lock-screen and Control Center info and controls (including the like control), playback reports (the dashboard shows the session; play counts increase), and saving and restoring the queue and position across launches (P2.7).

**Status by phase** (details and evidence are in the [Progress](#progress) table):

| Phase | State |
|---|---|
| 0 Preparation | Done. Open item for the owner: the CarPlay request cited the old bundle ID (see below). |
| 1 Foundation | Done (P1.1 to P1.7). |
| 2 Playback engine | **Done** (P2.1 to P2.7). |
| 3 iOS UI | P3.1 and P3.2 done (tabs, mini-player, theme and shared components). P3.3 is next. P3.10 is the launch animation. |
| 4 CarPlay | Not started. Blocked at P4.7 until Apple approves the entitlement. |
| 5 tvOS UI | Not started. |
| 6 Offline and robustness | Not started. |
| 8 macOS | Not started (the Mac app is a placeholder). |

**What to do next.**
1. Phase 2 is complete. The owner requested **P3.2 before P3.1**: ADR-001 `Theme` tokens and shared components are implemented, with local SwiftUI previews (`docs/design/COMPONENTS.md`), and the iOS shell now uses them and the existing `PlayerEngine`. Next: **P3.3**, Home carousels and their library queries. Search/Library/Downloads are navigable placeholders; full Now Playing and tapping the mini-player to expand it belong to P3.7. The developer panel has moved out of Shared into `tvOS/App/DebugPlayerPanel.swift` until Phase 5 replaces it; it is absent from the iOS app.
2. Library screens need more queries on `JellyCore/Library/LibraryClient.swift` (today: `randomTracks`, `setFavorite`). Add them there, with tests over fixtures in `Tests/JellyCoreTests/Fixtures`.

### Environment
- Xcode 27.2 (Swift 6.4), XcodeGen 2.46 (`brew install xcodegen`), simulators **iPhone 17** and **Apple TV 4K (4th generation)** (names are in `CLAUDE.md`). The repo is a git repo on `main`.
- After a fresh clone, or after adding/removing files or editing `project.yml`: `xcodegen generate`. `JellyBeat.xcodeproj` is generated and git-ignored.
- Bundle ID `com.gigliodev.jellybeat`, Team ID in ADR-005. Dependencies: only `jellyfin-sdk-swift` 3.4.0 (plus its own transitive ones).

### Live tests (need the owner and the owner's server)
Some tests talk to a real server. They are skipped unless an environment variable is set, and they sign in with Quick Connect: the **owner must approve the printed code** in Jellyfin (user menu, Quick Connect) within 2 minutes. An agent cannot run them alone. Never write the server URL, a username or a token into a file, a commit or the PLAN.

| Command (from the repo root) | What it proves |
|---|---|
| `JELLYBEAT_LIVE_URL=http://host:8096 swift test --package-path Packages/JellyCore --filter quickConnectAgainstRealServer` | discovery, Quick Connect, sign-out |
| `... --filter playsRealTracksFromTheServer` | real streaming through the engine (plays through the Mac speakers: direct play, next, and a forced 128 kbps transcode) |
| `... --filter streamAuthMethods` | which ways of sending the token the server accepts (diagnostic) |
| `... --filter serverRegistersPlaybackReports` | the server shows the session playing, paused (with position) and stopped |
| `JELLYBEAT_LIVE_URL=... JELLYBEAT_LIVE_COUNT_PLAYS=1 ... --filter serverCountsACompletedPlay` | the play count goes 0 to 1 for a never-played track, then the track is marked unplayed again. It changes data, hence the second switch |

The first live run on a Mac also triggers the macOS "Local Network" permission prompt for the Terminal (errors with `-1009` until it is accepted).

### Open verifications (waiting for the owner, none blocks new work)
- **P2.4:** on a physical iPhone, the silent switch, unplugging headphones / Bluetooth (must pause, never resume alone) and a call or Siri (must pause, resume if the system allows). Lock-screen playback itself was confirmed.
- Never verified anywhere: Opus/WebM sources (they are transcoded to AAC by design), multi-hour sessions, a real Apple TV, the like control on CarPlay/Watch.
- Not checked: trademark registries for the name, other App Store regions, domain, Jellyfin's brand guidelines (ADR-006).

### Working agreements that cost real bugs to learn
- **Prove tests can fail.** After writing tests, break the code on purpose (a "mutation") and confirm a test goes red, then restore. Several tests that passed first time were vacuous or covered by redundant guards; look at the values when a test fails instead of loosening it. Never weaken an assertion to get green.
- **Be honest in the Progress notes.** Say what was *not* verified. Correct a note if it turns out wrong (one claimed 4/4 stable runs and it was 3/4).
- **Swift 6 and Apple callbacks.** Closures given to Apple APIs that call back on their own queue must be `@Sendable` (see `CLAUDE.md`); otherwise the app crashes off the main thread. This crashed the app once on a real device. `#expect` cannot contain mutating calls or a nested `#require`.
- **Test timing.** No fixed sleeps for results that arrive asynchronously: poll (`eventually` / `waitUntil` helpers in the tests). Observer-style services (`NowPlayingService`, `RemoteCommandService`, `PlaybackReporter`, `PlaybackStatePersister`) stop working when released: keep a reference. Tests run in parallel: `MockURLProtocol` handlers are keyed by host, so give every test its own host.
- **`project.yml` gotchas.** Do not add `package: JellyCore` to the unit-test target (the SDK is then linked dynamically and fails on NIO symbols). The three schemes are declared explicitly so they are shared files. The macOS target excludes `Onboarding` and `RootView.swift` until P8. The developer panel lives only under tvOS. The iOS scheme runs hosted unit tests and the `JellyBeatUITests-iOS` UI tests (local fixtures, no server).
- **Jellyfin 12.4.0 quirks (found live).** `/Audio/{id}/universal` answers 401 to `api_key`; use `ApiKey` (the `Authorization` header also works, `X-Emby-Token` does not). HLS transcoding works with the same query token. Dates carry 7 fractional digits (use `JellyfinJSON.decoder()`). Start and progress reports both use `PlaybackStateInfo`. The token is in stream URLs: never log them (`StreamURLBuilder.redacted`).
- **Order matters at launch.** The persister must start only after the restore attempt (see ADR-008), and sign-out must stop the player, flush the reporter and the persister, and only then sign out (the logout invalidates the token).

### Known gaps and debts (not tasks yet)
- tvOS: typing the server address with the remote is slow the first time. The last server is remembered; options still open are syncing only the address through iCloud key-value storage (needs a capability and an ADR) and LAN discovery (the SDK has `discoverServers`; UDP broadcast may need the multicast entitlement).
- App icons exist for iOS and macOS; the tvOS layered icon does not. Launch animation is P3.10.
- Failed playback reports are dropped (retry with backoff is P6.4). A 401 on later calls is only surfaced as an error (token expiry handling is P4.6). User-facing error texts are English constants (localization is P6.5).
- The CarPlay entitlement was requested citing the **old bundle ID** `com.gigliodev.biolume`; the owner must tell Apple about `com.gigliodev.jellybeat` (ADR-005, ADR-006).
- `NSAllowsArbitraryLoads` is on so http and https both work (ADR-007); the App Store needs a written justification before any submission.
- macOS: the engine runs without an audio session; Mac output-device handling and the whole Mac UI are Phase 8.
- Only a dark appearance is designed (ADR-001). A shuffled queue that wraps with repeat-all replays the same shuffled order.
- One unexplained macOS test failure (1 of 4 runs, right after heavy simulator use, log not kept) is recorded under P2.5; many dozens of runs since (normal, under CPU load and on the iOS simulator) were clean. If it recurs, keep the log (`swift test ... 2>&1 | tee`).

### Map of the code
- `Packages/JellyCore/Sources/JellyCore/`
  - `API/`: `ServerDiscovery` (validate address, probe `/System/Info/Public`), `ModelMapping` (SDK `BaseItemDto` to own models), `JellyfinJSON`, `URLEncoding`, `JellyfinSDK` (the only place that re-exports the SDK).
  - `Auth/`: `AuthService` (password and Quick Connect login, session in Keychain, sign-out), `SecretStore` + `KeychainSecretStore`, `ClientInfo` + `DeviceIdentity` (auth header, stable device id), `OnboardingModel` (UI-free flow logic), `ServerAddressStore`.
  - `Library/`: `LibraryClient`, `ArtworkLoader`, `ImageURLBuilder`, `AuthenticatedRequester` (shared auth header and error mapping).
  - `Models/`: `Track`, `Album`, `Artist`, `Playlist`, `Genre`, `EntityRef`, `ImageRef`.
  - `Playback/`: `PlayerEngine` (the one player; observable state and queue operations), `PlaybackQueue` (order, shuffle, repeat, as a plain value), `PlaybackBackend` + `AVQueuePlayerBackend` (audio), `AudioSessionController` + `AVAudioSessionController` (iOS/tvOS), `StreamURLBuilder` + `StreamQuality` + `NetworkMonitor`, `NowPlayingService`, `RemoteCommandService`, `PlaybackReporter` + `PlaybackReportClient` (what the server is told), `PlaybackStatePersister` + `PlaybackStateStore` (save/restore).
- `Shared/` (compiled into iOS and tvOS; services, theme and components also into macOS): `AppEnvironment` (the single instance of every service; wiring lives here, including a per-account artwork store), `RootView`, `Onboarding/OnboardingView`, `NowPlayingArtwork` (system artwork), `Theme`, `Components/` (`ArtworkView`, `ArtworkImageStore`, `TrackRow`, `AlbumCard`, `ArtistCircle`, `SectionCarousel`, DEBUG-only local preview data/gallery). Platform image decoding/wrapping stays here, outside JellyCore.
- `iOS/Features/Shell/`: `AppShell` (four independent navigation stacks and initial mix action), `MiniPlayer` (same engine, artwork, play/pause, next, progress), `ShellPreview` (DEBUG-only silent local fixture for previews/UI tests). `tvOS/App/DebugPlayerPanel` remains temporary until Phase 5.
- Tests: `Packages/JellyCore/Tests/JellyCoreTests` (fakes: `FakeBackend`, `FakeSession`, `FakePublisher`, `MockURLProtocol`, `InMemorySecretStore`; fixtures in `Fixtures/`; real-audio tests in `RealPlaybackTests`; live tests in `*LiveTests`/`StreamAuthDiagnosticTests`), `iOSTests` (hosted inside the app: real Keychain, real audio session, file protection, artwork), `iOSUITests` (real SwiftUI navigation/transport over a silent fixture backend; screenshots attached to the test result).

---

## 1. Goal and scope

A **native** music app for a self-hosted Jellyfin server, with the experience of the big streaming apps (home with recommendations, library, search, queue, mini-player and a "Now Playing" screen). It runs on:

| Platform | Technology | Notes |
|---|---|---|
| iPhone/iPad | SwiftUI | Main app |
| CarPlay | `CarPlay` framework (templates) | Scene inside the iOS app, no separate target |
| Apple TV | SwiftUI for tvOS | Separate target, shared code |
| Mac | SwiftUI for macOS (native, not Catalyst) | Separate target, shared code. Sidebar + track tables + bottom player bar |

**Original design.** The app follows general streaming-app UX patterns but has its own visual identity. It does not copy Spotify's look, icons or branding. The chosen direction (all platforms) is the subtle green theme "Verdão" (graphite surfaces, green accent, gold for favorites), recorded in ADR-001 in `docs/DECISIONS.md`. Reference mockups: `docs/design/index-green.html` (open `ios-green.html`, `carplay-green.html`, `tvos-green.html`, `macos-green.html`). CarPlay chrome is system-controlled and is not themed.

### Out of scope for the MVP
Collaborative playlist editing, synced lyrics, Chromecast, watchOS. These go to the backlog (Phase 7). macOS is **in scope** (Phase 8).

---

## 2. Architecture

### 2.1 Stack
- **Swift 6** (strict concurrency), **SwiftUI**, `@Observable` (Observation).
- Minimums: **iOS 18 / tvOS 18 / macOS 15**. `JellyCore` declares all three platforms in `Package.swift`.
- **SDK:** [`jellyfin-sdk-swift`](https://github.com/jellyfin/jellyfin-sdk-swift) via SPM. It is generated from the server's OpenAPI spec. If an endpoint is missing, write a thin wrapper in `JellyCore/API`.
- **Audio:** `AVQueuePlayer`, `AVAudioSession` (`.playback`), `MPNowPlayingInfoCenter`, `MPRemoteCommandCenter`.
- **Persistence:** SwiftData for the library cache and downloads. Keychain for the token.
- **Images:** `AsyncImage` with a custom cache (`URLCache` with a large disk allowance), or Nuke if recorded in an ADR.
- **No dependencies** besides the Jellyfin SDK without an ADR.

### 2.2 Repository structure
Directories marked *(planned)* do not exist yet.
```
jellyfin-music-app/
├── PLAN.md                     ← this file
├── CLAUDE.md                   ← rules for agents
├── README.md                   ← quick start
├── project.yml                 ← XcodeGen spec (ADR-003); JellyBeat.xcodeproj is generated and git-ignored
├── docs/DECISIONS.md           ← ADRs
├── docs/design/                ← HTML design mockups (iOS, CarPlay, tvOS, macOS) and logo/
├── Packages/
│   └── JellyCore/              ← Swift Package, 100% shared and UI-free (iOS 18, tvOS 18, macOS 15)
│       ├── Sources/JellyCore/
│       │   ├── API/            ← server discovery, SDK to model mapping, JSON/URL helpers
│       │   ├── Auth/           ← login, Quick Connect, Keychain, onboarding logic
│       │   ├── Models/         ← Track, Album, Artist, Playlist, Genre (own structs)
│       │   ├── Library/        ← LibraryClient, artwork (SwiftData cache and LibraryRepository: planned, P6.3)
│       │   ├── Playback/       ← PlayerEngine, Queue, NowPlaying, RemoteCommands, Reporting, state persistence
│       │   ├── Downloads/      ← DownloadManager (planned, P6.1)
│       │   └── Util/           ← (planned)
│       └── Tests/JellyCoreTests/  (+ Fixtures/)
├── Shared/                     ← app wiring, RootView, Onboarding/, Theme and Components/
├── iOS/                        ← iOS app: App/, Features/Shell/, Assets.xcassets, Info.plist (CarPlay/: planned)
├── iOSTests/                   ← unit tests hosted inside the iOS app
├── iOSUITests/                 ← navigation and mini-player UI tests over local, silent fixtures
├── tvOS/                       ← tvOS app: App/, Assets.xcassets, Info.plist (Features/: planned)
└── macOS/                      ← macOS app: App/ (HelloView placeholder, entitlements), Info.plist (Features/: planned)
```

### 2.3 Layering rules
- `JellyCore` **does not import** SwiftUI, UIKit, AppKit or CarPlay. It exposes `@Observable` types and `async` APIs.
- The iOS UI, CarPlay, tvOS and macOS consume **the same** `PlayerEngine` and the same `LibraryRepository`.
- Platform-specific code in `JellyCore` (e.g. `AVAudioSession`, which does not exist on macOS) must be wrapped in `#if os(iOS) || os(tvOS)`; the package must build for all three platforms.
- `PlayerEngine` is a per-process singleton (`AppEnvironment.shared.player`), because CarPlay and the phone scene run in the same process and must share the same queue.

### 2.4 Main Jellyfin endpoints
| Use | Endpoint |
|---|---|
| Public server info | `GET /System/Info/Public` |
| Login | `POST /Users/AuthenticateByName` |
| Quick Connect (tvOS) | `POST /QuickConnect/Initiate`, `GET /QuickConnect/Connect`, `POST /Users/AuthenticateWithQuickConnect` |
| Items (albums, artists, tracks, playlists) | `GET /Items?IncludeItemTypes=MusicAlbum|Audio|Playlist&Recursive=true&...` |
| Artists | `GET /Artists/AlbumArtists` |
| Recent | `GET /Items/Latest?IncludeItemTypes=Audio` |
| Mix/radio | `GET /Items/{id}/InstantMix` |
| Search | `GET /Items?searchTerm=...` (or `/Search/Hints`) |
| Favorites | `POST/DELETE /UserFavoriteItems/{id}` |
| Stream | `GET /Audio/{id}/universal?UserId=&DeviceId=&Container=mp3,aac,m4a,flac,alac,opus,webm&TranscodingContainer=ts&TranscodingProtocol=hls&AudioCodec=aac&MaxStreamingBitrate=&api_key=` |
| Images | `GET /Items/{id}/Images/Primary?fillWidth=&quality=` |
| Playback reporting | `POST /Sessions/Playing`, `/Sessions/Playing/Progress`, `/Sessions/Playing/Stopped` |
| Playlists | `POST /Playlists`, `POST/DELETE /Playlists/{id}/Items` |

Authentication via the header `Authorization: MediaBrowser Client="JellyBeat", Device="<model>", DeviceId="<persisted uuid>", Version="<version>", Token="<token>"`.

---

## 3. Phases and tasks

Each task has an **ID**, **dependencies** and **acceptance criteria (AC)**.

### Phase 0: Preparation (requires the human)
- **P0.1** Active paid Apple Developer account. *AC:* Team ID recorded in `docs/DECISIONS.md`.
- **P0.2** Request the **CarPlay Audio** entitlement (`com.apple.developer.carplay-audio`) at developer.apple.com/contact/carplay. *AC:* request submitted. Approval can take days or weeks, so continue with the other phases using the CarPlay simulator.
- **P0.3** Define the app name, bundle ID (e.g. `com.<yours>.jellybeat`) and a provisional icon. *Done:* name JellyBeat, provisional icon in `docs/design/logo/`, bundle ID `com.gigliodev.jellybeat`.
- **P0.4** A reachable test Jellyfin server (URL, test user). Credentials **must not** go in the repo. Use `.env.local` or the simulator's Keychain.

### Phase 1: Foundation
- **P1.1** Create the Xcode project with targets `JellyBeat-iOS`, `JellyBeat-tvOS` and `JellyBeat-macOS`, plus the local package `Packages/JellyCore`. Swift 6, strict concurrency. *AC:* the three targets compile and show "Hello". (macOS needs App Sandbox with `com.apple.security.network.client`.)
- **P1.2** Add `jellyfin-sdk-swift` to JellyCore. *AC:* `swift build` passes.
- **P1.3** `ServerDiscovery`: validate the URL, normalize http/https and call `/System/Info/Public`. *AC:* unit test with a mock `URLProtocol`.
- **P1.4** `AuthService`: username/password login, token persistence in the Keychain, stable `DeviceId`, logout. *AC:* unit tests; the token survives a relaunch.
- **P1.5** Quick Connect. *AC:* flow tested against a real server (document in the notes).
- **P1.6** Domain models (`Track`, `Album`, `Artist`, `Playlist`, `Genre`) and mappers from `BaseItemDto`. *AC:* tests with JSON fixtures in `Tests/Fixtures`.
- **P1.7** iOS and tvOS onboarding screens: server → login (tvOS prioritizes Quick Connect). *AC:* working login on both simulators. (macOS onboarding is P8.5.) *Before this task:* real Jellyfin servers are often plain `http://` on the LAN, which iOS/tvOS App Transport Security blocks by default, and iOS needs `NSLocalNetworkUsageDescription` for LAN access. Decide the ATS exception (for example `NSAllowsArbitraryLoads` vs `NSAllowsLocalNetworking`) in an ADR and add the Info.plist keys in `project.yml`.

### Phase 2: Playback engine (core; depends on P1.4 and P1.6)
- **P2.1** `StreamURLBuilder` (universal endpoint, configurable bitrate, Wi-Fi vs cellular). *AC:* URL tests.
- **P2.2** `PlayerEngine` with `AVQueuePlayer`: play, pause, seek, next, previous, preloading the next track (best-effort gapless). `@Observable` state with `currentTrack`, `isPlaying`, `elapsed`, `duration` and `queue`. *AC:* plays a real track in the simulator.
- **P2.3** `PlaybackQueue`: play from an index, play next, add to end, remove, reorder, shuffle (preserving the original order) and repeat off/all/one. *AC:* unit tests covering every operation.
- **P2.4** `AVAudioSession` + Background Modes (audio). Handle interruptions (phone call) and route changes (headphones unplugged → pause). On macOS there is no `AVAudioSession`: handle default-output-device changes instead. *AC:* audio keeps playing with the screen locked (iOS) and with a closed window (macOS).
- **P2.5** `NowPlayingService` (`MPNowPlayingInfoCenter` with artwork) + `RemoteCommandService` (play/pause/next/prev/seek/like). *AC:* lock screen and Control Center controls work; on macOS, keyboard media keys work.
- **P2.6** `PlaybackReporter`: `/Sessions/Playing`, Progress every 10 s and on pause/seek, Stopped. *AC:* the track shows as "playing" in the Jellyfin dashboard and the play count increments.
- **P2.7** Persist and restore the queue and position between launches. *AC:* killing and reopening the app restores the queue (paused).

### Phase 3: iOS UI (depends on P2.2)
- **P3.1** Shell: `TabView` with Home, Search, Library and Downloads, plus a persistent **mini-player** above the tab bar. *AC:* working navigation.
- **P3.2** Shared components in `Shared/`: `ArtworkView` (with cache), `TrackRow`, `AlbumCard`, `ArtistCircle`, `SectionCarousel`, plus the theme tokens from ADR-001 (`Theme`/color assets). *AC:* SwiftUI previews for each one, using the ADR-001 tokens.
- **P3.3** **Home**: carousels for recently played, recently added, favorites, mixes (InstantMix from frequent artists) and random albums. *AC:* loads in under 1 s with a warm cache.
- **P3.4** **Library**: segments for Playlists, Artists, Albums, Tracks, Genres and Favorites. Infinite pagination, sorting and an A–Z index. *AC:* a library with more than 10k tracks scrolls without hitching.
- **P3.5** Detail screens: Album (header with the cover's dominant color), Artist (top tracks, albums, "artist radio") and Playlist. *AC:* play, shuffle and add to queue work.
- **P3.6** **Search**: 300 ms debounce, results grouped by type and recent searches. *AC:* working.
- **P3.7** Full-screen **Now Playing**: large artwork, scrubber, controls, shuffle/repeat, favorite, AirPlay (`AVRoutePickerView`) and an editable queue with drag-to-reorder. *AC:* all actions are reflected in the `PlayerEngine`.
- **P3.8** Context menus (long press): play next, add to queue, go to album/artist, add to playlist, favorite and download.
- **P3.9** Settings: server, account, quality (Wi-Fi/cellular), clear cache, logout.
- **P3.10** Launch animation shared by iOS, tvOS and macOS (`Shared/`): the JellyBeat jellyfish drifts in, the bell pulses and the tentacles glow, then it hands off to the app. The system launch screen is static, so it shows the first animation frame (graphite background + jellyfish) and the SwiftUI animation continues seamlessly. Plain SwiftUI, no third-party animation library. Respect Reduce Motion (static logo, short fade). Max ~1.5 s, skippable, and not shown again when the app returns from background. Not applicable to CarPlay (system templates). *AC:* plays on a cold start on all three platforms; no visible jump between launch screen and animation; Reduce Motion honored.

### Phase 4: CarPlay (depends on P2.5; the simulator works before the entitlement is approved)
- **P4.1** Add the entitlement and the `UIApplicationSceneManifest` with `CPTemplateApplicationSceneSessionRoleApplication` → `CarPlaySceneDelegate`. *AC:* the app shows up in the CarPlay Simulator (I/O → External Displays → CarPlay).
- **P4.2** `CPTabBarTemplate` with the tabs Home, Library, Playlists and Search (or Downloads). Respect `CPTabBarTemplate.maximumTabCount`.
- **P4.3** Home: `CPListTemplate` with sections (recent, mixes, favorites), using `CPListImageRowItem` for cover carousels.
- **P4.4** Library: Artists → Albums → Tracks, with pagination respecting `CPListTemplate.maximumItemCount` and `maximumSectionCount`. Load artwork asynchronously and update the item.
- **P4.5** `CPNowPlayingTemplate.shared` with custom buttons (shuffle, repeat, favorite) and "Up Next" bound to the queue. *AC:* opens automatically on play.
- **P4.6** Resilience: network state changes, cold start straight from CarPlay (without the phone scene) and an expired token. *AC:* a cold start from CarPlay plays music without opening the iPhone.
- **P4.7** Test in a real car or CarPlay head unit (requires the approved entitlement, P0.2).

### Phase 5: tvOS (depends on P2.2 and P3.2)
- **P5.1** Shell with a top `TabView`: Home, Library, Search, Now Playing, Settings.
- **P5.2** Grids and carousels adapted to the **focus engine** (`.focusable`, `.buttonStyle(.card)`), with large artwork.
- **P5.3** Full-screen Now Playing with a blurred cover background, Siri Remote controls (play/pause, swipe to seek) and the queue.
- **P5.4** `MPNowPlayingInfoCenter` integration for the tvOS Control Center.
- **P5.5** (Optional) Top Shelf extension with recent items.
- **P5.6** Search with the tvOS keyboard and dictation.

### Phase 6: Offline and robustness
- **P6.1** `DownloadManager` with a background `URLSession`: download a track, album or playlist, with progress and cancellation. iOS only.
- **P6.2** `PlayerEngine` prefers the local file when it exists. The Downloads tab and CarPlay use offline content when there is no network.
- **P6.3** SwiftData library cache with incremental sync (`MinDateLastSaved`) to open instantly.
- **P6.4** Standardized error handling (banner/toast) and retry with backoff.
- **P6.5** Accessibility: Dynamic Type, VoiceOver labels and contrast.

### Phase 7: Backlog
Lyrics (`/Audio/{id}/Lyrics`), crossfade, equalizer, iOS widgets, Live Activity, Siri/App Intents ("play <artist> on JellyBeat"), multi-server, TestFlight distribution, Mac App Store distribution.

### Phase 8: macOS (depends on P2.2, P2.5 and P3.2; P8.5 also depends on P1.4)
- **P8.1** Shell: `NavigationSplitView` with a sidebar (Home, Search, Library: Albums/Artists/Tracks/Genres/Favorites, Playlists) and a persistent **bottom player bar** (artwork, title, transport, scrubber, volume, queue toggle). *AC:* navigation works; the window resizes down to a minimum size without layout breakage.
- **P8.2** Home, Library and detail screens reusing `Shared/` components: album/artist grids and a sortable `Table` for tracks (Title, Artist, Album, Time, Favorite). *AC:* 10k+ tracks scroll smoothly; column sorting works.
- **P8.3** Queue inspector (trailing sidebar, toggled from the player bar) with drag-to-reorder, plus an expanded Now Playing view. *AC:* all actions are reflected in the `PlayerEngine`.
- **P8.4** Mac integration: keyboard shortcuts (Space = play/pause, ⌘→/⌘← = next/previous, ⌘F = search), `Commands` menu items, media keys and Control Center via `RemoteCommandService`/`NowPlayingService`, optional `MenuBarExtra` mini player. *AC:* media keys and menu commands work with the window in the background.
- **P8.5** Onboarding and a `Settings` scene (server, account, quality, clear cache, logout), Keychain token. *AC:* login works; settings open with ⌘,.
- **P8.6** Polish: context menus (right click), drag and drop of tracks into the queue/playlists, window state restoration, VoiceOver and keyboard navigation. *AC:* every action is reachable by keyboard.

---

## 4. Known risks

| Risk | Mitigation |
|---|---|
| CarPlay entitlement is slow or denied | Develop in the CarPlay Simulator. For personal use, the entitlement must be in the device's provisioning profile. |
| Formats (FLAC/Opus) not natively supported by AVPlayer in every context | Universal endpoint with fallback to HLS/AAC transcoding. |
| True gapless playback with AVQueuePlayer is imperfect | MVP is best effort. AVAudioEngine goes to the backlog, with an ADR. |
| Large libraries | Server-side pagination (`StartIndex`/`Limit`) + SwiftData cache. |
| CarPlay template limits | Always query `maximumItemCount` and `maximumSectionCount` at runtime. |
| Without a paid account, sideloaded apps expire in 7 days | Paid account (P0.1). |
| `AVAudioSession` and other iOS-only APIs break the macOS build | Wrap in `#if os(iOS) || os(tvOS)`; build the package for macOS during verification. |

---

## Progress

Legend: `[ ]` to do · `[~]` in progress (a `[~]` whose note says "waiting for the owner" is finished on the agent side; only a human verification is open, see 0 step 8) · `[x]` done · `[!]` blocked

| ID | Status | Date | Notes |
|---|---|---|---|
| P0.1 | [x] | 2026-11-10 | Team ID `Q2U989KS97` recorded in ADR-005 and `project.yml`. |
| P0.2 | [x] | 2026-11-10 | CarPlay Audio entitlement requested; awaiting Apple approval (ADR-005). P4.7 stays blocked until approved. |
| P0.3 | [x] | 2026-11-10 | Name = JellyBeat (ADR-002), provisional logo in docs/design/logo, bundle ID `com.gigliodev.jellybeat`. |
| P0.4 | [x] | 2026-11-10 | The owner's own Jellyfin server (Jellyfin 12.4.0) is the test server; it is reached through the `JELLYBEAT_LIVE_URL` environment variable in the live tests (see 0.1) and signed in with Quick Connect, so no username or password exists anywhere. Nothing about it is stored in the repo. |
| P1.1 | [x] | 2026-11-10 | XcodeGen project (ADR-003) with JellyBeat-iOS/tvOS/macOS + local JellyCore package, Swift 6 strict concurrency, bundle `com.gigliodev.jellybeat`. swift test, iOS build+test, tvOS build and macOS build pass. "Hello" confirmed on the iOS simulator; tvOS/macOS verified by build only. App icons added for iOS and macOS (tvOS layered icon still pending); no theme yet (P3.2). |
| P1.2 | [x] | 2026-11-10 | `jellyfin-sdk-swift` 3.4.0 (product `JellyfinAPI`) added to JellyCore; re-exported only through `JellyCore/API/JellyfinSDK.swift`. Brings transitive deps `Get` and `swift-nio-transport-services` (+ swift-nio). `swift build/test`, iOS build+test, tvOS and macOS builds pass. Gotcha: do not add `package: JellyCore` to the test target in `project.yml`; with two dependents Xcode builds the SDK dynamically and the link fails on NIO symbols. |
| P1.3 | [x] | 2026-11-10 | `JellyCore/API/ServerDiscovery.swift`: `candidateURLs(for:)` (trim, https before http when no scheme, lowercase host, strip credentials/query/fragment/trailing slashes, keep sub-path) and `discover(_:)` (GET `/System/Info/Public`, https→http fallback, errors `invalidURL`/`unreachable`/`httpStatus`/`notJellyfin`; an answered error beats unreachable). 12 tests with a host-keyed `MockURLProtocol`. All verification commands pass. |
| P1.4 | [x] | 2026-11-10 | `JellyCore/Auth`: `SecretStore` (`KeychainSecretStore`, AfterFirstUnlockThisDeviceOnly on iOS/tvOS so a CarPlay cold start works while locked), `ClientInfo` (MediaBrowser header, quotes/control chars stripped) + `DeviceIdentity` (stable uuid in the Keychain, survives sign-out), `@MainActor @Observable AuthService` (`signIn(to:username:password:)` via `POST /Users/AuthenticateByName`, `signOut()` best-effort `POST /Sessions/Logout`, restores the session on init, corrupt stored session = signed out). Only the token session is stored, never the password. Token-survives-relaunch is proven by a second `AuthService` over the same store plus real Keychain round trips (macOS in the package, iOS in the hosted test); not by killing a real process. Implemented with plain URLSession (like P1.3) rather than the SDK, to keep it testable with `URLProtocol`. 29 package tests (28 on iOS sim; the Keychain one is macOS-only because unhosted iOS bundles get -34018), 2 hosted iOS tests; tvOS/macOS builds pass. Expired-token handling (401 on later calls) is P4.6. |
| P1.5 | [x] | 2026-11-10 | **Live test passed (owner, 2026-11-10)** against a real server reporting Jellyfin 12.4.0 over plain http on the LAN: discovery, Quick Connect code, approval from another client, sign-in as the user and sign-out all worked (~37 s). Server address deliberately not recorded here. `AuthService` gained Quick Connect: `isQuickConnectEnabled(on:)` (`GET /QuickConnect/Enabled`, 404 = no), `startQuickConnect(on:)` (`POST /QuickConnect/Initiate`, returns a `QuickConnectChallenge` whose `code` the UI shows; the secret never leaves the app), `completeQuickConnect(_:pollInterval:timeout:)` (polls `GET /QuickConnect/Connect?secret=`, then `POST /Users/AuthenticateWithQuickConnect`; default 3 s / 5 min; cancel the Task to stop; tolerates 2 failed polls in a row, gives up on the 3rd; 404/401 or timeout = `quickConnectExpired`). Cancellation of an in-flight request now surfaces as `CancellationError`. 14 simulated tests pass (43 in the package, stable over 8 runs). **Live test (owner):** `JELLYBEAT_LIVE_URL=https://your-server swift test --package-path Packages/JellyCore --filter quickConnectAgainstRealServer`; it prints a code, approve it in Jellyfin (user menu > Quick Connect) within 2 minutes; it then signs in and signs out. Without the env var the test is skipped, and no URL is committed. Still unverified: the exact status Initiate returns when Quick Connect is off (we call `/Enabled` first, and also map 401 to disabled). Also confirmed live: `ServerDiscovery` (P1.3) finds the server and parses its public info. Remember: the macOS command-line test has no App Transport Security; iOS/tvOS apps still need the ATS decision noted in P1.7. |
| P1.6 | [x] | 2026-11-10 | Own models in `JellyCore/Models` (no SDK import): `Track`, `Album`, `Artist`, `Playlist`, `Genre` plus `EntityRef` and `ImageRef` (item id + image tag + blurhash; the URL is built later with the server address). All `Codable, Hashable, Sendable, Identifiable`. Mappers in `JellyCore/API/ModelMapping.swift` are failable inits from `BaseItemDto`: nil for the wrong `Type` or a missing/empty id or name, and `[BaseItemDto].tracks/.albums/.artists/.playlists/.genres` filter a mixed response. Rules: ticks (100 ns) to seconds; track artwork falls back to the album's; year falls back to `PremiereDate` in UTC; display artist is performers, else album artist, else "Unknown Artist" (`Fallback`, localize in P6.5). 15 tests over hand-written fictional fixtures in `Tests/JellyCoreTests/Fixtures` (decoded with a custom date strategy because the SDK's is internal); a deliberate bug in the tick conversion made them fail, so they are not vacuous. Package: 58 tests on macOS, 57 on iOS sim; iOS/tvOS/macOS builds pass. Not done on purpose: public memberwise inits for previews/sample data (add in P3.2 when needed); fixtures are not real server captures, so unusual real-world fields may still surface in P3.x. |
| P1.7 | [x] | 2026-11-10 | **Owner tested on the iOS and tvOS simulators against a real server (2026-11-10): server step, http notice, password login, Quick Connect code and sign-in all worked on both.** Follow-ups from that test: iOS got a "Copy code" button (clipboard entry expires after 5 min; only the displayed code is copied, never the secret); on tvOS the server address cannot be pasted (Apple TV apps have no pasteboard), see the P1.7 follow-ups below. Flow logic is `JellyCore/Auth/OnboardingModel.swift` (UI-free, `@Observable`: server step with discovery, then password or Quick Connect login; typed `OnboardingError` with English messages to localize in P6.5; cancel/retry/change-server handled). 14 tests (71 in the package, stable over 5 runs). SwiftUI in `Shared/Onboarding` (iOS + tvOS only; macOS excluded until P8.5): `ServerStep`, `LoginStep` (tvOS opens on Quick Connect when the server offers it, iOS on the password form), a notice when the address is plain http. `Shared/AppEnvironment.swift` holds the single `AuthService` per process; `Shared/RootView.swift` shows onboarding or a signed-in placeholder (tab shell is P3.1). ADR-007: `NSAllowsArbitraryLoads` on all three targets + `NSLocalNetworkUsageDescription` on iOS/tvOS, so http and https both work (checked in the built Info.plists). Uses an accent color asset (#2bb673) and a temporary ink color until the theme tokens (P3.2). Verified: package tests on macOS and iOS sim, iOS build+test, tvOS and macOS builds, and the first screen rendered on the iPhone 17 and Apple TV 4K simulators. **Follow-up done (2026-11-10): remember the last server.** `ServerAddressStore` (`UserDefaultsServerAddressStore`; only the normalized address, never the token) is saved when discovery succeeds and prefills the address field next time, so re-login after a sign-out on tvOS needs no typing; kept after sign-out; a failed connection does not overwrite it. 5 tests; verified on the iPhone simulator (field prefilled, Continue enabled). The first-ever setup on tvOS still needs typing: iCloud sync of the address and LAN discovery stay open. **Not verified:** the copy button was only built, not seen on screen; the tvOS Siri Remote focus order (the simulator was used); a real Apple TV/iPhone. **Follow-ups (not in this task):** tvOS typing of the server address is painful: options are remembering the last server locally, syncing the server address (not the token) between devices through iCloud key-value storage (needs a capability and an ADR), or LAN discovery with the SDK's `discoverServers` (UDP broadcast, may need the multicast entitlement). |
| P2.1 | [x] | 2026-11-10 | `JellyCore/Playback`: `StreamURLBuilder` (`url(forTrack:quality:)`, universal endpoint with `UserId`, `DeviceId`, `Container`, HLS/AAC fallback via `TranscodingContainer=ts`, `TranscodingProtocol=hls`, `AudioCodec=aac`, optional `MaxStreamingBitrate` in bit/s, `api_key`; renamed `ApiKey` in P2.2 after a live test), `StreamQuality` (original, 320/256/192/128/96 kbps), `NetworkKind` (wifi/cellular), `StreamingSettings` (Codable; defaults original on Wi-Fi, 192 kbps on cellular; `quality(for:)`). Query values are percent-encoded by hand because `URLQueryItem` leaves `+` and `&` alone and would corrupt a token that contains them; a `/` in a track id cannot add path segments; sub-path servers (`/jellyfin`) and ports work. `StreamURLBuilder.redacted(_:)` hides the token: **never log stream URLs, the token is in the query**. **Deviation from the plan's URL sample:** `Container` omits `opus` and `webm` (AVPlayer support is unreliable; the server transcodes them to AAC); revisit with a real-device test in P2.2. 15 new tests (86 in the package; 85 on the iOS sim because the Keychain test is macOS-only); a deliberate encoding bug made them fail. Not in this task: detecting Wi-Fi vs cellular (needs `NWPathMonitor`, belongs with the player in P2.2) and actually playing a URL (P2.2). |
| P2.2 | [x] | 2026-11-10 | **Live test passed (owner, 2026-11-10, Jellyfin 12.4.0): real tracks played through the engine, audibly: a flac track played past 2 s, `next()` moved to an mp3 track and played, and a forced 128 kbps HLS/AAC transcode of the flac track also played (cellular path).** Details below. `JellyCore/Playback`: `PlayerEngine` (`@MainActor @Observable`: `queue`, `currentIndex`/`currentTrack`, `isPlaying` = what the user asked for, `isBuffering`, `elapsed`, `duration`, `error`; `play(_:startingAt:)`, `play()`, `pause()`, `togglePlayPause()`, `seek(to:)`, `next()`, `previous()` (restarts the track when more than 3 s in, else goes back), `stop()`); it skips tracks without a stream URL and moves on after a failing item. The audio layer sits behind `PlaybackBackend` (protocol, URL-only): `AVQueuePlayerBackend` keeps the current + one preloaded next item, which gives the best-effort gapless advance; tests use a fake. `NetworkMonitor` (NWPathMonitor; expensive or cellular = `.cellular`) closes the Wi-Fi/cellular item left over from P2.1. `Shared/AppEnvironment` now owns the single `player` per process, building stream URLs from the signed-in session and the network kind (default `StreamingSettings`; the settings screen is P3.9). 30 engine tests with a fake backend (a deliberate bug in the preload made them fail) plus 2 integration tests that play generated tones through the real `AVQueuePlayerBackend` (play, pause freezes the clock, seek, automatic advance to the preloaded track, end of queue, replay, previous, broken file reports an error). Package: 114 tests on the iOS sim (stable over 3 runs), 116 on macOS (2 skipped live tests); iOS/tvOS/macOS builds pass. **Not done on purpose:** `AVAudioSession` category, background audio and interruptions (P2.4); lock-screen controls (P2.5); `PlaybackQueue` with shuffle/repeat/editing (P2.3 will take over `queue`/`currentIndex`); reporting to Jellyfin (P2.6). The failed-track error is cleared as soon as the next track loads (toasts arrive in P6.4). **Owner test (plays through the Mac speakers):** `JELLYBEAT_LIVE_URL=http://your-server:8096 swift test --package-path Packages/JellyCore --filter playsRealTracksFromTheServer`. It prints a Quick Connect code to approve in Jellyfin, fetches 3 random tracks, plays one (about 2 s in), presses next, and signs out. Unverified: the same test on the iOS simulator (`TEST_RUNNER_JELLYBEAT_LIVE_URL=... xcodebuild -scheme JellyCore ... test` from `Packages/JellyCore`) and opus/webm handling (they are transcoded to AAC by design, P2.1); a library with fewer than 2 tracks makes the test fail on purpose. Mark `[x]` when it plays. **Live result #1 (owner, 2026-11-10, Jellyfin 12.4.0):** discovery, Quick Connect, fetching 3 tracks and mapping them (real data, incl. flac and mp3) all worked, but every stream request failed with `NSURLErrorDomain -1013` (authentication required, most likely HTTP 401 for the `api_key` query token), so nothing played and the engine skipped to the last track. Cause not confirmed yet: run the diagnostic `JELLYBEAT_LIVE_URL=... swift test --package-path Packages/JellyCore --filter streamAuthMethods` (tries query `api_key`/`ApiKey`, `Authorization`, `X-Emby-Token`, `X-MediaBrowser-Token`, no token, static stream; prints HTTP statuses, never tokens). The first run of any live test on a Mac also triggers the macOS Local Network prompt for the Terminal (-1009 until accepted).**Diagnostic result (owner, Jellyfin 12.4.0):** `/Audio/{id}/universal` answers **401 to `api_key`** but **206 to `ApiKey`** and to the `Authorization` header; `X-Emby-Token` and `X-MediaBrowser-Token` give 401; `api_key` works on `/Audio/{id}/stream?static=true`. **Fix:** `StreamURLBuilder` now sends the token as `ApiKey` (regression test added; `redacted` hides both spellings). The query token was kept over the header because `AVPlayer` header support is a lightly documented asset option and may not cover HLS segments. The live test now also plays a forced 128 kbps transcode (the cellular path), still unverified against the real server. The re-run with `ApiKey` passed: direct play, next and the transcoded stream all worked, so the token in the query also covers HLS here. Unverified: opus/webm sources, long-running playback (hours), and a real iPhone/Apple TV. |
| P2.3 | [x] | 2026-11-10 | `JellyCore/Playback/PlaybackQueue.swift`: a plain, `Codable` value type (ready for P2.7) with `QueueItem` (own id, so a track can be queued twice and drag-to-reorder has stable ids) and `RepeatMode` (off/all/one). Operations: `replace` (start index clamped; shuffled with no index starts at a random entry), `jump(to:)`, `playNext` (right after the current entry; the latest added plays first), `addToEnd`, `remove(at:)` (outcomes `notFound/removed/removedCurrent`; the next entry takes over, repeat all wraps), `move(from:to:)` (current entry stays current), `setShuffled` (current entry stays playing and goes first, the others are shuffled; the original order is kept aside and restored when turned off; play-next/add/remove made while shuffled are mirrored into it, a manual reorder is not), `indexAfterCurrent(automatic:)` and `indexBeforeCurrent` (repeat one replays on automatic advance but a manual skip moves on; repeat all wraps). `PlayerEngine` now owns a `PlaybackQueue` (`queueState`, plus `queue`, `queueItems`, `currentIndex`, `repeatMode`, `isShuffled`) and gained `play(_:startingAt:shuffled:)`, `playNext`, `addToQueue`, `removeFromQueue(at:)`, `moveInQueue(from:to:)`, `jump(to:)`, `setShuffle`, `setRepeat`; every edit refreshes the preloaded next track (shuffle order and repeat respected) and never interrupts the playing one; after a failing track it only moves forward and never wraps, so a queue of broken tracks cannot loop forever with repeat all. 63 new tests (40 queue + 23 engine); two deliberate bugs (shuffled play-next not mirrored, repeat not refreshing the preload) made them fail; the old engine tests pass unchanged. Package: 187 tests on macOS, 186 on the iOS sim; iOS/tvOS/macOS builds pass. Not done: UI for the queue (P3.7), persistence (P2.7), reshuffling when a shuffled queue wraps with repeat all (it replays the same shuffled order). |
| P2.4 | [x] | 2026-11-10 | **Owner test (2026-11-10): playing from the developer panel and locking the screen worked.** Not yet checked on a physical iPhone: the silent switch, unplugging headphones/Bluetooth, and a call or Siri interruption (covered by unit tests and the simulator only). `AudioSessionController` (protocol, `AudioSessionEvent`: interruption began/ended(shouldResume), output device lost) with the iOS/tvOS implementation `AVAudioSessionController`: `.playback` category with long-form audio routing (falls back if refused), `activate()`/`deactivate()` (`notifyOthersOnDeactivation`), observes `interruptionNotification` and `routeChangeNotification`. Pure decisions are unit-tested: an interruption pauses and resumes only if the system says `shouldResume`; losing any output except the built-in speaker/receiver pauses (an unknown previous route counts as external); other route changes never pause. `PlayerEngine` takes an optional `session`: claims it when playback starts or resumes, keeps it while paused (lock-screen controls keep working), releases it on stop, end of queue, fatal failure and removing the last playing track; a deliberate pause or play cancels the automatic resume and a lost output device never auto-resumes. `UIBackgroundModes = [audio]` on iOS and tvOS (read back from the built Info.plists). Verified: 21 engine tests with a fake session, 9 controller tests plus notification delivery tests on the iOS sim, two hosted iOS tests (real `AVAudioSession` reports `.playback` after `activate()`; the app declares the audio background mode); two deliberate bugs made tests fail. Package: 209 tests on macOS, 218 on the iOS sim; iOS/tvOS/macOS and Release builds pass. **Deviation:** macOS has no `AVAudioSession`, so the engine runs with no session there; output-device handling for the Mac moves to P8.4 (Mac integration). **Groundwork added so you can test:** `LibraryClient.randomTracks(limit:)` (`GET /Items?SortBy=Random`, 401 reported as `unauthorized`, 5 tests) and `JellyfinJSON` (7-digit-fraction dates), plus a DEBUG-only `DebugPlayerPanel` on the signed-in placeholder (play 5 random tracks, previous/play-pause/next, elapsed/duration; absent from Release builds, delete when P3.1/P3.7 land). **Owner test (real iPhone, Debug build from Xcode):** sign in, tap "Play 5 random tracks", lock the screen: the music must keep playing and the time must keep advancing when you unlock; also try the silent switch (music should keep playing), unplugging headphones or disconnecting Bluetooth (should pause), a phone call or Siri (should pause, and resume after if the system allows), and starting other audio. Not verifiable in the simulator: screen lock, real calls and real headphone/Bluetooth events. |
| P2.5 | [x] | 2026-11-10 | **Owner test passed on a real iPhone (2026-11-10, after the crash fix below): cover, title, artist, progress and the remote controls work.** `JellyCore/Playback`: `NowPlayingService` publishes title, artist, album, album artist, track number, duration, elapsed, rate, queue index/count, media type audio and the cover to a `NowPlayingPublishing` (`SystemNowPlayingPublisher` = `MPNowPlayingInfoCenter`, also sets `playbackState`, required for the Mac media keys). It republishes only on real changes (track, play/pause, queue position, duration, position jumps), never on every `elapsed` tick: `PlayerEngine.positionEpoch` marks jumps (new track, seek, restart, repeat-one replay, end of queue). The cover is downloaded by an injected loader and wrapped by an injected `makeArtwork` (`Shared/NowPlayingArtwork.swift`, the only place with `UIImage`/`NSImage`, so JellyCore stays UI-free); the same album's cover is reused across tracks, a late cover never lands on another track, a failed download simply leaves the cover out. `RemoteCommandService` maps play, pause, toggle, next, previous, change-position (seek) and like to the engine and keeps each command's enabled state in step (next off on the last track unless repeating, like needs a handler; skip/seek-forward/backward are not offered). Supporting pieces: `LibraryClient.setFavorite` (`POST`/`DELETE /UserFavoriteItems/{id}?userId=`), `ImageURLBuilder` (primary image URL, no token in it) and `ArtworkLoader` (fetches with the `Authorization` header, nil on any failure or non-image answer), `Track.settingFavorite` + `PlaybackQueue.setFavorite` + `PlayerEngine.setFavorite`, shared `URLEncoding`. The like button toasts nothing: it tells the server and only then updates the engine. `AppEnvironment` owns both services for the process. Verified: 58 new tests (now-playing details/clock/artwork races, command availability, favorites, image URLs, artwork loader); mutation checks: dropping the epoch tracking and removing every stale-cover guard make tests fail (the cover has several layers of defence, so removing only one is not caught, by design); flaky timing fixed in the tests (service kept alive, polling instead of fixed sleeps, artwork probe order). Package: 254 tests on the iOS sim (6/6 runs) and 245 on macOS; iOS/tvOS/macOS builds pass. **One unexplained macOS failure:** 1 of 4 runs failed right after six iOS-simulator runs (the log was not kept, so the test is unknown; suspects: the real-audio tests or the process-wide command center under machine load); 12 normal runs and 6 runs with the CPU saturated were all clean afterwards. If it happens again, keep the log (`swift test ... 2>&1 | tee`) and open the failing test first. **Crash found by the owner on the first device run (fixed): the app died when playing.** Cause: `NowPlayingArtwork.make` handed `MPMediaItemArtwork` a closure formed inside a `@MainActor` function, so it was bound to the main actor; the lock screen asks for the image from a background queue and the Swift 6 runtime stopped the app (`_dispatch_assert_queue_fail`, faulting frame `closure #1 in static NowPlayingArtwork.make(from:)`). Reproduced first with a hosted iOS test that requests the cover from a background thread (it killed the test process, same stack), then fixed by marking the closure `@Sendable`. The same latent bug existed in every closure I gave to an Apple API that calls back on its own queue, so all of them are `@Sendable` now: the three remote-command handlers, the AVPlayer KVO and clock observers (the item-status handler now only passes Sendable values across), the audio session observers and the NWPathMonitor handler. A scan test (`SendableClosureRuleTests`) fails if such a closure loses its marker; CLAUDE.md has the rule. The unit tests and the simulator had not caught it because they never ran the callback off the main thread. **Not verifiable in the simulator:** what the real lock screen, Control Center, headphone buttons, CarPlay and Apple Watch show and do. **Owner test (real iPhone, Debug build, developer panel):** play 5 random tracks, lock the screen: you should see the cover, title, artist, a moving progress bar and working play/pause, next, previous and seek; try the same in Control Center and with headphone/AirPods buttons; skipping should change title and cover; pausing should stop the bar. The like (heart) control shows up on some surfaces only (for example Control Center on newer iOS, CarPlay, Watch). On macOS the media keys will work once the Mac app creates the engine (P8.4). Mark `[x]` after the lock-screen check. |
| P2.6 | [x] | 2026-11-10 | **Owner tests passed against a real server (2026-11-10, Jellyfin 12.4.0): the server registered the session as playing (not paused), then paused at exactly 12 s (120000000 ticks), then with no track after the stop; and the play count of a never-played track went 0 to 1 (played = true) after a reported full listen, then was restored to 0.** `JellyCore/Playback`: `PlaybackReporter` watches `PlayerEngine` and reports: **start** (`POST /Sessions/Playing`) when a track begins, **progress** (`/Sessions/Playing/Progress`) every 10 s while playing and on pause, resume and seek, and **stop** (`/Sessions/Playing/Stopped`) when the track ends, is skipped or playback stops. It never touches playback. New `PlayerEngine.playSessionID` (new for every started track, including repeats and replays; unchanged by pause/resume/seek; nil when nothing plays) ties the three reports together as the server's `PlaySessionId`. The stop position is extrapolated from the last reported position and the clock (the engine has already reset `elapsed` by then), never beyond the track length, and within 3 s of the end it snaps to the full length so the server counts the play; a paused track keeps its paused position. Reports leave through one queue (a start can never be overtaken), a failed report is dropped (retry/backoff is P6.4), nothing is sent while signed out, and a track keeps the connection it started on so its stop still goes out after a sign-out. `flush()` waits for the queue to drain: `AppEnvironment.signOut()` stops the player, flushes, and only then signs out (the logout invalidates the token, so a stop still in flight would come back 401 and the play would not count). `PlaybackReportClient` builds the bodies with the SDK's own types (`PlaybackStateInfo`, `PlaybackStopInfo`; this SDK/server use `PlaybackStateInfo` for start and progress): `ItemId`, `MediaSourceId` (= item id), `PlaySessionId`, `PositionTicks` (100 ns ticks), `IsPaused`, `CanSeek`, `PlayMethod`, `RepeatMode`, `PlaybackOrder`. `StreamURLBuilder.playMethod(for:quality:)` labels a track DirectPlay or Transcode for the dashboard (an estimate). `AuthenticatedRequester` now carries the auth header and error mapping for `LibraryClient` and the report client. Verified: 41 new tests (what is sent and when, ordering, position estimates, sign-out, flush, request bodies and paths); mutation checks (no snapping to the end, no clock extrapolation, pause not reported, stop using the wrong connection, flush not waiting) each made tests fail. Package: 278 tests on macOS (4/4 runs), 286 on the iOS sim (3/3 runs); iOS/tvOS/macOS builds pass. **Owner checks (real server):** (1) automated, no audio: `JELLYBEAT_LIVE_URL=http://your-server:8096 swift test --package-path Packages/JellyCore --filter serverRegistersPlaybackReports`: approve the Quick Connect code; it sends start, pause-progress and stop and asks the server's session list after each step (prints what the server shows). (2) In the app (Debug build, developer panel): play 5 random tracks, then open the Jellyfin dashboard (Dashboard > Activity, or the Active Devices card): JellyBeat should appear with the track playing; pause and check it shows paused; tap "Jump to 5 s before the end", let the track finish, and check the track's play count / played mark in Jellyfin (the Activity log should also say the user finished playing it). **Owner result so far (2026-11-10, iPhone, Jellyfin 12.4.0 web dashboard):** the Devices card shows JellyBeat 0.1.0 on the iPhone with the playing track, its cover and a progress bar that follows the position (1:38 / 3:30), and the Activity log has "user is playing <track>": so start and progress reports are accepted. The card shows no visible paused indicator and no play count, so those two cannot be confirmed from that screen. **Exact check for both:** `JELLYBEAT_LIVE_URL=http://your-server:8096 JELLYBEAT_LIVE_COUNT_PLAYS=1 swift test --package-path Packages/JellyCore --filter serverCountsACompletedPlay` reads the play count through the API before and after a reported full listen (it picks a never-played track and marks it unplayed again afterwards, so your data ends as it was; hence the extra switch), and `--filter serverRegistersPlaybackReports` reads the server's own paused flag and position. Not verified: how the real server counts a play for a track skipped before its end (the server decides), and long sessions (hours). |
| P2.7 | [x] | 2026-11-10 | **Owner check passed on a device (2026-11-10): after killing and reopening the app the queue came back paused at the saved position.** `PlaybackQueue` is `Codable`, and `SavedPlayback` (version, user id, the whole queue incl. shuffle/repeat and the original order, position, date) is written by `FilePlaybackStateStore` as one atomic JSON file in `Application Support/JellyBeat/playback-state.json` (on iOS/tvOS with `completeFileProtectionUntilFirstUserAuthentication`, so a CarPlay cold start with the phone locked can read it; a damaged or other-version file is ignored and deleted). `PlaybackStatePersister` saves shortly after the queue, play state or a position jump changes (bursts merged), every 10 s while playing, on `flushNow()` (`RootView` calls it when the scene leaves the foreground, and sign-out calls it), deletes the file when the queue is empty, and saves nothing while signed out. `PlayerEngine.restore(_:)` brings the queue back and loads the current track **paused** at the saved position (a position within 3 s of the end starts the track over); nothing plays and the audio session is not claimed until the user presses play; it is ignored if something is already queued. Protections that have tests: the audio layer's early clock (it may report 0 before applying the seek) cannot wipe the restored position until the user plays or seeks; a load failure while paused or restored never skips ahead and starts playing by itself (`needsReload`, the next play retries); a paused load no longer opens a listening session (`playSessionID` is created at the first play, so the reporter tells the server nothing about a track that was only restored). `AppEnvironment` restores first and starts the persister only afterwards (an eager persister would see the empty queue and delete what is about to be restored); a saved state of another user, or with nobody signed in, is deleted rather than restored. Decision record: ADR-008. Verified: 33 new tests (file store, engine restore, persister timing, reporter after a restore) plus a real-`AVPlayer` test (two real engines stand in for before and after the kill: the track resumes at 2 s, measured with a stopwatch, not from 0), a hosted iOS test of the data-protected file write; mutation checks for the restore guards, the failure-while-paused guard, the session-id rule and the seek request. Note: trusting the early clock did **not** break the real-audio test (the real `AVPlayer` did not zero the position here); the guard is kept because the fake-backend test shows the scenario and the guard is cheap. Package: 321 tests on the iOS sim (3/3 runs), 312 on macOS (4/4 runs); iOS/tvOS/macOS builds pass. **Owner check (Debug build, developer panel):** play 5 random tracks and let the first one run for 30 s or more (do not use the "jump to 5 s before the end" button here: a position within 3 s of the end deliberately restarts the track), then kill the app (swipe it away in the app switcher) and reopen it: the developer panel must show the same track paused at about the same position (within roughly 10 s, the save interval), with the rest of the queue behind it (press next to see), and no sound until you press play. Then sign out and sign in again: the queue must be gone. Not verified: a real kill while audio is playing (the periodic save bounds the loss), CarPlay cold start. |
| P3.1 | [x] | 2026-11-10 | `iOS/Features/Shell/AppShell`: native Home/Search/Library/Downloads `TabView`, with an independent `NavigationStack` per tab. `MiniPlayer` observes the process-wide `PlayerEngine`: cached artwork, title/artist, play/pause, next (disabled when no next entry exists), buffering, playback error hint and clamped progress. It is inset above the iPhone tab bar; iPad keeps its native top tabs and bottom player. Empty queues show no mini-player; restored paused queues use the same engine state. Starter Home action fetches 20 tracks through the existing `randomTracks` query and starts them shuffled; loading/error/empty states allow retry. Logout cancels pending Home work; before playing a fetched mix, `RootView` checks cancellation and that the session still matches. Account > Sign out uses the existing clean shutdown. Full Home/library/search/downloads/Now Playing remain in their own tasks; the mini-player does not expand until P3.7. The developer panel moved from Shared to tvOS only, until Phase 5. DEBUG-only silent local fixtures/previews bypass AppEnvironment, Keychain and networking for `JellyBeatUITests-iOS`. Verified: 12 hosted tests + 2 UI tests on iPhone 17; the transport/navigation UI test also passed on iPad mini (A20 Pro). Tests tap all four tabs, preserve paused state, resume/skip on the same engine, disable next at the end, start an empty queue only on request, and leave the shell on sign-out. Disconnecting the pause action made the UI test fail; it was restored and the final suites passed. iOS/tvOS/macOS builds, 312 macOS package tests and 321 iOS package tests pass. iPhone/iPad screenshots visually inspected. No real-server mix/artwork request, physical-device UI check or iOS 18 runtime check in this task (simulators use iOS 27.2). |
| P3.2 | [x] | 2026-11-10 | Built before P3.1 as requested by the owner. `Shared/Theme.swift` implements ADR-001; onboarding uses the shared tokens. `Shared/Components/`: `ArtworkView`, `TrackRow` (current playing/paused state, duration, favorite, optional number), `AlbumCard`, `ArtistCircle`, `SectionCarousel` (lazy horizontal layout). Each has a SwiftUI preview, using fictional local data and DEBUG-only SwiftUI-drawn artwork; `ComponentGallery` combines them. Rows/cards are labels for screens to wrap in buttons/navigation. `ArtworkImageStore` uses the existing authenticated `ArtworkLoader`, a bounded 32 MiB/200-item decoded cache, a 256 MiB HTTP disk cache partitioned by server/account, tag/size keys, downsampling to at most 1600 px, and shared in-flight requests. Sign-out clears decoded images and cancels requests; late results cannot repopulate a cleared cache or remove a newer request. `AppEnvironment` owns the account's store and `RootView` injects it. Public value initializers added to Track/Album/Artist/EntityRef/ImageRef for UI samples. Usage: `docs/design/COMPONENTS.md`. Verified: 5 new hosted cache tests; disabling memory-cache reuse made the expected test fail, then the code was restored. iOS build + 12 hosted tests, tvOS/macOS builds, 312 macOS package tests and 321 iOS-simulator package tests pass. Gallery visually inspected at 390 pt, 320 pt and accessibility text size; large text still truncates names (full accessibility work is P6.5). No real server artwork/cache or physical-device UI verification in this task. Signed-in placeholder/developer panel remain until P3.1. |
| P3.3 | [ ] | | |
| P3.4 | [ ] | | |
| P3.5 | [ ] | | |
| P3.6 | [ ] | | |
| P3.7 | [ ] | | |
| P3.8 | [ ] | | |
| P3.9 | [ ] | | |
| P3.10 | [ ] | | |
| P4.1 | [ ] | | |
| P4.2 | [ ] | | |
| P4.3 | [ ] | | |
| P4.4 | [ ] | | |
| P4.5 | [ ] | | |
| P4.6 | [ ] | | |
| P4.7 | [ ] | | |
| P5.1 | [ ] | | |
| P5.2 | [ ] | | |
| P5.3 | [ ] | | |
| P5.4 | [ ] | | |
| P5.5 | [ ] | | |
| P5.6 | [ ] | | |
| P6.1 | [ ] | | |
| P6.2 | [ ] | | |
| P6.3 | [ ] | | |
| P6.4 | [ ] | | |
| P6.5 | [ ] | | |
| P8.1 | [ ] | | |
| P8.2 | [ ] | | |
| P8.3 | [ ] | | |
| P8.4 | [ ] | | |
| P8.5 | [ ] | | |
| P8.6 | [ ] | | |
