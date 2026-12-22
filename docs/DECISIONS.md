# Architecture & design decisions (ADRs)

## ADR-001: Visual identity "Verdão" (subtle green on graphite)

**Date:** 2026-11-10
**Status:** Accepted

### Context
The app needs its own visual identity (see CLAUDE.md: original identity, no copied branding). Three directions were mocked up in `docs/design/`: a dark teal/coral theme, a subtle neobrutalism theme (discarded), and a green theme. The owner chose the subtle green theme.

### Decision
Use the "Verdão" theme, subtle edition. Reference mockups: `docs/design/index-green.html`, `ios-green.html`, `carplay-green.html`, `tvos-green.html` (tokens in `docs/design/style.css` + `green.css`).

Design tokens (dark appearance):

| Token | Value | Use |
|---|---|---|
| ink | `#0d100e` | Base background |
| ink-2 | `#141815` | Cards, tab bar |
| ink-3 | `#1c211e` | Chips, mini-player, ghost buttons |
| line | `#28302b` | Separators, borders |
| text | `#f3f5f3` | Primary text |
| muted | `#8f9a93` | Secondary text |
| accent | `#2bb673` | Playback, active state, progress, focus ring |
| brand tint | `#006437` | Only as a faint tint (~30% opacity) behind Now Playing and album headers |
| gold | `#e9c46a` | Favorites and small highlights |

Rules:
- Surfaces stay neutral graphite. Green is an accent, not a surface color.
- Palette only: no club crest, logo or other third-party marks.
- Artwork comes from the server; the mockup gradients are placeholders.
- macOS uses the same tokens and dark appearance (mockup: `docs/design/macos-green.html`).
- Tokens live in `Shared/` (color assets / a `Theme` type) so iOS, tvOS and macOS share them.
- CarPlay uses system templates (`CPTabBarTemplate`, `CPListTemplate`, `CPNowPlayingTemplate`). The theme does **not** apply to its chrome. Only artwork, tab/button icons and content are ours. Do not try to restyle CarPlay.

### Consequences
- iOS, tvOS and macOS share one token set; no per-platform palettes.
- Dark appearance is the primary design. A light appearance is not designed yet; add a task if needed.
- Contrast of `#2bb673` on `ink` must be checked as part of P6.5 (accessibility).

## ADR-002: App name "Biolume" and logo

**Date:** 2026-11-10
**Status:** Superseded by ADR-006 (the app is now called JellyBeat; text below kept as history, logo files were renamed)

### Context
The working name "JellyMusic" was provisional. The first-choice name "Medusa" was rejected: an app named "Medusa - Jellyfin Client" (Entertainment) already exists on the US App Store, plus several other "Medusa" apps. Candidates were checked by exact-name search on the US App Store; "Biolume" had zero hits.

### Decision
- App name: **Biolume**. Replaces "JellyMusic" everywhere (schemes `Biolume-iOS`, `Biolume-tvOS`, `Biolume-macOS`, `Biolume.xcodeproj`, `BiolumeApp`, `Client="Biolume"` in the auth header). `JellyCore` keeps its name: it is the Jellyfin-facing core package, not the product name.
- Logo: a glowing jellyfish bell whose tentacles act as equalizer bars, using the ADR-001 colors (accent `#2bb673`, brand tint `#006437`, gold spark `#e9c46a` on graphite `#0d100e`). Files: `docs/design/logo/biolume-icon.svg` (opaque 1024 master, no pre-rounded corners), `biolume-mark.svg`, `biolume-lockup.svg`. Preview: `docs/design/logo.html`.

### Consequences
- Not yet verified: trademark registries (USPTO/EUIPO), other App Store regions, domain and social handles, and Jellyfin's brand guidelines for referring to Jellyfin in store copy. Do these before any public release (TestFlight/App Store).
- The logo is a provisional master. Before shipping: outline the lockup text, export the required icon sizes (Xcode asset catalog; tvOS needs layered imagery) and check legibility at small sizes.

## ADR-003: XcodeGen to generate the Xcode project

**Date:** 2026-11-10
**Status:** Accepted

### Context
The repo needs three app targets (iOS, tvOS, macOS) plus a local Swift package. A hand-maintained `.xcodeproj` is hard for agents to edit and produces noisy diffs.

### Decision
Use [XcodeGen](https://github.com/yonaskolb/XcodeGen) (installed with Homebrew, v2.46.0) to generate `JellyBeat.xcodeproj` from `project.yml`. It is a development tool only: it adds no code or dependency to the app. The generated project is git-ignored; run `xcodegen generate` after changing `project.yml` or the file layout.

### Consequences
- Anyone building the app needs XcodeGen installed (`brew install xcodegen`).
- Target settings (bundle ID, deployment targets, entitlements, schemes) live in `project.yml`, not in Xcode's UI. Edits made in Xcode's UI are lost on the next generate.

## ADR-004: Simulator destinations and bundle ID

**Date:** 2026-11-10
**Status:** Accepted

### Context
The verification commands named `iPhone 16` and `Apple TV`, which do not exist on this machine (Xcode 27.2: iPhone 17, Apple TV 4K (4th generation)).

### Decision
Verification destinations: `platform=iOS Simulator,name=iPhone 17` and `platform=tvOS Simulator,name=Apple TV 4K (4th generation)`. Bundle ID for all three apps: `com.gigliodev.jellybeat` (same ID across platforms, for universal purchase). Deployment targets: iOS 18, tvOS 18, macOS 15.

### Consequences
Another machine may have different simulator names; adjust the commands in `CLAUDE.md` and `PLAN.md` together if so.

## ADR-005: Apple Developer account and CarPlay entitlement

**Date:** 2026-11-10
**Status:** Accepted

### Context
Running on a device, using CarPlay and distributing the app need a paid Apple Developer account and, for CarPlay, an approved entitlement.

### Decision
- Apple Developer **Team ID: `Q2U989KS97`** (not a secret). Set as `DEVELOPMENT_TEAM` in `project.yml`.
- **CarPlay Audio** entitlement (`com.apple.developer.carplay-audio`) was requested on 2026-11-10 and **approved on 2026-11-11 for the correct bundle ID `com.gigliodev.jellybeat`**. The owner **enabled the capability for that App ID on 2026-11-12**. (An earlier version of this ADR wrongly said the request cited the old Biolume ID.) **Added at P4.1 (2026-11-13)** via `project.yml` → `iOS/App/JellyBeat.entitlements`. The existing provisioning profile and signed device app were checked: both contain CarPlay Audio. No profile refresh was needed. P4.7 is the real-car verification.

### Consequences
- **Update 2026-11-12:** the entitlement is approved and the capability is enabled for the App ID, so the entitlement can go into `project.yml` at P4.1 (the CarPlay Simulator needs it in the built app). A build for a real device needs a provisioning profile that contains the capability: with automatic signing Xcode should refresh it; if signing fails, open Signing & Capabilities once.
- (Before approval the rule was: do not add the entitlement to a build signed for a real device, because signing fails without it in the profile; it no longer applies.)

## ADR-006: Rename the app from Biolume to JellyBeat

**Date:** 2026-11-10
**Status:** Accepted

### Context
The owner chose "JellyBeat" over "Biolume" after the first scaffold (P1.1-P1.4) existed. The name keeps the jellyfish link to Jellyfin and adds the music ("beat"), which the logo (tentacles as equalizer bars) already suggests.

### Decision
- App name **JellyBeat**; bundle ID **`com.gigliodev.jellybeat`** (all three platforms). Replaces ADR-002's name and the bundle ID in ADR-004.
- Renamed everywhere: schemes `JellyBeat-iOS/tvOS/macOS`, test target `JellyBeatTests-iOS`, `JellyBeatApp`, `Client="JellyBeat"` in the auth header, Keychain service `com.gigliodev.jellybeat`, logo files `docs/design/logo/jellybeat-*.svg`. ADR-001/003/004/005 were updated in place for the new name. `JellyCore` keeps its name.
- The logo mark is unchanged; only the lockup text changed.

### Consequences
- **CarPlay entitlement:** the owner confirms the request was submitted with `com.gigliodev.jellybeat`, so nothing needs to be told to Apple (ADR-005). This corrects an earlier assumption here.
- **Name check (US App Store, 2026-11-10):** no app named "JellyBeat". Similar: "Jelly Beats - Beat Maker" (Music, Jacob Doran); two small GitHub repos named jellybeat/jellybeats. Not checked: trademark registries (USPTO/EUIPO), other App Store regions, domain, social handles, and Jellyfin's brand guidelines. Because the name contains "Jelly", read those guidelines before any public release.
- A Keychain created by an earlier Biolume build (simulator only) is not migrated; nothing shipped, so nothing is lost.

## ADR-007: Allow http and https servers (App Transport Security) and local-network access

**Date:** 2026-11-10
**Status:** Accepted

### Context
Jellyfin servers are self-hosted: many are plain `http://` on the LAN (IP or local name, port 8096), others sit behind HTTPS on a public domain, and some are plain `http://` on a public domain. iOS/tvOS/macOS App Transport Security (ATS) blocks `http://` by default. `NSAllowsLocalNetworking` would only cover IPs and local/unqualified names, not a public domain over http, and per-domain exceptions are impossible because the server is user-chosen. The owner requires that both http and https work everywhere.

### Decision
- Set `NSAppTransportSecurity` → `NSAllowsArbitraryLoads = YES` on the iOS, tvOS and macOS targets (via the generated Info.plist in `project.yml`).
- iOS and tvOS also declare `NSLocalNetworkUsageDescription` so the system can ask for LAN access (needed to reach a server on the home network).
- The onboarding screen tells the user when the address is plain `http` (traffic unencrypted); https is never forced.
- Credentials: the password is sent only to the server the user typed, and only the access token is stored (ADR-free rule from P1.4).

### Consequences
- App Store review: `NSAllowsArbitraryLoads` needs a written justification (user-configured self-hosted servers). Prepare it before the first TestFlight/App Store submission. If Apple pushes back, fall back to `NSAllowsLocalNetworking` plus requiring https for non-local hosts.
- Users who connect over http on an untrusted network expose their password and token. The in-app notice is the mitigation; do not log URLs with credentials or tokens.

## ADR-008: How the playback state is saved and restored

**Date:** 2026-11-10
**Status:** Accepted

### Context
The app must come back where the user left it after being killed (P2.7): the queue, shuffle and repeat, the current track and the position. Constraints: the queue can hold hundreds of tracks; CarPlay may cold-start the app with the phone locked; a different user may sign in next; and starting music nobody asked for at launch would be a bug.

### Decision
- **Storage:** one atomic JSON file, `Application Support/JellyBeat/playback-state.json` (`FilePlaybackStateStore`), not `UserDefaults` (too large) and not the Keychain (not a secret). On iOS and tvOS it is written with `completeFileProtectionUntilFirstUserAuthentication`, so it is readable while locked after the first unlock. A damaged file or one from another `SavedPlayback.currentVersion` is ignored and deleted.
- **Content:** `SavedPlayback` = version, user id, the whole `PlaybackQueue` (including the original order while shuffled, so un-shuffling still works), position, date. No token, no URL: stream URLs are rebuilt from the signed-in session.
- **Who it belongs to:** the user id is saved and compared at restore. A state of another user, or found while nobody is signed in, is deleted, never restored. Signing out empties the queue, which deletes the file.
- **When it is saved:** `PlaybackStatePersister` saves shortly after the queue, play state or a position jump changes (bursts merged), every 10 s while playing, and immediately when the scene leaves the foreground. An empty queue deletes the file.
- **Restore semantics:** `PlayerEngine.restore` loads the current track **paused** at the saved position; it never plays by itself, never claims the audio session, and does not open a listening session on the server until the user presses play (`playSessionID` is created at the first play). A position within 3 s of the end starts the track over. A load failure while paused or restored never skips to another track.
- **Order at launch:** restore first, start the persister afterwards. Started earlier, the persister sees the engine's empty queue and deletes the state about to be restored.

### Consequences
- Up to about 10 s of position can be lost on a crash or a kill without a background transition.
- The state grows with the queue; encoding on the main actor is a few milliseconds for hundreds of tracks. Revisit if queues reach thousands (move the write off the main actor).
- Any new place that clears or replaces the queue must keep this order and this per-user rule. Tests: `PlaybackRestoreTests`, `RealPlaybackTests.aRestoredTrackResumesFromTheSavedPositionWithRealAudio`, `iOSTests/PlaybackStateFileTests`.

## ADR-009: A small Home snapshot before the full library cache

**Date:** 2026-11-10
**Status:** Accepted

### Context
P3.3 requires Home to load in under a second with a warm cache. The complete SwiftData library cache and incremental
sync are P6.3; waiting for five server requests before showing Home would not meet P3.3.

### Decision
- `HomeModel` in JellyCore reads one versioned `HomeSnapshot` synchronously from `Caches/JellyBeat/Home/<hash>.json`.
  The hash identifies the server/account pair; neither its address nor the access token is stored in the snapshot.
  This is a disposable, bounded feed of item/image references, not an offline music library or an alternative to SwiftData.
- Cache freshness is five minutes. Stale content is visible immediately while refreshing, and pull-to-refresh/retry bypasses
  freshness. The five independent shelves are requested concurrently. Failed shelves keep their last value; successful
  empty shelves clear theirs. A partial response does not reset the freshness date of the failed old data.
- `AppEnvironment` owns one Home model for the session. Sign-out clears its file and memory and cancels pending refreshes;
  generation/cancellation guards reject late completions. The old model is permanently invalidated so a disappearing view
  cannot begin another refresh during logout. Tab changes share any refresh already in flight.
- Recently played uses listened-to Audio sorted by DatePlayed. Latest albums use the array-shaped `/Items/Latest` response.
  Favorites include Audio/MusicAlbum/MusicArtist. Mix seeds sum play counts from up to 200 most-played songs, skipping artists
  without ids; they are recommendations, not an exact all-time artist ranking. InstantMix is requested only on a tap.
  *Amended 2026-11-12:* those most-played artists are the "Your artists" shelf (they open the artist page); the "Made for you" mixes start from a random pick of other album artists, never the same ones, and a mix opens with the artist's own song before the server's InstantMix. The Home snapshot file is version 2, and the hero card with the Shuffle button was removed.
- Cards start a song, the complete album (paged in disc/track order), or an artist InstantMix in the existing PlayerEngine.
  Album/artist detail navigation remains P3.5. No playback starts merely from loading Home or refreshing its cache.

API contracts were checked against the pinned Swift SDK 3.4.0 and the official server
[Items controller](https://github.com/jellyfin/jellyfin/blob/master/Jellyfin.Api/Controllers/ItemsController.cs),
[Library controller](https://github.com/jellyfin/jellyfin/blob/master/Jellyfin.Api/Controllers/LibraryController.cs), and
[InstantMix controller](https://github.com/jellyfin/jellyfin/blob/master/Jellyfin.Api/Controllers/InstantMixController.cs).

### Consequences
- The system can purge the snapshot. A missing/corrupt/other-version file falls back to a normal server load.
- Artwork continues to use the P3.2 image cache. The Home snapshot contains no image bytes and no credentials.
- P6.3 may replace this storage behind `HomeSnapshotStore`; P3.9's clear-cache action can use `HomeModel.clear()`.
- First-frame/cache timing can be measured without network latency. Real-server endpoint behavior still needs a live check;
  a local cache/render benchmark is not a claim about the speed of the owner's server or a physical iPhone.

## ADR-010: How the Library tab loads long lists and jumps to a letter

**Date:** 2026-11-11
**Status:** Accepted

### Context
P3.4 needs Playlists, Artists, Albums, Songs, Genres and Favorites, each possibly thousands of rows (the goal is a library of
10 000+ songs that scrolls without hitching), plus sorting and an A to Z index. The full SwiftData library cache is P6.3.

### Decision
- **Sparse paged lists (`PagedList`).** The first page returns the total, so the list has its real size, and row `i` is a
  placeholder until its page (100 rows) arrives. Rows ask for their page when they appear; near a page edge the neighbour
  is prefetched. A page is requested at most once at a time; a response after the list was invalidated is discarded (by
  a generation check, because cancelling a request is only a request); a page that does not start where it was asked to
  (a server ignoring `StartIndex`) is rejected rather than placed at the wrong positions.
- **Positions are exact.** A row the server sent that cannot become a model keeps its slot (an empty one). Dropping it
  would shift every later position and the A to Z index would land on the wrong rows.
- **A to Z by counting, not by loading.** The offset of a letter is the number of rows that sort before it, asked of the
  server with `NameLessThan=<letter>&Limit=1` (read from `TotalRecordCount`), in the same filtered list. "#" is position 0
  and needs no request. The index exists only for names in ascending order and long lists; other orders do not have it.
  Offsets are remembered per list. Whether the real server counts the way the code assumes is checked by the opt-in live
  test `libraryListsAgainstRealServer`.
- **`LibraryModel` owns the state:** the selected segment, one sort per kind, and the lists already opened (so going back
  to a segment finds its rows and scroll position), at most 8, least recently used dropped and invalidated. One model per
  signed-in session, invalidated at sign-out like the Home model (ADR-009). Favorites are shown one kind at a time (songs,
  albums, artists): mixing kinds would make paging and sorting meaningless.
- **Endpoints:** albums, songs and playlists use `/Items` (playlists with `MediaTypes=Audio`), artists
  `/Artists/AlbumArtists` with `Fields=ItemCounts`, genres `/MusicGenres`; `IsFavorite=true` for favorites and `GenreIds` for a
  genre's albums. Every read goes through one place that adds the user, fields and flags without ever repeating a
  parameter (a repeated `UserId` or `Fields` is ambiguous for the server).
- **What a tap does until P3.5:** a song plays and queues the next 99 rows of the list in its order, an album plays, an
  artist starts an artist mix, a playlist plays, a genre opens its albums. Detail screens replace album/artist/playlist
  taps in P3.5.
- The model type is called `LibraryEntry`, not `LibraryItem`, because SwiftUI already has a `LibraryItem`.

### Consequences
- Memory grows with the pages actually visited (about 100 rows each) and is bounded by 8 lists; an extreme session could
  still hold many pages of one list. Evict far pages if that shows up in practice.
- A very large library makes the first letter jump cost one request; later jumps to that letter are free.
- P6.3 can put a cache behind `PagedList`'s fetch closure without changing the screens.
- Real-server behavior of the new endpoints, the letter counting and the speed on a physical device are not proven by the
  fixture tests; see the live test and the owner checks in `PLAN.md` 0.1.

## ADR-011: Detail screens (album, artist, playlist)

**Date:** 2026-11-11
**Status:** Accepted

### Context
P3.5 replaces the "tap plays directly" behaviour of Home and Library with detail screens: album (cover-colour header), artist (most played, albums, radio) and playlist, each with play, shuffle and add to queue.

### Decision
- **Navigation:** value-based `NavigationLink(value:)`; `navigationDestination(for: Album/Artist/Playlist)` is registered once per tab in `AppShell`, so Home, Library and artist pages share the screens. Screens never touch the player: they hand a `PlaybackRequest` to the shell, as Home does.
- **Data:** `Loadable` (UI-free, generation-guarded like `PagedList`) loads a screen's content; `DetailsProvider` bundles album tracks, playlist tracks and `ArtistContent` (top songs by `PlayCount` descending, limit 10; albums). Created per session in `AppEnvironment.detailsProvider(for:)`.
- **Header colour:** `DominantColor.average` over the cover (premultiplied alpha handled, weighted), cached in `ArtworkImageStore.washColor`. It is used only as a faint wash over graphite, per ADR-001; text never sits on the raw colour.
- **Feedback:** "Add to queue" and "Play next" show a toast (`detail.toast`) because nothing else changes on screen.

### Consequences
- A modifier placed after `.actionToast` overrides the toast's accessibility identifier (found by a UI test); screen identifiers go before it.
- Behaviour on the real server (artist top songs sort, playlists with repeated songs) is covered by fixtures only.

## ADR-012: How Search asks and what it keeps

**Date:** 2026-11-11
**Status:** Accepted

### Context
P3.6: search with a 300 ms debounce, results grouped by type, recent searches. The owner's Jellyfin 12.4.0 has 7 752 songs; typing must not flood it, and an old answer must never replace a newer one.

### Decision
- **One question per kind, concurrently:** songs, albums and playlists (`/Items` with `SearchTerm`, playlists with `MediaTypes=Audio`) and artists (`/Artists/AlbumArtists`), 8 of each. One kind failing does not hide the others (`failedKinds`); only all four failing is an error.
- **`SearchModel` (JellyCore, UI-free):** `setQuery` waits 300 ms after the last key; empty text goes back to the recent searches without any request; the keyboard's Search key (`submit`) asks at once. Only the newest question may fill the screen (generation check, because cancelling is only a request, same as ADR-010). The previous results stay visible while the next ones load.
- **Recent searches** are the words typed, at most 10, newest first, one entry per word regardless of case, kept in `UserDefaults` per server and account (`UserDefaultsRecentSearches`). Typing alone is not remembered: the Search key, tapping a song, or opening an album/artist/playlist from the results is. They are cleared, with everything else, at sign-out.
- A gesture added to a `NavigationLink` (to remember the search on tap) stopped it from navigating (found by a UI test); the results list remembers the query when it leaves the screen instead, so a tab switch with results showing also counts.
- Not used: `NameStartsWith`/fuzzy matching on our side; whatever the server's `SearchTerm` returns is shown.

### Consequences
- A search that needs a fuzzy or accent-insensitive match depends on the server.
- Search is a few requests per pause in typing, not per key.

## ADR-013: Long-press menus, navigation from them, and favorites

**Date:** 2026-11-12
**Status:** Accepted

### Context
P3.8: a menu on songs, albums, artists and playlists with play next, add to queue, go to album/artist, add to playlist, favorite and download, from Home, Library, Search, the detail screens and Now Playing.

### Decision
- **One menu per kind of item** (`TrackMenuItems`, `AlbumMenuItems`, `ArtistMenuItems`, `PlaylistMenuItems` in `iOS/Features/Menus/`), used by `.contextMenu` on rows and cards and by the "..." button of Now Playing, so they cannot drift apart. The items differ by kind: an artist has no "Go to artist", a playlist no favorite.
- **Screens only ask.** `ItemActions` (an environment value the shell fills in once) carries `playNext`, `addToQueue`, `open`, `addToPlaylist` and `setFavorite`. A queueing request for a collection is a `PlaybackRequest.enqueue(source, next:)` that the shell resolves (album tracks, playlist tracks, an artist's most played songs) and gives to the one engine. It does not go through `isLoading`, so queueing works while something else loads.
- **"Go to" needs a path.** Each tab's `NavigationStack` now has its own `NavigationPath`, and `open` appends to the tab on screen. From the full-screen player the cover closes first. Albums and artists are built from the song's own references (`album`, `artists`), so only a song that carries them offers "Go to album/artist".
- **Favorites.** The server is asked first (`UserFavoriteItems/{id}` works for any item); only an accepted change is recorded in `FavoriteStore`, which the menus read, so "Favorite" becomes "Unfavorite" even though the lists still hold the older copy. The stored state is per shell (so per sign-in). Rows do not re-draw their heart from it yet.
- **Add to playlist** is a sheet (`PlaylistPickerView`) over `PlaylistEditor` (list, add, create): songs or a whole album, an existing playlist or a new one. Songs are posted in chunks of 100 ids.
- **Download** is in every song, album and playlist menu but disabled until the downloads phase, so the menu does not change shape later.
- **Feedback** is a shell-level toast ("Playing next", "Added to queue", "Added to <playlist>", favorites), shown above the mini-player.

### Consequences
- Detail screens keep their own toast for their own buttons; menus use the shell's.
- Playlist reordering/removal and renaming are not part of this task.
- `RootView`'s mapping of `.enqueue` to the engine is real code that the fixture tests do not run (the preview shell has its own); it is covered by the owner check and the compiler only.

## ADR-014: Logo: a happy jellyfish with headphones

**Date:** 2026-11-12
**Status:** Accepted (supersedes the logo part of ADR-002 and the "logo mark is unchanged" line of ADR-006)

### Context
The first logo (a glowing bell with equalizer-bar tentacles) was drawn for the old name "Biolume". After the rename to JellyBeat the owner was not happy with it and asked for something fun with a happy face that fits "jelly + beat". Three concepts were drawn (`docs/design/logo-options.html`): A a jellyfish with headphones, B a jelly dessert with a music note, C a jellyfish with an equalizer smile.

### Decision
- The owner chose **A**, with the gold dots at the tentacle ends removed. The mark is a green jellyfish with closed happy eyes, a smile and gold cheeks, wearing gold headphones; four wavy tentacles fade out downwards. Colours stay within ADR-001 (accent greens, gold, graphite).
- Files: `docs/design/logo/jellybeat-icon.svg` (opaque 1024 master, no pre-rounded corners), `jellybeat-icon-macos.svg` (transparent canvas, rounded square with margin), `jellybeat-mark.svg` (the character only, transparent) and `jellybeat-lockup.svg` (mark and the word JellyBeat; the text is still live type, outline it before shipping).
- **Proportions (2026-11-12):** after seeing the icon on a phone the owner found the tentacles too long, which made the head small. The tentacles were shortened to 42% of their first length and the character scaled up (proposal P2 in `docs/design/logo-options/icon-proportions.html`; P1 was a milder alternative). The mark's viewBox is now `170 130 684 610`.
- Installed: the iOS `AppIcon` (1024, plain RGB with no alpha channel, as the App Store requires), the macOS icon set (16 to 1024), and the in-app `LogoMark` image for iOS and tvOS (the onboarding screen). The PNGs are rendered from the SVGs.
- C was the weakest (the bars read as teeth) and B is a good alternative; both stay in `docs/design/logo-options/` as history.

### Consequences
- The launch animation (P3.10, ADR-015) draws this character and follows this decision.
- Not done: the tvOS layered icon (still missing, as before), checking legibility at 29 pt on a device, outlining the lockup text, and the trademark checks of ADR-006.
- The PNGs were made with macOS QuickLook (`qlmanage -t -s <size>`) and a small CoreGraphics script that removes the alpha channel; there is no icon build script in the repo yet.

## ADR-015: The launch animation "in rhythm"

**Date:** 2026-11-13
**Status:** Accepted. **Launch freeze closed by the owner (2026-11-13):** two fresh installs using `JellyBeat-iOS-Startup` worked and were accepted. The last fresh-install trace starts the animation at 481 ms and finishes at 1972 ms. The earlier multi-second freeze was reproduced with LLDB; standalone launch is smooth. Evidence and repeat steps: `PLAN.md` 0.1, "Launch timing"; the DEBUG tool is `Shared/StartupTrace.swift`.

### Context
P3.10: a launch animation shared by iOS, tvOS and macOS. The owner chose, out of four ideas, "in rhythm" (a beat that fits the name JellyBeat), with no sound and with a light haptic on the phone.

### Decision
- **What it shows (1.4 s):** the jellyfish pulses three times on the beat (0.20, 0.60 and 1.00 s): the bell swells, the headphones glow gold and a small music note rises from an earcup each time; the tentacles sway; on the third beat the overlay fades and the app shows through. No sound. On iOS a light tap on the first two beats and a medium one on the third (`sensoryFeedback`, which follows the system's haptics setting); tvOS and macOS have none.
- **The first frame is the launch screen.** The system shows `UILaunchScreen` (iOS and tvOS): the jellyfish at rest, centred on graphite (`LaunchMark` image + `LaunchBackground` colour in the asset catalogs). The picture is **rendered from the same drawing code** the animation uses (`Shared/Launch/JellyfishMark.swift`, `scripts/render-launch-image.swift`), and a hosted test compares the file with a live render, so a change to the drawing that forgets to render the file again fails a test. Measured in the simulators with the app paused at launch: the launch screen and the first frame differ by 0.26 of 255 on iPhone and 0.14 on Apple TV (a frame mid-animation differs by 7.6).
- **A pure function of time.** `LaunchChoreography.pose(at:reduceMotion:)` returns what the character is doing; the view only draws it. Tested: the first frame equals the rest pose, at most 1.5 s (0.8 s without motion), the app stays hidden until the third beat, opacity never rises again, pulses sit on the beats, at most three haptic taps.
- **Behaviour:** drawn over the whole app while it loads (nothing waits for it); a tap skips it; once per process (`LaunchAnimation.hasPlayed`), so coming back from the background never replays it; Reduce Motion shows the still picture and fades it in 0.6 s with no notes and no haptics; assistive technology gets one element, "JellyBeat". The macOS app has no system launch screen, so there it only appears in the window.
- **DEBUG switches** for tests and screenshots: `--show-launch-animation` (the preview shell hides it otherwise), `--force-reduce-motion`, `--freeze-launch-animation <seconds>` (holds one moment for a screenshot).
- No animation library: plain SwiftUI shapes and `TimelineView`. **Not `Canvas`** (found 2026-11-13 after the owner saw the logo freeze on the first launch after an installation): the first drawing of a `Canvas` after an install stalled the main thread for 240 to 350 ms in the simulator, even for one flat ellipse (an empty canvas did not), and longer on a device; the system launch picture just stayed on screen and the animation began late. Measured by timing the animation's frames on a fresh install: a gap of 310 to 353 ms every time with the `Canvas` (with or without blur, gradients or layers), none at all with ordinary `Shape` views, gradients, strokes and `blur` (three fresh installs). The time of the animation is also counted in frames (`LaunchClock`) so a late frame never skips a beat.

### Consequences
- Changing the logo's drawing means running `swiftc scripts/render-launch-image.swift Shared/Launch/JellyfishMark.swift -o /tmp/render-launch-image && /tmp/render-launch-image` and committing the new PNGs.
- The simulator caches a launch screen per app: after changing it, uninstall the app to see the new one.
- Measure device launch timing with the separate `JellyBeat-iOS-Startup` scheme (same Debug build, no LLDB or injected diagnostics), keeping the normal debugger and SwiftUI previews available. LLDB reproduced multi-second gaps on the owner's iPhone. Disabling the Debug dylib did not remove them and was not retained. An update over an existing installation does not prove a fresh install is fast; the owner closed that gap by deleting/reinstalling/opening twice and accepting the result (2026-11-13).
- The owner confirmed the appearance and first-install timing on the real iPhone. Not verified: a standalone Release first install, a real Apple TV, the macOS window's visual feel, iPad, and haptics as an isolated check.

## ADR-016: CarPlay scene registration alongside the SwiftUI phone app

**Date:** 2026-11-13
**Status:** Accepted

### Context
P4.1 adds CarPlay to the existing iOS app. The phone uses the SwiftUI `App` lifecycle; CarPlay needs its own scene role
and system templates in the same process. The phone must still launch normally.

### Decision
- Declare `UIApplicationSceneManifest` explicitly in `project.yml`, with multiple scenes enabled and the
  `CPTemplateApplicationSceneSessionRoleApplication` role pointing to `CPTemplateApplicationScene` and
  `$(PRODUCT_MODULE_NAME).CarPlaySceneDelegate`. Remove the generated-manifest setting. Add the audio entitlement
  only to the iOS target; JellyCore, tvOS and macOS do not import CarPlay.
- Use `UIApplicationDelegateAdaptor(JellyBeatAppDelegate.self)`. For `.carTemplateApplication`, return the named
  CarPlay configuration with its scene/delegate classes. For the phone, return a **new, unnamed configuration with
  no delegate class**, letting SwiftUI install its own delegate. **Do not return `connectingSceneSession.configuration`:**
  it can already contain SwiftUI's `AppSceneDelegate`, which SwiftUI wraps again. That first implementation crashed
  the real hosted app with recursive `AppSceneDelegate.responds(to:)`/scene connection calls before any test could run.
- The CarPlay delegate installs its root template before its connection callback returns, as required by
  [Apple's scene integration guide](https://developer.apple.com/documentation/carplay/displaying-content-in-carplay).
  It retains the interface controller while connected and releases it on disconnection. It creates no second player
  and does not stop playback or clear the phone queue when the display disconnects. No SwiftUI launch overlay is used
  on the car display. P4.1 used an initial `CPListTemplate`; P4.2 replaces it with the native tab bar described below.
  Browsing and playback handlers will use `AppEnvironment.shared`.

### Consequences
- **Xcode 27.2:** Device Hub's CarPlay Simulator requires a **physical iPhone over USB**; the virtual iPhone and network
  connection are unsupported. Select the phone in Device Hub and choose **Device > CarPlay Simulator**. This replaces
  the plan's old Simulator > I/O > External Displays instructions. See the
  [Xcode 27.2 release notes](https://developer.apple.com/documentation/xcode-release-notes/xcode-27_2-release-notes).
- The agent installed the signed app over the existing phone app, saw its icon and opened the initial template in
  CarPlay Simulator; the owner also confirmed that it appeared and opened. This verifies registration, not browsing,
  CarPlay playback, cold playback while locked, or a real car/head unit.
- Hosted tests verify the built manifest's role and runtime delegate class, the CarPlay configuration and the phone's
  delegate-free configuration. Clearing the CarPlay delegate in a mutation made its test fail (40 tests ran, 39 passed,
  1 failed); the implementation was restored. Phone UI regression tests also exercise the real SwiftUI scene wiring.

- Startup verification: the real phone's cold reopen without the debugger starts the phone animation at **287 ms**
  and ends at **1843 ms**, while CarPlay remains connected. Simulator fresh installs showed a **1.3 s additional
  wait before the first frame** (animation begins at 1699–1823 ms; no animation-frame gap above 100 ms). The location
  of that simulator-only cost remains unknown: temporary probes removing the adaptor, simulated entitlement, or
  CarPlay manifest entry did not remove it. None of those probes or build overrides was retained. Do not confuse this
  measurement with a device freeze or claim it was fixed; a fresh physical reinstall after P4.1 was not measured.

### P4.2: Tab bar and platform limits
- The root is a `CPTabBarTemplate` with Home, Library, Playlists and Search in that priority order. Each is a distinct
  `CPListTemplate`, created once per connection with its title and SF Symbol. The system manages each tab's navigation
  hierarchy, as described in [Apple's tab-bar documentation](https://developer.apple.com/documentation/carplay/cptabbartemplate).
  Selecting a tab does not rebuild the app's template graph.
- `CarPlayTab` in JellyCore is a plain, UI-free destination policy. The iOS factory supplies the runtime
  `CPTabBarTemplate.maximumTabCount`; a smaller capacity keeps the highest-priority destinations. A zero/invalid
  capacity falls back to a single list root instead of constructing an empty tab bar. Titles, icons and framework
  types remain in `iOS/CarPlay/CarPlayTemplates.swift`.
- P4.2 provides navigation between the empty roots only. Home content is P4.3; library, playlist/search content and
  playback follow in the browsing/playback tasks. The shell does not create services or another player.

- The agent selected all four tabs and returned to Home on the USB-connected iPhone; the owner confirmed that all four
  switch correctly (2026-11-13). The full iOS app suite passed 101/101 cases; the capacity mutation failed its package
  test and 2 hosted tests before restoration. Populated navigation stacks and server-backed content remain future work.

## ADR-017: CarPlay Home shares account data, covers and playback dispatch

**Date:** 2026-11-13
**Status:** Accepted

### Context
P4.3 fills the Home tab without creating another music player or duplicating the phone's request resolution.
A connected car display can outlive a phone view or an account, and its callbacks can arrive after disconnect.

### Decision
- Move `PlaybackRequest`/`EnqueueSource` to JellyCore. `PlaybackRequest.perform` resolves collection reads and then
  rechecks cancellation and account ownership before touching the supplied engine. The phone and CarPlay call
  `AppEnvironment.play`, which uses the process's one engine and rejects a slow replacing request superseded by a
  newer play request on either surface. Album selections load every album page and start it; queue actions retain
  their existing append/play-next semantics. Artist mixes retain the artist's own opening song and deduplicate it.
- Reuse `AppEnvironment.homeModel(for:)`, including its per-account cached snapshot, stale refresh and partial-error
  preservation. JellyCore's pure `CarPlayHomeShelf` projects recent songs, mixes and favorites in that priority order,
  removes empty shelves before clipping to the runtime section, row and image limits.
- Own one `CarPlayHomeController` per connection. Observation follows auth and Home changes, updating only the
  existing Home list's sections. Disconnect cancels presentation/selection tasks, without invalidating the shared
  Home model or stopping the player. Session/lifetime guards reject old handlers and late results. Each image handler
  captures its displayed entries, never an index into a newer feed; its completion is consumed exactly once.
- Use native [`CPListImageRowItem`](https://developer.apple.com/documentation/carplay/cplistimagerowitem) cover rows.
  iOS 26+ uses [`CPListImageRowItemCardElement`](https://developer.apple.com/documentation/carplay/cplistimagerowitemcardelement)
  with titles; iOS 18–25 uses the legacy images/titles API, which is deprecated and no longer supported on 26+.
  Covers load at the car display's scale and are updated asynchronously, using the phone's existing bounded decoded
  cache through `ArtworkImageStore.uiImage`. Placeholder covers remain usable when an image is unavailable.
- All system-facing CarPlay handlers are explicitly `@Sendable` and hop to the main actor. Extend the source-rule
  test to `iOS/CarPlay`. The imported completion block lacks Sendable annotation; a locked, single-use wrapper
  transfers its invocation to the selection task, including rejection, cancellation, empty and failure paths.

### Consequences
- Home has signed-out, loading, empty and retry states. Cached shelves remain playable during a failed refresh;
  failed selections show a generic alert without disclosing server URLs or tokens. Opening Home never starts audio.
- No custom Now Playing page or automatic push is added here (P4.5). Library/Playlists/Search content and resilience
  testing of locked cold launches, network transitions and expired tokens remain P4.4–P4.6.
- Hosted tests inspect actual list/card templates and invoke image handlers; package tests cover clipping and request
  dispatch. Final device/server acceptance still needs the owner's CarPlay check, recorded in `PLAN.md`.
- Owner check 2026-11-13: screenshots of the CarPlay Simulator show the tab bar and the three shelves with their covers
  (Recently Played, Made for You, Favorites). The phone's Recently Added, Your artists and Explore your albums shelves are
  intentionally absent from CarPlay Home (the plan lists recent, mixes and favorites); adding two of them is an open
  question for the owner. Tapping to play and the failure alert are not yet confirmed on the device.

### Amendment 2026-11-13: all six shelves
- At the owner's request after seeing the first version, CarPlay Home shows every shelf of the phone's Home, in the
  phone's order: Recently Played, Recently Added, Favorites, Your Artists, Made for You, Explore Your Albums. The owner
  had confirmed on the CarPlay Simulator that the first three shelves show and that tapping plays.
- Tap targets: songs play themselves; albums play the whole album; artists of Favorites and Made for You start a mix that
  opens with the artist's own song; **Your Artists** plays the artist's most played songs through the new
  `PlaybackRequest.artist` (20 songs, replaces the queue like every start-playing request). A car list has no artist page
  to open; the artist drill-down (albums, then tracks) comes with the Library in P4.4.
- Sections are clipped to the runtime limits in priority order, so on a display that allows fewer sections the last
  shelves are the ones dropped.

## ADR-018: The CarPlay Library is read one page at a time and never exceeds the platform's row limit

**Date:** 2026-11-13
**Status:** Accepted

### Context
P4.4 shows the Library in the car. The owner's library has 108 artists, 619 albums and 7 752 songs; a car list may hold
only `CPListTemplate.maximumItemCount` rows (it depends on the display), has no scrolling index we can drive, and must
stay usable with a thumb or a knob.

### Decision
- **What is there:** the Library tab's root offers *Artists* and *Albums*. There is no Songs list (thousands of rows are not
  usable while driving) and no A to Z index (the phone has it). An artist's page offers *Most Played* (their top songs,
  `PlaybackRequest.artist`), *Start a Mix* (opens with their own song) and their albums; an album offers *Play Album*,
  *Shuffle* and its songs, and a tap on a song starts the **whole album from that song** (`.tracks` with the album's
  songs and the start index), not one song alone.
- **Paging is a pure rule in JellyCore** (`CarPlayPaging`), tested without CarPlay: a list that fits the limit is one page
  with no navigation rows; a longer one keeps two rows of the limit for *Previous Page* and *Next Page*, so a page and its
  navigation rows never exceed the limit. A request for a page that does not exist falls on the nearest one that does.
  Artists and Albums are server-paged (only the rows of the wanted page are requested; the first page is read with the
  whole limit so a short list is one request and is trimmed when the list turns out to need pages); an artist's page and an
  album's songs are small and are read whole and sliced.
- **Reading is one closure** (`CarPlayLibrary.page(list, page, maximumItems)`), so the CarPlay controller is tested with a
  fake server that answers in pages and that ignores cancellation like a real one.
- **One controller per connection** (`CarPlayLibraryController`), as for Home: injected session/library/play/push closures,
  a generation counter and a per-list revision so an old answer, an old cover or an old tap is dropped; an account change or
  sign-out on the phone empties the pushed lists and returns to the root; a disconnect cancels the presentation work and
  never touches the player; every handler is `@Sendable` and the imported completion block is called exactly once.
  Playback goes through `AppEnvironment.play`, the phone's path.
- **Covers** load after the rows are shown and are set on the item (`CPListItem.setImage`); rows without a cover (Play,
  Shuffle, Mix, page rows) use a symbol.

### Consequences
- The Playlists and Search tabs remain empty roots; they are proposed as P4.8 and P4.9.
- With a small `maximumItemCount` the 108 artists need many pages; an index by letter would help and is not built.
- The artist drill-down the Home deliberately lacks exists here.
- Not verified on a real display: how many rows it allows, and how the paging feels.

## ADR-019: CarPlay Now Playing: image buttons, an Up Next list by queue entry, and opening it when music starts

**Date:** 2026-11-13
**Status:** Accepted

### Context
P4.5 needs the car's Now Playing screen with shuffle, repeat and favorite, an "Up Next" list bound to the queue, and for it
to open when music starts from the car. The system already draws Now Playing from the information `NowPlayingService`
publishes to `MPNowPlayingInfoCenter`.

### Decision
- **Buttons are `CPNowPlayingImageButton`s, at most three** (the template allows five): Shuffle, Repeat and Favorite. The
  SDK documents that the system Shuffle and Repeat buttons take their selected state from what the app reports (the
  remote command center, which `RemoteCommandService` does not use for shuffle or repeat) and that only custom image
  buttons can show a custom selected state. Image buttons let the state come straight from `PlayerEngine`, where it can be
  tested: selected when shuffled / repeating, `repeat.1` for repeat-one, a filled heart for a favorite, disabled when
  nothing plays. The button list is rebuilt from `withObservationTracking` on the player, so the car follows the phone.
  Repeat cycles through `RepeatMode.cycled` (off, all, one), shared with the phone.
- **Favorite asks the server first** (`AppEnvironment.setFavorite`); the heart changes when the queue does, as on the phone.
- **Up Next** is a pushed `CPListTemplate` built by the pure `CarPlayUpNext.rows` (the entries after the current one, at
  most the display's list limit). A tap jumps to the **entry's queue id**, looked up when the row is tapped, so a queue that
  changed since the list was built never starts the wrong song; an entry that is gone is ignored. After a jump the list
  pops back to Now Playing.
- **Opening:** Home and Library selections call `present()` only when the request really started music; it pushes
  `CPNowPlayingTemplate.shared` unless it is already on top. A failed or empty selection shows the alert and stays on the
  list.
- **Lifetime:** one controller per connection, started and stopped by the scene delegate (the template's observer and
  buttons are removed on disconnect); it never owns the player or stops it. The observer protocol is Objective-C and its
  callbacks are not main-actor isolated, so the callback is `nonisolated` and hops to the main actor. Handlers are
  `@Sendable` and the source-rule scan watches `CPNowPlayingImageButton(`.

### Consequences
- The album/artist button, a Now Playing mode and Shuffle/Repeat on the lock screen (remote commands) are not built.
- Image buttons are recoloured by the system (the SDK asks for dark glyphs); how a selected one looks, and the timing of
  the automatic opening, are for the owner to see on the display.


## ADR-020: A rejected token ends the sign-in (P4.6)

### Context
A token the server revokes (device deleted in the dashboard, password change) made every request fail with 401 and the
apps only showed generic errors, on the phone and in the car, where nobody can sign in.

### Decision
- `AuthenticatedRequester` reports a 401 through `onUnauthorized(session)` (only 401; 403, 404, 5xx and offline are not
  expiry). `AppEnvironment` makes every client through `libraryClient(for:)` / the same handler so any screen notices.
- `sessionWasRejected` ignores a session that is no longer the current one; otherwise `endSession(expired: true)` does what
  a sign-out does but calls `AuthService.expireSession()` instead of asking the server (the token is dead), which keeps the
  reason in `sessionExpired` until the next sign-in.
- The phone's onboarding and CarPlay's Home/Library empty states say the sign-in expired and send the user to the iPhone.

### Consequences
- Reconnect auto-retry in CarPlay is not built; the Retry rows stay manual.
- A server that answers 401 for a reason other than a dead token would sign the user out.

## ADR-021: CarPlay Playlists uses the Library paging and playback path (P4.8)

**Date:** 2026-11-13
**Status:** Accepted

### Context
The owner approved filling the Playlists tab before the real-car test (P4.7). Library already handles account changes,
page limits, Retry, artwork and the shared player.

### Decision
- Add `.playlists` and `.playlist(Playlist)` to `CarPlayList`. Read playlists through the existing server-paged audio
  playlist query. Read songs through `playlistTracks`, retaining server order and repeated songs.
- Reuse `CarPlayLibraryController` with `rootList: .playlists`; its existing presenter fills the tab root directly.
  Playlist pages offer Play Playlist and Shuffle before the songs. A song starts the whole playlist at that occurrence's
  index, including when the same song appears twice. Empty playlists show the empty state without play controls.
- The same paging, artwork, Retry, selection completion, account guards and Now Playing hook apply to both tabs.
  Cancelling presenters also clears their visible rows and Retry buttons, so an ended account leaves no pushed content.

### Consequences
- Opening Playlists reads the first page but never starts audio. Songs are read in full before a playlist plays;
  offline playlist playback and playlist editing in the car remain outside this task.
- Physical display/server acceptance remains the owner's check; the real-car test stays deferred to P4.7.

## ADR-022: CarPlay Search opens a native keyboard on iOS 27, with bounded grouped results (P4.9)

**Date:** 2026-11-13
**Status:** Accepted

### Context
The owner approved filling Search before P4.7. The app supports iOS 18+, but search templates are governed by the app's
entitlement, not just the SDK availability of the class. The current [CarPlay Developer Guide](https://developer.apple.com/download/files/CarPlay-Developer-Guide.pdf)
(2026-10-13, p. 15) permits the Search template for **audio apps only on iOS 27+**; using unsupported templates throws
at runtime. Its tab-bar description (p. 26) permits Grid, Information, List and Point of Interest roots, not Search.

### Decision
- Keep the Search tab's `CPListTemplate` root. Its Search Music row pushes `CPSearchTemplate` on iOS 27+.
  On earlier systems the tab explains that search is available on the iPhone; no unsupported template is pushed.
  CarPlay owns the keyboard and any vehicle restrictions on its availability.
- Reuse `LibraryClient.search` (the same four concurrent queries as the phone, partial failures retained). The car owns
  its query state so typing does not change the phone's search. Debounce text updates by 300 ms; the Search key asks
  immediately and pushes a grouped results list. Inline keyboard results are flat, labelled by kind.
- `CarPlaySearch.sections` in JellyCore projects Songs, Albums, Artists and Playlists. Empty groups are removed first,
  then the section limit applies; distribute the total row allowance across the remaining groups before filling more
  rows, so a small display can still offer different kinds. Read both list limits at runtime. Covers load asynchronously.
- Every result starts the shared `AppEnvironment.play` path: one song, a whole album, an artist's most played songs,
  or the whole playlist. Add `PlaybackRequest.playlist` to resolve playlists without a second dispatcher. Successful
  starts open Now Playing; empty/failed starts show the existing generic alerts.
- One controller per connection observes the session. A query revision and connection/account generation reject late
  results, artwork and stale selections; all pending text and selection completions are consumed exactly once, including
  superseding, sign-out and disconnect. Delegate methods are main-actor isolated by the SDK; closure handlers are
  explicitly `@Sendable` and transfer only Sendable selection values to the main actor.

### Consequences
- Empty, failed and partial results have different states; failure and partial results offer Retry. No error displays
  server URLs or tokens. Search does not create a player, alter the phone search, or clear it on disconnect.
- Recent terms and dictation/Siri integration are not part of this task. The keyboard may be unavailable while driving.
- Template unit tests cannot verify the actual keyboard/presentation on a car display. Device Hub acceptance and the
  real-car test initially remained with the owner; P4.7 was subsequently accepted on 2026-11-14.

### P4.9 follow-up: vehicle keyboard restrictions (2026-11-13)
- The same [Apple guide](https://developer.apple.com/download/files/CarPlay-Developer-Guide.pdf), p. 51, explains that
  cars may restrict the keyboard and shorten lists while driving; iOS enforces these restrictions automatically.
  Restrictions come from the vehicle and are not a universal speed threshold. Observe `CPSessionConfiguration`,
  not GPS or an inferred moving/stationary state.
- `CarPlaySceneDelegate` retains a configuration per connection, reads the initial limits and forwards changes to
  Search. It removes the delegate on disconnect and rejects callbacks from an old configuration.
- While `.keyboard` is restricted, Search hides Search Music, says Keyboard unavailable, and rejects old keyboard
  entry taps/text/submit callbacks. If the native keyboard is on top, return to the Search root. Complete its pending
  callback once with no inline rows; a query already started can still fill the grouped results.
- Search Results remains accessible after a query, including during restrictions. Existing result selections, an
  authorized playback start and audio already playing are not cancelled by a restriction change. Removing the limit
  restores Search Music without clearing results. iOS handles any additional list shortening itself.
- No Siri/voice search fallback exists yet (Phase 7). Thus a vehicle that blocks its keyboard prevents new typed
  searches; Home, Library, Playlists and already found Search Results remain the available browsing routes.
- **Agent check on the signed physical iPhone (iPhone 16 Pro Max, iOS 27.2, USB, Device Hub):** installed the updated
  Debug build over the existing app, without LLDB. In Full mode, Search Music opened the native keyboard and a typed
  query returned real server results. Changing User Interface to Limited while the keyboard was open returned to
  Search with Keyboard unavailable and Search Results. Results opened with covers; tapping a song opened Now Playing
  and its timer advanced. Returning to Full preserved playback (timer advanced from 0:03 to 0:24); the entry Search Music
  reappeared alongside Search Results. The test song was paused at that point. The Playlists tab also loaded real
  playlists with covers/counts and a 35-song playlist's Play Playlist, Shuffle and songs. Further playlist visual tests
  were left to the owner at their request.
- This used the simulator's **Limited/Full** signal through a real iPhone; no actual moving car or head unit was tested.
  P4.7 was subsequently accepted by the owner on 2026-11-14; list truncation while moving is covered in the follow-up below.
- Final checks for this follow-up: iOS app **145/145** (87 hosted + 58 UI), macOS package **479/479**, signed-device,
  tvOS and macOS builds passed. The full iOS package run encountered CoreAudio output startup error 35 in two existing
  real-audio tests; after restarting that simulator, the isolated RealPlaybackTests run passed **3/3** in 13.9 s.
  The full package was not repeated; no assertions or audio implementation were changed.

### Owner real-car acceptance and interaction changes (2026-11-14)
- The owner reports good real-car tests (P4.7, P4.8, P4.9 accepted), and requests that selecting Search open its keyboard,
  and selecting an album/playlist immediately start the collection. These replace the previous extra confirmation lists.
- The tab-bar delegate activates Search. Await popping that tab to its root before pushing the keyboard, then recheck
  the account, connection, vehicle restriction and selected tab. Never push a keyboard onto a different tab after a rapid switch.
- Library album/playlist rows and albums on an artist page now dispatch `.album`/`.playlist` to the same playback path;
  their data-page APIs remain available, but tapping these collections no longer opens a song list in CarPlay.
- The owner's approximately 13 items while moving, with full lists while stopped, matches the documented vehicle-imposed
  automatic list shortening (guide p. 51). Apple does not promise that numeric cap. It is separate from our server paging;
  do not invent a hard-coded driving limit or circumvent the system restriction. Manet's implementation was not inspected.

## ADR-023: Native tvOS tabs consume the shared account services

**Date:** 2026-11-14
**Status:** Accepted

- Replace the signed-in TV placeholder/developer panel with a five-tab SwiftUI shell: Home, Library, Search, Now Playing,
  Settings. Each browsing tab has its own NavigationStack. UI and focus styling stay under tvOS/Features.
- TVContext supplies the existing HomeModel, sparse paged LibraryModel, SearchModel, DetailsProvider, settings and one
  PlayerEngine. AppEnvironment.play now also compiles for tvOS, preserving the same session/cancellation/request guards.
- Album/playlist/artist navigation on TV opens a detail page with Play/Shuffle, songs and artist albums/mix. Home shares
  all six phone shelves. Library reads on demand; Settings uses the existing quality/cache/sign-out paths.
- Playback errors are generic, never server/stream URLs. Sign-out invalidates the shared models; a session identity change
  destroys the TV navigation state. Physical Apple TV, Siri Remote, dictation and television layout remain owner checks.

### TV focus, playback and verification
- Native `.card` buttons/navigation links and focus sections adapt shared shelves to TV. Artwork and sparse page
  placeholders use fixed dimensions. The TV theme leaves the foreground to the system so focused light rows have
  contrasting labels; phone/Mac colours are unchanged.
- Now Playing observes the shared engine: transport/shuffle/repeat, favorite via the existing server-first callback,
  timeline left/right seeking in 10-second steps, and a queue sheet resolving stable entry IDs at selection time.
  Up/down leave the timeline. The shell handles the Siri Remote play/pause command on every tab.
- The existing retained NowPlayingService/SystemNowPlayingPublisher and RemoteCommandService already publish title,
  artwork, position and playback state on tvOS. The new shell uses their engine; no parallel publication path is needed.
  A real Apple TV Control Center remains an owner acceptance check.
- Search uses native `.searchable`/submit and the same per-account SearchModel (debounce, cancellation, recents,
  grouped results and retry). Native keyboard/dictation availability is system-owned; dictation was not tested on hardware.
- A DEBUG-only TV fixture avoids AppEnvironment/auth/network/reporting and uses one silent player plus local artwork.
  The TV scheme includes XCUIRemote tests for all five tabs, album detail/playback, Search results, transport, timeline
  seeking and queue selection. Fixtures prove UI wiring, not real Jellyfin streaming or system Control Center.
- Optional Top Shelf is deferred. Real Apple TV layout, streaming, dictation and system playback controls are listed
  explicitly in the owner checklist; built tasks stay waiting for those checks.

## ADR-024: Mac shell and persistent player share the process engine (P8.1)

**Date:** 2026-11-14
**Status:** Accepted

- At the owner's request, defer Phases 6/7 and implement P8.1 before further work. Replace the Mac Hello screen with
  a native NavigationSplitView: Home, Search, Library (Albums, Artists, Tracks, Genres, Favorites) and Playlists.
  Each window owns its navigation selection; the process retains the existing AppEnvironment and one PlayerEngine.
- The bottom player is a sibling of the split view, so sidebar/detail navigation and collapsing the sidebar cannot
  replace or cover it. Default content size is 1100×720; minimum content size is 900×600, enforced by SwiftUI's
  contentMinSize window resizability. Long track metadata truncates within its column and has a full-text help label.
- Bind transport, shuffle/repeat, timeline and queue state directly to the engine. The queue toggle opens a read-only
  popover; the editable inspector and expanded player remain P8.3. New track/session identity resets the scrubber.
  Scene inactivity flushes the existing queue persister; closing a window does not stop or create another player.
- P8.1 needs app-local volume. PlaybackBackend exposes gain, AVQueuePlayerBackend forwards it to AVQueuePlayer.volume,
  and PlayerEngine owns observable Double volume with a finite-value guard and 0…1 clamp. Gain survives track changes
  and stops for the process; it is not system volume and is not added to saved playback state. Silent/fake backends
  implement the same property. This adds no UI/platform imports to JellyCore.
- Route content is scaffolding in P8.1. Real Home/Library/Search/detail browsing remains P8.2, login/Settings P8.5,
  global shortcuts/media keys and Mac output changes P8.4. The normal app does not show fictional catalog data.
- DEBUG-only --ui-testing-mac builds an isolated local/silent graph, with --empty-queue and --long-title variants.
  It never creates AppEnvironment, authenticates, requests streams or reports plays. --minimum-window applies the
  actual NSWindow.minSize after attachment (defaultSize alone can be overridden by native window restoration).
  --window-diagnostics logs geometry only. Release always uses the live graph.
  The native Mac UI target includes checks for all routes, persistent transport, seeking/volume, queue visibility,
  empty state and minimum window geometry. It compiles, but this machine could not enable XCTest automation
  (DevToolsSecurity reports Developer mode disabled): no Mac UI test executed. Direct native UI checks are recorded
  separately in PLAN. Real Mac server streaming is not an acceptance claim of the fixture.

## ADR-025: CarPlay browsing adapts to changing vehicle list capacity

**Date:** 2026-11-14
**Status:** Accepted

- The owner requests restoring album/playlist song browsing, keeping automatic Search activation, and a usable route
  beyond the shortened lists reported while moving. Library albums, artist albums and playlists again open their song
  pages (Play/Shuffle/songs); Home and Search keep their pre-existing quick-play actions.
- Apple's [maximumItemCount documentation](https://developer.apple.com/documentation/carplay/cplisttemplate/maximumitemcount)
  says capacity depends on vehicle UI limits. Our Library controller incorrectly captured this value at connection;
  only Search consumed the scene's subsequent limit notifications. This was an app adaptation gap, in addition to the
  genuine platform restriction. A physical trace of the owner's exact approximately 13-row limit was not collected.
- Read capacity for each request and recheck it before rendering. Forward initial/changed CPSessionConfiguration limits
  to Library and Playlists as well as Search. Re-page on list-limit/capacity changes; reset to page zero because page
  numbers represent different windows at a different capacity. Cancel obsolete data/artwork tasks, not playback.
- Keep existing inline page rows and add Previous/Next CPBarButtons outside the list's row allowance. A stale page
  action checks its presenter revision. No hard-coded 13-item cap, custom UI, speed/GPS inference, extra navigation
  depth, or attempt to disable a vehicle restriction is introduced. A factory tests the same page actions without
  private CarPlay selectors (CPBarButton does not expose its system callback).
- Three new hosted cases exercise 40→13→40, starting limited then expanding playlists/song pages, and a capacity change
  during an uncancellable response. The header navigation reaches every fixture artist exactly once. Freezing capacity
  back at connection made all three fail (92 hosted cases ran, 3 failed); restoring direct album play made the package
  browse tests fail. Both mutations were restored before final regression: iOS app **150/150** (92 hosted + 58 UI), package **482 macOS** and **491 iOS cases (482 passed, 9 live skipped)**, TV/Mac builds passed.
- Subsequent owner report: header buttons are absent on the head unit; Normal mode restores all entries. The exact
  reported vehicle capacity remains untraced. ADR-026 supersedes reliance on header controls and implements A–Z/Siri at
  the owner's explicit request. Research and primary sources: [CARPLAY-LIMITS.md](CARPLAY-LIMITS.md).

### Mac icon follow-up (ADR-014 / P8.1, 2026-11-14)
- The owner accepts the Mac appearance, delegates the silent preview to the agent, and requests the same icon artwork
  as the other platforms because the existing Mac raster has a white border. Corner-pixel inspection confirmed the
  old PNG was opaque white outside its inset rounded square.
- Reuse the iOS full-bleed 1024 PNG byte-for-byte and derive every Mac asset size from it. The Mac SVG mirrors that
  artwork. The newly built ICNS was inspected and has a graphite background to the edge; launch animation drawing,
  clock and launch-screen assets are unchanged.
- The requested direct silent preview passed navigation through all eight destinations with Low Tide retained at 1:30,
  volume 30%, shuffle/repeat, next to Glass Tides, previous to Low Tide, queue open/close and pause at the native minimum.
  This uses local fixtures and does not claim real Mac server/audio testing. The owner confirms checklist item 4 is OK.

## ADR-026: In-list CarPlay index and in-app Siri media playback

**Date:** 2026-11-14
**Status:** Accepted; physical voice/head-unit acceptance pending

- The owner reports that header Previous/Next do not appear on their head unit, while Normal mode restores the full
  catalog. They explicitly request A–Z and Siri; this authorizes the media-intent part of the otherwise deferred Siri
  backlog. Original P4.1–P4.9 functionality is accepted. Record this follow-up as P4.10.
- Add Artists A–Z and Albums A–Z to Library. Ten short groups cover `#` and A–Z; choosing a group/letter replaces the
  same CPListTemplate's content. Artist → album → songs → Now Playing therefore retains the existing depth budget.
  The pure Core policy uses the existing server alphabetical offsets, rather than reclassifying display names or
  downloading the whole catalog. The final Z window includes names sorting beyond Z. Empty letters keep an index
  return row. Small capacities page the group menu too.
- While CPSessionConfiguration restricts `.lists`, use a conservative presentation budget of 12 rows, bounded by any
  smaller native maximum. This is an app page-size choice, not a universal vehicle limit. Put inline Previous/Next
  before content in restricted mode. Native capacity remains authoritative in Normal mode; header buttons are optional.
  Limit changes restart at page zero and cancel obsolete presentation work, without stopping audio. No speed/location
  inference or attempt to disable CarPlay restrictions is added. Replaced-list callbacks also check presenter revision.
- Follow Apple's [in-app SiriKit configuration](https://developer.apple.com/documentation/xcode/configuring-siri-support)
  and [UIApplicationDelegate dispatch](https://developer.apple.com/documentation/uikit/uiapplicationdelegate/application(_:handlerfor:)).
  Advertise INPlayMediaIntent in the iOS Info.plist, add Siri entitlement/usage text and retain a lazy handler in the
  existing multi-scene app delegate. An Intents extension would need another process and credential-sharing design;
  in-app handling reuses AppEnvironment's authenticated client and single player. No new app dependency is added.
- System-facing methods are nonisolated async methods. They snapshot incoming intent parameters into Sendable values
  before hopping to the main actor. Resolution/confirmation never start audio. Named songs, albums, artists and
  playlists resolve through the shared search; exact names take precedence, accents/punctuation are normalized,
  artist/album qualifiers narrow matches and duplicate names remain choices for Siri (at most five). Unsupported
  genre/mood/speed/queue-insertion requests fail rather than silently changing meaning. Search is bounded to 20
  candidates per kind; this is not an offline or exhaustive voice catalog index.
- Resolved selections have bounded, opaque, temporary identifiers tied to the exact UserSession; no token or server
  address is placed in an intent identifier. Sign-out/account changes, cancellation and newer Siri requests prevent
  obsolete playback. Snapshot AppEnvironment's play-request revision before name resolution, reject a changed revision
  afterwards and pass it to an atomic expected-revision check at playback dispatch. A newer phone/CarPlay selection
  therefore wins even while Siri is still looking up a name; the existing generation check protects collection loads
  after dispatch. Albums/playlists
  load their complete songs; artist requests use the existing Most Played route. A shared shuffled-collection
  PlaybackRequest chooses the initial shuffled song correctly.
  Nameless Play resumes an existing queue. A phone Settings button requests Siri permission on user action only.
- The Library root offers CarPlay's native assistant cell. Siri's voice recognition and head-unit presentation remain
  system-controlled. Spotlight indexing, interaction donations and other backlog features stay deferred.
- Tests cover matching, ambiguity, qualifiers, intent callbacks/dispatch, account changes, supersession, full shuffled
  queues, all alphabet windows and template replacement/paging. Fault injection caught dropped letter rows, removed
  media-kind filtering, disabled shuffle, broken index replacement, oversized restricted pages and stale-account play.
  Removing the early shared-revision guard also failed its dedicated regression case (3 issues). All mutations were
  restored; final hosted tests passed 103/103, following a full 160/160 app run before that internal guard. The 58 UI
  cases were not repeated after the guard; final platform/device builds passed. Other regression totals are in PLAN.
  Signed iPhone app/profile both contain
  Siri and CarPlay Audio. The physical voice/head-unit check is still the owner's, not an automated acceptance claim.

## ADR-027: Neutral TV controls, an unclipped timeline and native layered branding

**Date:** 2026-11-14
**Status:** Accepted; physical visual acceptance pending

- The owner accepts the physical TV's functionality and reports excessive green, clipped seek content and a missing
  Home-screen icon. Preserve that acceptance and track only the new visual follow-up as P5.7.
- TV's default tint is neutral text. Shuffle/repeat use green when active, favorites may use gold and progress retains
  the brand accent. Native focused rows keep contrasting system foregrounds. iPhone/Mac colors are unchanged.
- The timeline is a plain focusable Button with its own rounded graphite/light focused surface and minimum height of
  150 points, allowing the linear bar, both times and the seek hint to fit. Its remote commands and accessibility
  position label still use the same engine. Reviewed full-screen screenshots show focused/unfocused content and a long
  title without seek clipping. Forcing its height down to 40 produced a 70-point accessibility frame and failed the
  UI regression assertion; the mutation was restored. Final XCUIRemote coverage passes all five existing cases.
- Add a tvOS AppIcon brand asset and select it in project.yml. Apple's [layered-icon guidance](https://developer.apple.com/design/human-interface-guidelines/app-icons)
  calls for native image-stack layers: use an opaque full-bleed background and a transparent foreground from the
  project's existing SVG, at 400×240 (1x/2x) and 1280×768 for the store. Static Top Shelf branding accompanies the brand
  asset; it does not add the optional dynamic Top Shelf extension. The system applies its own corner/parallax effects.
- `scripts/render-tv-icons.py` regenerates these PNGs with the already available optional development tool
  `rsvg-convert`; there is no new runtime/package dependency or AI-generated replacement logo. Transparency, dimensions,
  rendered composition, compiled icon metadata, simulator and signed physical TV builds were verified. Physical
  Home-screen appearance and the revised colors/timeline remain owner checks. Startup timing is recorded in PLAN.

### Mac icon cache check (ADR-014 / P8.1, 2026-11-14)

The owner still sees a white Dock frame. The current source PNGs and compiled ICNS are already the shared artwork.
A fresh NSWorkspace icon lookup for the built Mac bundle was rendered and inspected: it has the correct dark artwork,
with the system's normal edge treatment, not the previous thick white frame. Neither /Applications nor ~/Applications
contains another JellyBeat copy; there was no pinned JellyBeat item in the inspected Dock preferences. The built bundle
was touched/re-registered with Launch Services and the silent preview reopened, without clearing global caches or
changing user data. An older/cached Dock rendering is the likely explanation; the owner's Dock image was not directly
recaptured. The checklist explains a full quit/current-build relaunch and re-adding a stale pinned item if necessary.


### P4.10 presentation follow-up (2026-11-14)

- The owner accepts A–Z/paging in CarPlay Simulator and the corrected Mac icon. Siri voice is explicitly deferred to
  their next real-car test; this does not reopen accepted browsing or unrelated phases.
- The previous Siri configuration explicitly used `.bottom` and was only applied after the Library-only branch;
  Playlists returned before it. Share a `.top`/`.always`/`.playMedia` policy across Library, Playlists and Search roots
  and Search Results. Reapply it on vehicle-limit updates; remove it on sign-out/disconnect. The native keyboard keeps
  automatic activation and is not modified with an unsupported assistant cell. Apple's
  [assistant position API](https://developer.apple.com/documentation/carplay/cplistitem/assistantcellposition)
  exposes the top/bottom choice; the system still owns the cell's text and rendering.
- Replace A–Z's wide textformat.abc glyph with list.bullet. Fix the underlying placeholder renderer to fit both width
  and height while preserving aspect ratio; the previous calculation forced wide symbols into a square. Rendered-pixel
  tests compare source/displayed glyph proportions for wide, list and narrow symbols. Controller tests cover repeated
  Limited/Normal changes, both Library/Playlists roots, Search/Results with and without keyboard support, and sign-out.
- Forcing square glyphs and a bottom assistant made the hosted regression fail (106 cases ran, 36 issues). Both
  mutations were restored; the final iOS app run passed 164/164 (106 hosted + 58 UI), with full evidence in PLAN. Native placement and the new icon appearance remain
  a short owner presentation check; voice acceptance remains the real-car check.

### P5.7 presentation cleanup (2026-11-14)

- Remove only root navigationTitle values duplicating Home/Library/Search/Now Playing/Settings tab labels. Drill-down
  titles remain. Remove the visible seek instruction and normal Playing/Paused caption, retaining useful buffering
  and error messages. Keep the seek instruction as an accessibility hint.
- The timeline's minimum height is now 112 points: it holds a bar and the two times rather than the previous three-row
  content. Update the height regression to that intended layout. Remote play/pause assertions now observe the actual
  button's Play/Pause label instead of the removed status text, retaining engine-state verification. Removing the
  shell's hardware play/pause handler failed that adapted test; it was restored before the full five-case TV run passed.
- Capture every tab root and the focused timeline. Reviewed screenshots of all five tab roots and the focused timeline show
  no duplicated navigation heading or normal status/instruction, with both seek times intact. Fresh simulator startup
  before/after is recorded in PLAN. Physical presentation remains an owner check; no new playback service is introduced.

### Mac icon acceptance (2026-11-14)

The owner confirms that the Mac icon is now OK. The prior icon/cache follow-up is closed.

### P4.10 empty Search follow-up (2026-11-14)

The owner accepts the TV cleanup and CarPlay icon/placement changes except Search with a restricted keyboard.
A signed-in Search root with no previous query had zero list items. Apple's
[empty-view API](https://developer.apple.com/documentation/carplay/cplisttemplate/emptyviewtitlevariants)
shows a separate empty view in that state, obscuring the native assistant despite its configuration.
Keep a disabled informational row in signed-in empty/error Search lists so the native assistant has a list to occupy.
No fake Siri button or unsupported keyboard customization is added. Signed-out lists still remove the assistant.
The hosted suite passes 107 cases; restoring the zero-item restricted root failed both the existing keyboard-limit
case and the new repeated Limited/Normal regression. Native head-unit visibility and Siri voice remain owner checks.

## ADR-028: Native Mac account and browsing surfaces

**Date:** 2026-11-14
**Status:** Accepted; owner Mac server acceptance pending

Use shared onboarding and the existing process-wide AppEnvironment on Mac. Keychain authentication, streaming quality,
account rejection, playback reporting and queue persistence keep the same services. Add a native Settings scene,
using the existing stream-quality store; Mac uses the Wi-Fi/Ethernet choice. Do not create another player per window.
The silent DEBUG fixture stays isolated from authentication, real streams and reports. Existing Mac icons are retained.

### Mac content (P8.2)

Mac views reuse HomeModel, LibraryModel/PagedList, SearchModel and DetailsProvider. Albums/playlists navigate to
complete song lists before Play/Shuffle. The native Table represents every server position, including unloaded or
malformed rows; visible rows request bounded pages. Column sorting changes the server query (Artist/Album/Runtime/
IsFavoriteOrLiked, then Name) across the whole catalog. Existing phone sort menus keep their current choices.
Each window has presentation state but shares AppEnvironment's player and account models. Async playback goes through
the same account/revision gate as phone/CarPlay; stale UI errors are suppressed after replacement/window closure.
The DEBUG fixture adds 12,000 fictional songs and never opens a stream. Hosted Mac tests run in an empty host scene
when XCTestConfigurationFilePath is set, avoiding the owner's authentication/player graph.

### Mac queue and expanded player (P8.3)

Replace the read-only popover with a native trailing inspector. Actions resolve QueueItem UUIDs at execution time,
so identical songs and intervening edits do not remove/move another occurrence. Drag payloads contain only a UUID
with an app prefix; reject malformed, foreign/stale, multiple and no-op drops. Context menus also expose Move Up/Down,
Play and Remove for keyboard access. The footer artwork opens an expanded sheet with the same player, controls and
favorite mutation. Toggling the queue from that sheet returns to the inspector. No second backend or playback timer.
Hosted Mac coverage exercises duplicate occurrences, preserving the playing entry, stale IDs and drop rejection.

### Expansion verification limits

The owner accepts the prior TV cleanup. Mac P8.2/P8.3/P8.5 are implemented, but real-server/visual acceptance remains
pending. The full iOS app regression passes 165 cases; Mac hosted state/queue tests and non-audio package checks pass.
The unchanged local-file real-audio integration tests fail on Mac and iOS Simulator, with HAL StartIO error 35 and
timeouts. Do not infer successful Mac streaming from a silent fixture or hide that failure with a filtered green run.
Native computer-use cannot find windows in the current desktop session, and the physical phone is unavailable.
The current checklist and PLAN record these boundaries rather than claiming physical/visual acceptance.

### Siri music-provider registration correction (P4.10)

The owner's first voice test rejects JellyBeat despite Siri authorization. The app declares INPlayMediaIntent but
omits INSupportedMediaCategories. Apple's
[app-level category reference](https://developer.apple.com/documentation/bundleresources/information-property-list/insupportedmediacategories)
requires supported media categories for Siri playback discovery. Register INMediaCategoryMusic at the app root in
project.yml; XcodeGen regenerates Info.plist. In-app handling on iOS 14+ remains supported by Apple's
[configuration guide](https://developer.apple.com/documentation/xcode/configuring-siri-support), so an extension and
shared credentials are unnecessary for this correction. A compiled-app metadata assertion reproduces the missing
category, then passes after the fix; previous tests covered intent dispatch but missed music-provider discovery.
The missing declaration is a concrete defect consistent with the symptom, not proof that physical Siri now succeeds.

## ADR-029: Mac commands and focused playback

**Date:** 2026-11-14
**Status:** Accepted; native keyboard/media-key acceptance pending

Use SwiftUI Commands and focused scene values for Search, playback, volume, queue and expanded Now Playing. Cmd-F
returns to Search and requests focus again; Cmd-arrows are disabled while editing a text field. Unmodified Space is
a key-down handler in the music view, not a global menu key equivalent that would consume text-field spaces. A
weak active-workspace reference handles presentation; the fallback keeps only the existing engine alive after the
last window closes. Existing process-wide remote/Now Playing services remain the media-key/Control Center path.
The DEBUG preview uses one shared silent graph across windows. Optional MenuBarExtra is not added. Tests exercise
transport and menu actions, window release, repeated search focus and text-edit protection. Native UI verification
is pending because the current desktop session does not expose Xcode/JellyBeat windows to computer-use.

## ADR-030: Scoped Mac drag actions and per-window restoration

**Date:** 2026-11-14
**Status:** Accepted; native gesture/VoiceOver acceptance pending

- Add a private music-selection transfer type. Only opaque process-local UUID handles go on the pasteboard; metadata,
  server addresses and tokens do not. Track exports use an own-process NSItemProvider data representation and an
  explicitly Sendable callback. Registry entries expire, are single-use and require the originating and destination
  account to remain current. Queue transfers resolve occurrence UUIDs against the current queue.
- Dragging a table cell carries the whole selection. PagedList.items(at:) groups selected server positions and fetches
  unloaded pages without collapsing duplicate songs or malformed slots. A shared librarySelection PlaybackRequest
  reserves AppEnvironment's playback revision before asynchronous loading, so a newer selection on another surface
  still wins. Server sorting remains authoritative; loaded rows are never locally sorted as a partial catalog.
- Drops append or insert before a stable queue target, or add to a playlist. The Playlists sidebar opens a paged
  picker for a drop; real playlist cards/headers are direct targets. The picker offers creation and reads every page,
  rather than depending on the older editor's first-200 playlist helper. Existing core writes chunk large additions.
  No remote write is retried automatically. Successful writes invalidate playlist-list caches while other lists keep
  their position, and open playlist details refresh.
- Music and Queue menus expose the context actions to the keyboard. Music items have explicit focus/Return activation,
  VoiceOver actions and favorite state; queue rows support arrows, Return, Delete and move/remove accessibility
  actions. Space keeps its transport meaning. Native Accessibility announcements report completed edits.
- SceneStorage saves each window's sidebar destination, detail route, queue panel, sidebar visibility and sorts,
  versioned and tied to server/user identity. Reject another account or malformed/oversized state; sign-out clears
  active saved state and drag handles. Credentials and audio queues are excluded. Queue/position persistence remains
  the existing shared service; restoring navigation never starts audio. Native frame/window restoration follows the
  system's automatic policy. The deterministic silent fixture opts out unless --restore-mac-state is supplied.
- Tests cover actual NSItemProvider bytes, duplicate queue insertion, scope/expiry/single-use, logout during a playlist
  load, playlist mutation/cache behavior, sparse multi-selection and account-safe state round trips. Runtime Siri
  checks also confirm all three Objective-C selectors are present, in addition to music-provider registration.

### Final verification and owner voice example

The full app regression passes 165 iOS cases; final Mac hosted coverage is 18/18 and core coverage is 489 macOS /
498 iOS cases (489 passed, 9 opt-in live skipped). Local-file audio passes on both platforms in this run. The owner
clarifies the failed voice request was “Tocar Anthrax”. A final 108-case hosted run covers that parsed artist name as
artist/music/unknown types; disabling artist support failed its regression, then restored tests passed. Runtime checks
confirm the Objective-C resolve/confirm/handle selectors. The corrected signed build is installed on the iPhone;
physical Siri parsing/routing is still unverified. Native Mac gestures/VoiceOver/visual acceptance remains pending.

## ADR-031: Account-scoped background audio downloads (P6.1)

**Date:** 2026-11-14. **Status:** Accepted; physical/background acceptance pending.

Use one process-owned `DownloadManager` on iOS and a stable background URLSession identifier. Its nonisolated delegate moves temporary files before returning and feeds an ordered event stream to the main-actor model. Background completion waits for audio validation and the atomic manifest update. The manifest contains domain metadata and generated filenames, never authenticated URLs or headers. Account folders use a SHA-256 server/account key; signing out cancels outstanding work and removes the in-memory catalog. Completed files remain partitioned for the same account's next sign-in. Audio and manifests are excluded from backup and protected until first unlock.

Download original supported containers, otherwise a finite progressive MP3 from Jellyfin (not an HLS playlist). Validate playable audio before publishing a local URL. Limit active jobs to three, default to Wi-Fi, expose cancellation and explicit retry, reconcile saved attempts with the OS session on relaunch, and ignore late callbacks from old attempts. User force-quit is subject to Apple's background-session cancellation policy; reopening reconciles unfinished jobs. Server transcoding, long background transfers, locked-device delivery and disk exhaustion require owner tests.

## ADR-032: SwiftData metadata repository and incremental reconciliation (P6.3)

**Date:** 2026-11-14. **Status:** Accepted; real-server acceptance pending.

Keep UI-free domain values in SwiftData behind a ModelActor created off the main actor. A SHA-256 account scope partitions every query, catalog row and sync watermark. No managed object/context crosses executors; no authenticated URL or credential is cached. iOS/macOS use Application Support, TV uses purgeable Caches. Reuse the existing Home snapshot independently. The repository wraps a raw LibraryClient, serves complete cached catalogs and saved detail/search values, and refreshes stale query values in the background. In-memory sorted catalogs are bounded to eight content variants; persisted query/page categories are bounded to 256 entries each.

Sync paged tracks/albums with separate `MinDateLastSaved` and `MinDateLastSavedForUser` queries, merging their results with five seconds of overlap. The [Jellyfin Items controller](https://github.com/jellyfin/jellyfin/blob/master/Jellyfin.Api/Controllers/ItemsController.cs) supports both filters; its Artists controller does not. Album artists, genres and playlists therefore use complete scans. Commit each kind's completed scan and watermark together; a failed/interrupted scan neither prunes that kind nor advances its watermark. Incremental scans retain unchanged items. Reconcile completely on the next synchronization when the last full scan is at least a day old, and on the explicit Settings action, to discover deletions; OS-scheduled daily execution is not promised. A rejected incremental filter falls back to full scans. Server/device clock skew outside the overlap and servers silently ignoring filters still need live acceptance; periodic/manual full reconciliation provides recovery.

Sign-out deactivates the repository; account-owned callbacks reject late results. Clearing metadata rejects older fetches, cancels sync and preserves downloaded audio. Accepted favorite changes update cached catalog values; playlist writes invalidate cached queries and playlist catalog state. Previously visited details remain useful offline. Offline cached metadata does not imply an audio file exists; only Downloads and the local-file resolver promise offline audio. First use without a completed sync or cached page still needs the server.

## ADR-033: Bounded retry and shared recovery notices (P6.4)

**Date:** 2026-11-14. **Status:** Accepted; physical/server failure acceptance pending.

Retry transient GET/HEAD failures at most twice, after 300 ms and 1 s. Respect short Retry-After cooldowns; stop automatic retry for cooldowns over five seconds rather than retrying early. Never retry cancellation, rejected credentials, certificate failures or arbitrary playlist writes. Downloads use the same bounded policy for transient HTTP/network failures, with explicit Retry after exhaustion and attempt identities guarding delayed work. Changing cellular permission restarts active attempts with the new request policy.

Playback reports retain serial start/progress/stop order and reuse the play-session identifier on bounded retry. A stopped/failed account cannot send newly dequeued reports with a later account's token. Logout waits at most three seconds for reporting, then continues; queued clients reject further work once their original session is no longer current. Reports are not a durable offline outbox: exhausted failures and plays made while offline may not reach Jellyfin or count as listens. Delivery after an ambiguous network failure cannot promise exactly-once server accounting. These limits are explicit rather than claiming full offline history synchronization.

Use `NoticeCenter` and the shared accessible banner for global playback, sync, offline and storage failures, retaining native inline retry/confirmation toasts where the action occurred. Error presentation never includes raw NSError text (which can contain an authenticated URL). A monotonic player failure event survives successful skip-to-next so a failed track does not silently disappear. Retry actions recheck account/request ownership. Existing CarPlay template alerts remain native.

## ADR-034: Accessible offline and recovery surfaces (P6.5)

**Date:** 2026-11-14. **Status:** Accepted; device/screen-reader acceptance pending.

Keep accepted normal-size layouts, but let accessibility-size library rows/cards wrap and grow. Preserve fixed scaled
row heights for normal-size A–Z accuracy. At large text sizes or compact height, Now Playing scrolls its artwork/metadata and keeps transport controls visible; explicitly pass the text-size environment into its presentation.
Collection actions fall back to a vertical layout. Queue and download actions have named accessibility alternatives
to dragging/swiping. The existing A–Z strip remains one adjustable control. Images stay decorative when a parent
provides the title. Current playback has a waveform/pause indicator as well as color.

Use dark `Theme.onAccent` text on solid green controls. Hosted tests calculate sRGB contrast from the actual resolved
SwiftUI colors and require 4.5:1 for normal text on every opaque surface and on the accent. Notice/toast announcements
use AccessibilityNotification, with longer toast visibility for VoiceOver and reduced motion where appropriate.
Native TV focus styling and the existing neutral palette remain. Additional translations are outside the Phase 6
accessibility acceptance criteria; documentation remains English.

Silent download fixtures exercise real UI progress/cancel/retry/removal and completed-download navigation without a
server, OS background session or audible playback. UI audits cover descriptions/traits at the largest text size and
contrast/text clipping on the empty Downloads screen. They do not prove all-screen speech, every text-size combination
or physical TV focus. A hosted presentation test also verifies that a visible iPhone Library replaces its invalidated
list after cache sync; TV loading tasks are keyed to the list instance for the same reason.

### P6.1 restoration follow-up

Normal startup and the background-session delegate join one restoration task. Sign-out waits for that short local
restoration before persisting cancellations. Attempt-named staging files and the generated installed filename recover
a transfer interrupted between delegate delivery, audio installation and manifest save, without downloading it again.
Late duplicate callbacks cannot delete published audio. Cancelled/unowned staging is cleaned up; staging is protected
and excluded from backup too. URLSession owns framing/range resumption; its final Content-Length need not describe the
assembled file. A finite playable asset is required, and local HLS/text manifests are explicitly rejected.
Unreadable manifests are preserved and block new jobs until restoration succeeds or the owner explicitly clears them.
Collection menus/actions cancel all unfinished members or retry missing tracks; complete shared song files are reused.


### P6.3 explicit refresh and clearing follow-up

Normal detail navigation stays cache-first. `Loadable.reload` propagates a task-local refresh policy through the
repository so pull-to-refresh reads the server even within the cache freshness window. A transient failure keeps the
cached value; rejected credentials never do. Full sync keeps paging when a server omits the total and fills the page.
Recent-search keys now include the server address as well as server/user IDs, covering cloned server identifiers.
Clearing cache cancels the repository's active scan before waiting for it, rechecks account ownership, and schedules
Home/catalog rebuilding in the background so Settings does not wait for server responses. Downloaded audio remains
separate. Legacy queue/recents can reset once when upgrading to the stronger account scope.


### P6.5 native queue follow-up

Keep the accepted normal player hierarchy and native editing-list layout. Large/compact layouts scroll metadata
while retaining transport controls. Switch Queue without the implicit transition animation; attach extra row actions
only while VoiceOver is active. A now-playing badge preserves the original row's text geometry. TV recovery banners
use the platform theme so focused buttons retain native contrasting labels.

The full iOS run exposed dropped reorder gestures in automation. The original player baseline passed, while some
reorder snapshots reported an invalid activation point. The test now waits for finite list/control geometry and retries
once only when all three rows remain in their initial order. Final order and engine-position assertions remain strict.
Two restored runs passed; replacing the onMove operation with a no-op made the test fail even with that retry. Final
player/large-text regression results are recorded in the phase verification below. Physical drag and VoiceOver speech
remain owner checks.

### P6.3 catalog publication ordering

A clear/read race reproduced a false cached empty catalog after clearing. Catalog reads now snapshot a revision and
cannot publish into the sorted-memory cache after invalidation. Sync, favorites, playlist invalidation and clear bracket
their store changes with invalidation; completion clears cross-kind derived sorts too. The overlapping-read regression
failed before the fix and when the revision/publication guards were deliberately removed; all 14 cache tests pass after
restoration. This protects both clearing and reads overlapping a completed background sync.

### P6.1 background retry completion and local ownership

Background event completion also waits for deferred retry handling: the replacement transfer must be registered with
URLSession, or the cooldown/cancellation resolved, before returning the wake completion. Finished retry tasks release
their bookkeeping without clearing a newer attempt's task. A gated-backoff test reproduced premature completion before
the fix. The player's local-file resolver additionally checks the currently authenticated account scope during service
transitions; same track IDs from another account cannot select its audio.

### P6.3 first-page sorting cost

The simulator's 10k-track fixture exposed repeated Foundation name normalization inside the sorting comparator:
fetch/decode took 1.17 s and sorting took 8.53 s in the isolated diagnostic. Normalize the name once per row before
sorting, retaining the same ID tie-break and every ascending/descending field order. Both the repository and its
SwiftData actor already execute off the main actor. The diagnostic instrumentation was removed. A fixture covers
accented/case-equivalent names, equal numeric fields, both directions, favorite filtering and cache-variant eviction.
Removing normalization caused 17 assertion failures; the production code was restored. Final timing and regression
results are in PLAN.md. These are simulator/package fixtures, not a real-device catalog speed guarantee.

### P6.1 extensionless delegate files (owner follow-up, 2026-11-15)

The original staging code removed the container extension before calling AVURLAsset. A local probe reproduces
AVFoundation error -11828 for extensionless WAV and M4A copies while the same bytes load with the correct extension.
Prepare the staged file using the requested container before validation, preserving its attempt prefix for recovery.
The manager regression uses actual WAV bytes and the default validator; it failed before the fix and now passes.
Distinguish unreadable audio from file-writing failure; only an actual out-of-space error should mention storage.
Physical download/background/offline acceptance remains pending. No account/download data is deleted to apply this fix.

### P8.4 window focus and process lifetime correction (2026-11-15)

The owner's paused process contains thousands of recursive NSHostingView/FocusNavigator frames. An isolated silent
copy of the previous build also exits with SIGSEGV. Do not make the entire NavigationSplitView a default focus target.
Use a window-scoped key monitor for unmodified Space instead; native text editors and other windows keep their input.
Only Sendable key data crosses the main-actor boundary, never NSEvent. The monitor is removed on window detachment
or view destruction. Native item focus and Command-F remain intact. Explicitly keep the app alive after its last
window closes; normal Quit pauses/persists the queue and clears remote/Now Playing services.

Hosted tests cover hosting focus negotiation, retained player state, window identity, modifiers and native field
editing. This host cannot activate a real key window; dispatch and close/reopen assertions belong to the native UI
suite instead of treating a fixture as real desktop activation. Developer mode remains disabled. Separate silent
app runs provide direct launch evidence; real-server audio/media controls still require owner acceptance.

### P8.2 accepted favorites and related-item artwork (2026-11-15)

After an accepted favorite mutation, update and persist Home's shelf immediately. A refresh begun before the mutation
must replay those accepted changes over its older response; a later refresh may accept external server changes.
Mac menu actions pass their known domain metadata, while shared UI/remote favorite actions update the same Home
model. Rejected/stale account mutations do not publish local changes. Tests cover warm storage, additions/removals,
an older response, a later external change and the actual Mac menu action. Disabling the update fails three assertions.

Mac's Go to Album/Artist now uses Track.albumForNavigation/artistsForNavigation, as other platforms already do.
Those references carry the target's image ID; rebuilding a minimal Album/Artist without an image caused the missing
covers. No extra server request or fallback to a potentially different song image is needed.

### P8.5 stable Mac development signing and Keychain access (2026-11-15)

The Mac target explicitly used ad-hoc signing (`CODE_SIGN_IDENTITY = -`), so rebuilt executables could not retain a
stable certificate-based Keychain requirement. Use the existing Apple Development identity with the configured team;
the signed app and hosted tests build successfully. No certificate, secret or Keychain access-control change is stored
in the repository. Compile-only environments without an identity may explicitly disable signing for their build.

The existing login-Keychain entries remain in place. An old entry trusted by an ad-hoc build may still require one
reauthorization for the signed app; choose Always Allow using the login-Keychain password, not the Jellyfin password.
The app must not delete tokens to suppress this prompt or grant all executables access. Apple's
[Keychain access guidance](https://support.apple.com/guide/keychain-access/if-a-trusted-app-asks-for-keychain-access-kyca1331/mac)
explains why a changed app can require authorization again. Reauthorization and repeated real-app launches remain an
owner check; a silent preview does not exercise their Keychain item.

### Siri catalog identifiers and artist metadata (2026-11-15)

Siri may provide its own media identifier along with a searchable name; it is not a JellyBeat resolved handle.
Previously any unknown identifier rejected the request before a name search. Namespace new opaque handles with
`jellybeat:`; retain account checks for known handles and reject missing app handles, while foreign catalog IDs use
the supplied name. Ignore blank display names in favor of artist/album metadata, and do not apply song album filters
to an artist request. Voice search bypasses cached query misses/partial results. Two hosted Alice In Chains fixtures
failed with five assertions before the fix; all 114 hosted cases pass afterwards. The actual received Siri payload
was not captured, so this fixes concrete consistent defects without claiming physical voice acceptance.

### TV Settings focus follow-up (2026-11-15)

Give Settings controls an explicit dark foreground while focused, retaining the neutral native focus background.
The earlier preview omitted library sync and therefore missed the unreadable Sync row. It now includes that section;
focused-row screenshots reproduce the old white-on-white state and verify the corrected label. Keep native tabs,
but use their public UIKit controller/focus APIs to reveal them when moving Up from the first Settings control or
pressing Back. Six native remote tests pass. The new last-row-to-tabs case also passed before the explicit fallback
on this simulator, so the physical scrolling trap is not claimed reproduced or accepted; the owner must retest it.


### Favorites freshness and confirmed server state (2026-11-15)

A complete metadata catalog can contain older favorite flags even when a fresh favorites endpoint has different
results. Favorites pages now prefer authoritative online reads, retain saved pages offline, and fall back to the
catalog when the network is unavailable. Explicit Refresh also bypasses a successful empty page; the Mac Favorites
screen refreshes on entry. Accepted mutations invalidate both query and page caches. Tests reproduce stale-empty
favorites for songs, albums and artists, external removals, offline reuse and explicit refresh. Disabling refresh
propagation fails its regression test. Ordinary library browsing keeps its fast complete-catalog path.

Favorite writes must agree with the returned user-data flag and a fresh account-scoped UserData read before changing
local state. A 2xx status alone does not publish success. TV/CarPlay revalidate the current track's heart on entry or
track change, and shared foreground/reconnect synchronization does likewise. These reads are guarded by account,
play-session, cancellation and mutation/read revisions so an older read cannot undo an accepted write. Offline read
failures retain existing metadata; explicit mutation failures remain visible. Manual verification in the already
authenticated Mac app confirmed actual server favorites and an accepted song favorite through write/readback. A reload of the
independently open Jellyfin web favorites page also showed that song, verifying persistence across clients.
This does not prove the cause of the owner's earlier TV/CarPlay write discrepancy; physical cross-device retesting
remains required. Jellyfin web supports song favorites as well as albums/artists; the UI must not explain away a
missing song as an unsupported favorite type.

Mac list toolbars give the category picker and trailing count/Refresh controls explicit placements and fixed readable
sizes. Refresh replaces the list even when its last successful response was empty. Native UI inspection after a normal quit/relaunch confirmed
real song/album/artist favorites and the formerly clipped count at the inspected 1270-pixel window width. The exact
native minimum was not reached by the pointer resize and remains an owner layout check.

### Downloads rendering cost during active transfers (2026-11-15)

The Downloads body repeatedly searched all records and performed synchronous file-attribute reads per row and
collection on every progress callback. Rendering now consumes an observed availability snapshot with constant-time
ID membership. Restoration and explicit revalidation check files off the main actor; completion/removal update the
snapshot structurally. Playback still checks the actual file before use, and public readyTracks continues to reject
missing files immediately. A stale availability scan cannot discard a newly completed file. An externally removed
file can remain visually available until the next view revalidation, but it cannot be used as a valid local source.

The URLSession delegate coalesces progress to at most five updates per second per attempt before enqueuing events
for the main actor. Completion, errors and background-event acknowledgement are never throttled. Deterministic
flood/boundary tests and restore/missing-file/account-isolation checks pass; disabling the throttle fails two
assertions. This removes the observed hot-path work; smoothness during actual network downloads still needs the
owner's iPhone retest and is not inferred from a silent preview.


## ADR-035: Ephyrio release identity and separate app container

**Date:** 2026-11-15
**Status:** Accepted by the owner. New development profile verified for CarPlay Audio/Siri; final distribution/device acceptance remains in Phase 9.

### Context

The owner created Ephyrio in App Store Connect with bundle ID `com.gigliodev.ephyrio` and Apple ID `6835109205`,
then explicitly requested updating everything and proceeding with publication. This supersedes the current-name/
bundle decisions in ADR-002/004/006. Historical results above refer to the old JellyBeat identity.

### Decision

Rename the generated project, app targets/schemes/module/delegate, public labels, server client name, current design
masters and documentation to Ephyrio. Use the new bundle prefix for test targets, exported drag type, opaque Siri
handles, background download session, logging and secret-store service. New private storage/cache directories use
Ephyrio. JellyCore remains the UI-free Jellyfin package name. Set first-public version 1.0/build 1 and record the
store ID in each compiled app's EphyrioAppStoreID field and the release metadata drafts. Keep the existing jellyfish
illustration; update the text wordmark without changing its drawing or introducing generated/fake UI.

The old generated .xcodeproj is preserved in a task-created temporary directory; XcodeGen remains the source of
project settings. The repository workspace directory itself is kept in place to avoid breaking the owner's open
workspace. Open Ephyrio.xcodeproj from now on.

### Consequences

A different bundle is a different app installation and private container. Do not delete the old app, probe/copy its
Keychain credentials or promise automatic download/session migration. The owner should sign in to Ephyrio and may
keep the old installation while verifying it. Apple documents default isolation in
[Keychain sharing](https://developer.apple.com/documentation/security/sharing-access-to-keychain-items-among-a-collection-of-apps).
No extra shared access groups or sandbox exceptions are introduced for migration.

The old CarPlay approval was enabled on `com.gigliodev.jellybeat`. Preserve the feature in the new entitlements,
but verify the actual new provisioning profile instead of claiming that approval automatically transfers. A new
profile/capability action may require the owner/Apple; this must not block independent localization work.
App Store name creation is owner-confirmed, not a complete trademark/domain clearance. Keep the earlier name-check
findings as historical evidence. No domain, support provider, public launch or store upload is implied by the rename.

The compiled-host identity regression rejects the old build (three assertions); record the restored/new results and
fresh-install timing in PLAN.md. Do not claim physical CarPlay acceptance from a simulator test.


### Ephyrio rename verification follow-up

The signed iPhone app and its actual new development profile both contain application identifier
`Q2U989KS97.com.gigliodev.ephyrio`, CarPlay Audio and Siri. Automatic provisioning succeeded; there is no current
managed-capability blocker. This is development signing, not an App Store distribution profile or physical voice test.
The new compiled-host identity/version assertions pass in all 115 hosted tests. Core Mac passes 534 cases with nine
opt-in live skips, Mac hosted tests pass 21/21, and TV builds. The first full iOS run passed 175/176; the remaining
Settings assertion still expected the old fixture version 0.1.0 and was updated to the intended 1.0 value. Keep that
failed run visible until the corrected tests and final integration matrix finish.
Fresh signed-out isolated-simulator launch without LLDB: before App init 338 ms, services 447–493 ms, animation
549–1954 ms; after App init 323 ms, services 417–445 ms, animation 482–1896 ms. Neither logged a frame gap over 100 ms.
These are simulator observations, not a physical-device benchmark. The old physical app/data was not removed.

The complete Core iOS run exposed an existing scheduler-sensitive sign-out regression test: a wall-clock assertion under full-suite load exceeded one second. P6.4 now injects the deadline sleeper and proves that exactly the requested 10 ms deadline releases the flush while the network report remains blocked. Production still uses Task.sleep with the same deadline. Forty focused tests passed; removing the deadline completion caused the targeted regression to fail, then the source was restored. Final complete runs follow localization.

## ADR-036 — Shared app catalogs and device-local language override (2026-11-15)

**Status:** Accepted; owner layout/device acceptance pending.

Package English, Brazilian Portuguese, Spanish, German, French and Italian in shared app String Catalogs. Use
Foundation's typed localized interpolation and an explicit locale bundle for native CarPlay and SwiftUI alike.
Persist the observable selection separately from authentication; the default resolves supported system preferences.
Update the environment without replacing view identities, the player or account services. Keep all server metadata
verbatim and keep JellyCore independent of the UI resources. CarPlay templates rebuild in place at the selected
tab's root on an explicit language change, preserving playback and reapplying vehicle limits. Native system panels
and standard menus retain Apple's language handling. No private AppleLanguages mutation or method swizzling.

Resource/format validation and compiled-bundle/plural tests complement interface tests. Deliberately forcing the
English bundle failed the translated Settings and singular/plural checks in five locales (15 issues), then restored.
English fixture defaults are DEBUG-only and isolated from the owner's language preference.

## ADR-037 — One owner-selected external support link (2026-11-15)

**Status:** Accepted by the owner.

Support is only a button opening https://lukegskw.github.io/vouchpass-frontend/support. TV presents the same URL
as a QR code. No new site/domain, report form, queue, diagnostics collection or upload is implemented. This replaces
the larger proposal from the release audit. The page was observed in Chrome with its support contact despite a
command-line HTTP 404 response. Review contact details and an applicable privacy-policy URL remain separate.

## ADR-038 — App release privacy/notices and review infrastructure (2026-11-15)

**Status:** Implemented; distribution export and owner demo deployment pending.

Declare app-owned UserDefaults/file-metadata/elapsed-time uses with reasons CA92.1, C617.1 and 35F9.1. Preserve SDK
privacy bundles. Package the seven pinned dependencies' licenses/source locations and vendored notices with an
offline Settings reader; do not invent a license for the app. System-provided networking/security uses the exempt
encryption declaration. Record evidence and limitations in docs/release/DISTRIBUTION.md and VERIFICATION.md.

The owner approved publishing an app-specific privacy page in the existing vouchpass-frontend repository. It is
published and returns HTTP 200 directly; app public links and TV QR codes point to it and the unchanged support URL.
No new support/reporting backend is created. The owner requested a separate Jellyfin demo Compose for the Ugreen
NAS; it uses distinct storage/container/loopback port and independent image updates. A public Funnel is an explicit
owner deployment step, after configuring the demo privately; the private media/server are not exposed.

Release archives succeeded on iOS, tvOS and universal macOS, with packaged metadata/resources verified. App Store
export failed because the CLI has no authenticated account/distribution certificates/profiles. Cached development
signing is insufficient evidence of distribution readiness. No upload or review submission is claimed.

## ADR-039: Spotify-style Autoplay and rebalanced Artist Mixes (2026-12-10)

**Status:** Implemented; awaiting owner live-server and physical-device acceptance.

### Context
1. Tapping an isolated track from Home ("Recently played" or "Favorites") queued only `[track]`, so playback stopped in silence once that track finished. Because Jellyfin does not record cross-device playback source context (album/playlist/mix) in recently played items, reconstructing a prior queue reliably across devices is not feasible without external sync.
2. Home's "Made for you" shelf reused the same circular `ArtistCircle` presentation as "Your artists" (and omitted a mix subtitle on tvOS and CarPlay), while `PlaybackRequest.artistMix` only seeded 1 track from the chosen artist before switching indefinitely to Jellyfin `InstantMix` tracks from other artists.

### Decision
- **P10.1 (Spotify-style Autoplay):**
  - Add `autoplay: Bool` (default `true`) to `StreamingSettings` in `JellyCore`, preserving strict decoding for `wifi`/`cellular` while decoding legacy v1 payloads without `"autoplay"` as `true`. Expose `autoplay` and `setAutoplay(_:)` on `StreamingSettingsModel`, and add localized Settings toggles across iOS, macOS, and tvOS.
  - Expose `naturalEndRevision` and `endedNaturallyAtLastTrack` on `PlayerEngine`, and add `AutoplayService` in `JellyCore` wired once into `AppEnvironment`.
  - When actively playing the last queue entry with `repeatMode == .off`, Autoplay enabled, and the app online and signed in, `AutoplayService` fetches `LibraryClient.instantMix(itemID: seed.id, limit: 25)`, deduplicates against recent queue entries (falling back to excluding only the seed in small libraries), and appends via `engine.addToQueue(_:)`. It stays silent on errors, never fetches when paused/restored/offline/signed out, advances automatically if the track finishes naturally while a fetch is in flight, and does not re-seed the same `QueueItem.id` if the user deletes the appended tracks.
- **P10.2 (Clarified & rebalanced Artist Mixes):**
  - Add `Shared/Components/ArtistMixCard.swift` (square rounded card with a subtle `dot.radiowaves.left.and.right` badge, `"<Artist> Mix"` title, and `"<Artist> & similar"` subtitle) for iOS and macOS, a matching `TVMixLabel` on tvOS, and explicit `"<Artist> Mix"` / `"<Artist> & similar"` labels on CarPlay Home.
  - Add `PlaybackRequest.blendArtistMix(own:mix:limit:)` to interleave ~1 featured-artist track per 2 similar `InstantMix` tracks (~33% featured artist throughout) with ID deduplication and empty-pool fallbacks.

### Consequences
- Playing a single track from Home, Favorites, Search, or CarPlay—or reaching the end of any album/playlist—now seamlessly continues into similar library tracks by default, while remaining user-configurable in Settings without altering queue restoration or offline behavior.
- "Made for you" is visually and textually distinct from "Your artists" on all four platforms and plays a balanced blend of the selected artist and similar artists.
- Live Jellyfin server `InstantMix` quality/availability and physical device/CarPlay/TV/Mac visual checks remain owner verification items.

## ADR-040: Jellyfin-only synced lyrics architecture (2026-12-11)

**Status:** Accepted (Phase 11).

### Context
Users want an Apple Music-style lyrics experience across iOS, tvOS, and macOS (large synced text following playback, scroll + tap-to-seek, and unsynced fallback). External third-party lyric lookup services (e.g., LRCLIB) introduce third-party privacy disclosures and potential App Store licensing scrutiny.

### Decision
- Fetch lyrics exclusively from the user's Jellyfin server via `GET /Audio/{id}/Lyrics` (leveraging embedded tags, `.lrc` sidecars, or server-side plugins such as Jellyfin's LRCLIB plugin). Zero external third-party lyric network calls.
- Represent lyrics in `JellyCore` (`TrackLyrics`, `LyricsLine`, `FileLyricsCacheStore`, `LyricsModel`) completely UI-free so iOS, tvOS, and macOS share one mapper, disk cache, sync cursor, and session lifecycle.
- Start with line-by-line synchronization (`activeLineIndex(at:)` via binary search over stably sorted `startTime` timestamps converted from Jellyfin ticks at `10_000_000` ticks/s); unsynced lyrics preserve order with `startTime == nil`.
- HTTP 404 maps to `.unavailable` (not a user error) and is cached only in memory for the current session (never persisted to disk, so lyrics added later on the server appear automatically); found lyrics persist in a per-account versioned disk cache under `Caches/Ephyrio/Lyrics/<accountHash>/` with iOS/tvOS data protection, enabling offline lyrics viewing and cleared by Settings > Clear cache.
- Increase `AVQueuePlayerBackend` periodic time observer cadence from `0.5 s` to `0.2 s` (5 Hz) so synced line highlights stay responsive without affecting `NowPlayingService` (which publishes only on `positionEpoch` jumps).

### Consequences
- 100% self-hosted privacy, zero new third-party dependencies, immediate offline reuse for previously viewed songs, and clean cross-platform UI layering in P11.2–P11.4.
- Live-server decoding remains to be verified once lyrics exist on the owner's Jellyfin server.

## ADR-041: iOS Chromecast support via Google Cast SDK v4.8.6 (Wi-Fi only) (2026-12-11)

**Status:** Accepted (Phase 12).

### Context
Users want Chromecast audio casting on iOS alongside AirPlay, modeled on Spotify's unified Devices picker, without introducing Bluetooth permission prompts or adding Google Cast dependencies to `JellyCore`, tvOS, or macOS.

### Decision
- Approve `https://github.com/googlecast/google-cast-ios-sdk.git` (`exactVersion: 4.8.6`, product `GoogleCastDynamic`) on **`Ephyrio-iOS` only** (`JellyCore`, `Ephyrio-tvOS`, and `Ephyrio-macOS` have zero Google Cast dependency). Starting in v4.8.1+, Google removed Bluetooth Guest Mode from the core SDK, so discovery is Wi-Fi/Bonjour-only (`NSBonjourServices`: `_googlecast._tcp`, `_CC1AD845._googlecast._tcp`) with no `NSBluetoothAlwaysUsageDescription`.
- Use Google's free Default Media Receiver (`CC1AD845`) for audio streaming with artwork/metadata and queue/seek/volume control.
- Keep one process-wide `PlayerEngine` backed on iOS by `RoutingPlaybackBackend` (hot-swapping between local `AVQueuePlayerBackend` and `ChromecastPlaybackBackend`). Connecting hands off the current track's server stream URL, next URL, position, and play state; disconnecting pauses `PlayerEngine` and hands off back to `AVQueuePlayerBackend` paused so audio never unexpectedly plays out of the phone speaker.
- Add `StreamURLBuilder.castURL(forTrack:quality:)` using Cast-safe containers (`mp3,aac,m4a,flac,wav`) and progressive MP3 transcoding fallback (`TranscodingContainer=mp3`, `TranscodingProtocol=http`, `AudioCodec=mp3`). Offline local files cannot be cast directly; casting uses the Jellyfin server stream URL and warns when offline.

### Consequences
- Single-player architecture stays intact (Now Playing, MiniPlayer, synced lyrics, and `PlaybackReporter` keep working while casting).
- Physical Chromecast verification remains an owner acceptance item.

## ADR-042: Tier 1 watchOS companion remote via `WatchConnectivity` (`WCSession`) (2026-12-11)

**Status:** Accepted (Phase 13).

### Context
Users want Apple Watch playback, queue, and quick library control without maintaining a second authentication/networking stack or porting `JellyCore` (`jellyfin-sdk-swift` and SwiftNIO) to watchOS.

### Decision
- Implement a Tier 1 companion remote over `WatchConnectivity` (`WCSession`). iPhone remains the sole owner of sign-in, Jellyfin API access, `PlayerEngine`, and output routing (local, AirPlay, Chromecast).
- Place pure-`Foundation` `Codable, Hashable, Sendable` wire models (`WatchStatePayload`, `WatchPlaybackSnapshot`, `WatchBrowseSnapshot`, `WatchCommand`, `WatchBridgeWire`) in `Shared/Watch/WatchBridgePayloads.swift` so both `Ephyrio-iOS` and `Ephyrio-watchOS` share one source of truth with zero third-party packages on watchOS and zero `WatchKit` imports in `JellyCore`.
- Push compact JSON state (artwork thumbnail JPEG resized to 120×120 and capped at ≤ 24 KB, queue capped to 30 entries centered on the current track, browse lists capped to 12 entries per shelf) via `WCSession.updateApplicationContext` plus immediate `WCSession.sendMessage` when reachable.
- Execute incoming `WatchCommand` actions through `AppEnvironment`'s single `PlayerEngine` (and `setFavorite`, `play(.track/.playlist)`, and `chromecast.setVolume`), guarded by `auth.session != nil && !isSigningOut`.

### Consequences
- Zero standalone Watch streaming or offline downloads on Watch (Tier 2 remains future work).
- Watch controls both local iPhone audio and active AirPlay/Chromecast sessions through one engine.
- Physical Apple Watch verification remains an owner acceptance item.

## ADR-043: Automated App Store Connect metadata and screenshot delivery via Fastlane (2026-12-22)

**Status:** Accepted.

### Context
Updating localized App Store Connect copy and marketing screenshots manually across nine store locales (`en-US`, `en-GB`, `pt-BR`, `es-ES`, `es-MX`, `de-DE`, `fr-FR`, `it`, `no`) and three platform versions (iOS with iPhone/iPad/Watch, macOS, and tvOS) is repetitive and error-prone. VouchPass already automates uploads using Fastlane `deliver` with an App Store Connect API Key (`.p8`).

### Decision
- Use **Fastlane `deliver`** (`>= 2.243.0`, installed externally via Homebrew like XcodeGen) authenticated via an App Store Connect API Key (`.env.local` with `ASC_KEY_ID`, `ASC_ISSUER_ID`, and `ASC_KEY_FILEPATH`, never committed). Zero third-party dependencies are added to the app or `Packages/JellyCore`.
- Keep **`docs/release/METADATA.draft.json`** and **`scripts/render-marketing-screenshots.py`** as single sources of truth. Do not commit duplicated per-locale `.txt` files or rendered PNGs under `fastlane/`.
- Add `scripts/prepare-fastlane.py` to generate and strictly validate a git-ignored staging tree at `build/fastlane/{metadata,screenshots,creative}/`:
  - Validates Apple character/UTF-8-byte limits, locale codes, and optional per-platform or shared `release_notes` (`METADATA.draft.json` carries platform-scoped `release_notes` aligned to `1.0.3` across all nine locales).
  - Validates every screenshot is an 8-bit RGB PNG without alpha matching exact dimensions (`1206×2622`, `2064×2752`, `416×496`, `1280×800`, `1920×1080`) and groups iPhone, iPad (`ipadPro129` token), and Watch under `ios/<locale>/`.
  - Validates iOS App Store creative assets (`header.png` `3840×1646` + `search-results.png` `3840×2560`, or `universal.png` `5244×2950`) as 8-bit RGB PNGs without alpha and emits `build/fastlane/creative/placements.json` targeting `DEFAULT_PROFILE` across all nine locales.
- Add `fastlane/Appfile`, `fastlane/Deliverfile`, and `fastlane/Fastfile` exposing `status`, `validate`, `pull_metadata`, `metadata_only`, `screenshots_only`, `creative_assets_only`, and `push_all` (with `platform:all|ios|mac|tv`, optional `version`, `creative_mode:dedicated|universal`, `skip_creative_assets:true`, and `edit_live` for metadata-only live edits), plus `platform :ios` and `platform :mac` convenience namespaces (omitting `platform :tv` to avoid Fastlane's unsupported-platform warning).
- Keep `submit_for_review(false)` and `skip_binary_upload(true)` by default so uploads never submit a build or trigger review accidentally. `pull_metadata` writes only into git-ignored `build/fastlane/pulled/` and removes `review_information/` unless `include_review_info:true` is passed.

### Consequences
- Localized metadata, marketing screenshots, and iOS Product Page Header / Search results creative assets (`Deliver::UploadCreativeAssets`, editable versions only) can be staged, validated offline, and uploaded without interactive logins or 2FA.
- Fastlane `2.243.0` is required so `1206×2622` (`APP_IPHONE_61`), `2064×2752` (`APP_IPAD_PRO_3GEN_129`), and `416×496` (`APP_WATCH_SERIES_10`) resolve cleanly alongside `1280×800` (`APP_DESKTOP`) and `1920×1080` (`APP_APPLE_TV`), and so native `creative_assets` support is available.
- Binary uploads, App Privacy questionnaires, and private App Review credentials remain outside `deliver` and continue to follow `docs/release/HANDOFF.md`.
