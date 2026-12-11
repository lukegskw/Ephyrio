# Owner test checklist

Updated 2026-12-11. See **Phases 11–13** first for the active test pass (Lyrics, Chromecast, watchOS). Earlier sections below are retained as reference.

## Phases 11–13: Synced Lyrics, Chromecast & watchOS

### 1. Synced Lyrics (iPhone/iPad, Apple TV, Mac)

**Prerequisite — populate lyrics on your Jellyfin server:**
Ephyrio reads lyrics strictly from Jellyfin (`GET /Audio/{id}/Lyrics`, zero third-party network calls from the app). To ensure your tracks have lyrics:
1. Either install the official **LRCLIB** plugin in Jellyfin **Dashboard → Plugins → Catalog** and run **Scan All Libraries** (or **Refresh Metadata** on a test album), **or** place a synced `.lrc` file with the exact same filename next to an audio file (e.g. `01 - Track.lrc`).
2. Keep one track with **no lyrics** and (optionally) one with **unsynced plain text** to verify both fallback states.

**What to verify on iOS, tvOS, and macOS:**
1. **Live follow:** Start a synced song and open the Lyrics button (`quote.bubble` on iOS/Mac, Lyrics button on Apple TV, or `⌘⌥L` on Mac). Confirm large lyrics appear, highlight smoothly as lines change, dim non-active lines, and auto-scroll toward the upper third.
2. **Scroll takeover & tap-to-seek:** Scroll away manually — confirm auto-scroll pauses briefly (`"Follow lyrics"` pill appears on iOS/Mac) and resumes after ~4 s or immediately when tapping `"Follow lyrics"`. Tap/click (or press Select on Apple TV) any lyric line and verify playback jumps straight to that line's timestamp.
3. **Mutual exclusion & shortcuts:** On iOS and Mac, toggle between Queue and Lyrics and confirm switching opens one and closes the other; check Mac expanded Now Playing (`⌘⌥P`) + Lyrics (`⌘⌥L`) side-by-side and narrow window widths.
4. **Unsynced, missing & offline cache:** Verify plain-text lyrics scroll cleanly without clickable timestamps, a song with no lyrics shows the calm unavailable state, and after viewing a song's lyrics once online, going Airplane Mode/offline still displays those cached lyrics (and Settings → Clear cache clears them).

### 2. Chromecast (iPhone / iPad)

1. Put your iPhone and a Chromecast / Nest / Google TV speaker or TV on the **same Wi-Fi network** as your Jellyfin server. Note: Discovery is Wi-Fi/Bonjour only (no Bluetooth permission prompt).
2. Play a song on iPhone, open **Now Playing**, and tap the **Devices** button (`hifispeaker.2` in the bottom bar).
3. Confirm the sheet shows **"This iPhone"** (or iPad), your discovered **Chromecast** device(s), and **"AirPlay & Bluetooth"**.
4. Tap your Chromecast device:
   - Audio should pause on the phone and resume at the **same timestamp** on the Chromecast, showing artwork/metadata on a TV or Google Home UI if applicable.
   - Verify the active green **Devices** icon, `"Casting to <Device>"` banner in Now Playing, device subtitle in MiniPlayer, scrub/play/pause/next/previous, Cast volume slider in the Devices sheet, and **Synced Lyrics** following playback while casting.
   - Open AirPlay from `"AirPlay & Bluetooth"` to verify AirPlay picker still works when local.
5. Tap **Disconnect** (or `"This iPhone"`): confirm Chromecast stops and the iPhone stays **paused** (does not unexpectedly blast audio out of the phone speaker).
6. Disable Wi-Fi/go offline and open Devices: verify the offline warning appears (`"Connect to Wi-Fi to cast from your Jellyfin server."`).

### 3. watchOS Companion Remote (Apple Watch)

> **Note:** A watchOS Simulator runtime is not currently installed on this Mac (the Watch target was compiled for `generic/platform=watchOS Simulator` and embedded inside `Ephyrio-iOS`). Test either on your real iPhone + paired Apple Watch, or install a watchOS Simulator runtime in Xcode → Settings → Components.

1. Run **Ephyrio-iOS** on a physical iPhone paired with your Apple Watch (the embedded `Ephyrio` Watch app installs automatically).
2. **Signed-out & unreachable checks:** With iPhone signed out, open Watch Ephyrio and confirm `"Open Ephyrio on iPhone to sign in."` + Refresh. Sign in on iPhone and temporarily turn off Watch Bluetooth/Wi-Fi (or quit Ephyrio on iPhone backgrounded) to check `"iPhone not reachable"`.
3. **Now Playing tab:** Start playback on iPhone (both on iPhone speaker and while **Chromecasting**). On Apple Watch verify blurred artwork backdrop, title/artist, active Cast badge when casting, Play/Pause, Next, Previous, Shuffle, Favorite heart, Repeat, progress bar, and **Digital Crown volume rotation** (adjusts iPhone volume locally or Cast volume when casting).
4. **Up Next tab:** Swipe/scroll to **Up Next**, confirm the active track is highlighted, tap another queued track, and verify iPhone jumps immediately and returns Watch to Now Playing.
5. **Browse tab:** Swipe/scroll to **Browse**, confirm **Recently played**, **Favorites**, and **Playlists** populate, and tap a track or playlist to start playback on iPhone.

## Ephyrio release preparation — new checks

The app is now **Ephyrio**, bundle `com.gigliodev.ephyrio`, Apple ID `6835109205`, version **1.0 (1)**.
Install it alongside JellyBeat; the old app/data are intact. Sign in again and download a new test song in Ephyrio.
Previous functional acceptance remains valid; the checks below concern the new identity and localization.

1. **Language on each platform:** confirm first launch follows a supported system language. Change Language in
   Settings, then return to System language. Explicit choices must survive relaunch and sign-out. Initial languages:
   English, Brazilian Portuguese, Spanish, German, French and Italian. Onboarding exposes the same picker.
2. **Continuity and layout:** change language with music queued/playing and an active iPhone download. The queue,
   position, account and files must stay intact. Music/artist/album/playlist names must remain verbatim. Check the
   longer German/French labels at minimum Mac size, large iPhone text and TV focus. Standard system menus, keyboards,
   permission prompts and Siri's assistant labels follow Apple's own language settings.
3. **CarPlay:** it follows the iPhone app language; switching language while connected returns browse/search to the
   selected tab's root, with audio/queue retained. Check restricted A–Z lists and Search's Siri row. Enable Siri for
   the **new Ephyrio installation**, open it signed in, and ask “Tocar Alice In Chains no Ephyrio” on the real iPhone.
   The new development profile includes Siri and CarPlay, but signing cannot prove actual voice recognition.
4. **Support:** open the button from onboarding/Settings on iPhone and Mac; it must open exactly
   https://lukegskw.github.io/vouchpass-frontend/support. On TV, scan the QR with a phone and check that destination.
   No app logs, account/server information or attachments are added. No new support site or reporting service.
5. **Store preparation decisions:** the approved privacy policy is published. Deploy the prepared dedicated, externally
   reachable NAS demo server/account with original/licensed music for App Review (Portainer stack `jellyfin-ephyrio-demo`). Enter credentials privately in App
   Store Connect, never in this repository. Final localized screenshot/video and TestFlight acceptance follow.

The compiled translations/plurals, language persistence and an English→Portuguese→System UI flow have automated
coverage. Translations still need native-language editorial review. Store distribution validation and physical
Ephyrio checks must not be inferred from earlier JellyBeat acceptance.

## 0. Latest corrections — owner accepted; reference only

1. **Siri on the physical iPhone:** open the updated signed-in app once, then say **“Tocar Alice In Chains no Ephyrio”**.
   Also try the original shorter phrase. The resolver now handles foreign Siri catalog IDs, blank display names and
   artist requests carrying album metadata, and bypasses stale search results. Hosted fixtures cover these defects;
   the actual failing voice payload was not captured. Physical recognition/playback remains to be checked. The iOS
   Simulator's CarPlay window does not validate Siri; a real iPhone or the car is required. Mac microphone routing
   into a real-device CarPlay Simulator session has not been verified.
2. **Mac sidebar Favorites:** enter Favorites from the left sidebar and check **Songs, Albums and Artists**, including
   switching away and returning. Compare with a fresh Jellyfin favorites page. Add/remove a favorite elsewhere, return
   and use **Refresh**: a previously empty list must update. At the smallest window size, check the entire item count
   and Refresh icon, with the queue open as well. Home's existing Favorites behavior was already accepted.
3. **TV Settings:** focus **Sync library now**, both Clear actions and Sign out; every focused label must remain legible.
   From the last row, navigate all the way Up: the tabs must reappear and accept focus. Back also provides a route to
   the tabs. The contrast fix was reproduced and checked in screenshots. The physical tab-return trap did not reproduce
   in the simulator, where the new remote navigation test passes; physical acceptance remains open.
4. **TV and CarPlay favorites:** choose a song and compare its heart with Jellyfin after opening Now Playing. Toggle it,
   wait for completion and refresh the Jellyfin page. Reopen the song and verify the same state on iPhone/Mac. Repeat
   unfavoriting. The app now confirms server user data before showing success and rechecks hearts from saved queues;
   a rejected/mismatched write must show an error instead of a successful local toggle. Jellyfin does support song
   favorites, so a missing song must not be dismissed as an album-versus-song limitation. All devices use the same
   account, as confirmed by the owner. The agent manually confirmed a real song favorite through the authenticated
   Mac app's server write/readback and an independent reload of Jellyfin web, and left it favorited, matching the
   owner's intended test action.
5. **iPhone Downloads scroll:** start several downloads from a long album/playlist and scroll both directions while
   transfers are progressing. Progress, Cancel/Retry and available counts must remain responsive; completion must still
   appear promptly. Rendering no longer performs file checks per row/collection, and transfer progress is coalesced.
   Physical smoothness is still an owner check. Background/offline/format behavior was already accepted and need not
   be repeated unless this retest exposes a regression.

For later Ephyrio updates, install over the existing Ephyrio application to preserve its data; do not uninstall JellyBeat. The signed iPhone build uses
**Ephyrio-iOS-Startup**, Apple TV uses **Ephyrio-tvOS**, and Mac uses **Ephyrio-macOS**. Final installation and
regression results are recorded in PLAN.md; no uninstall or permission reset is required. The final iPhone update
was installed successfully. The signed TV build is ready, but automatic installation could not connect to the physical
TV. Wake/connect it and Run Ephyrio-tvOS from Xcode before testing TV fixes. The final Mac build is available and
was normally relaunched on the existing account.

## 1. Siri — reference coverage

The app declares INMediaCategoryMusic and INPlayMediaIntent and exposes the Objective-C resolution, confirmation
and handling selectors. The earlier music-provider registration fix passed compiled-app/hosted checks. The latest
artist-resolution corrections and active physical retest are described in §0.

After that retest, optional broader coverage includes a named song, album, artist and playlist with Ephyrio named
explicitly, shuffle, resuming, ambiguity, unavailable server and the phone locked after first unlock. Confirm the
phone and CarPlay retain the same queue. Accepted CarPlay browsing and Search Siri-row placement do not need repeating.
Apple's [CarPlay guide](https://developer.apple.com/download/files/CarPlay-Developer-Guide.pdf) and
[Simulator limitations](https://developer.apple.com/documentation/carplay/using-the-carplay-simulator) distinguish
CarPlay Simulator connected to a real iPhone from an iOS Simulator CarPlay window.

## 2. Mac — run the real app

Choose **Ephyrio-macOS > My Mac** and Command-R. Do not use `--ui-testing-mac` for your server: that argument selects
a fictional, silent preview. Login supports password and Quick Connect. Quit/reopen to check Keychain persistence.
Earlier P8.2/P8.3/P8.5 checks remain: Home, Library/Genres/Favorites/Playlists, grouped Search/recents, complete album/
playlist songs, artist albums/mixes, actual streaming, seek/volume/favorite, queue editing and Settings (Command-comma).

## 3. P8.4 — keyboard and menus

- **Space:** play/pause in the music view. Type spaces in Search/new-playlist names and confirm playback stays unchanged.
- **Command-F:** return to Search and focus its field, including from a detail page or an existing Search view.
- **Command-Right/Left:** next/previous. Text editing keeps its own cursor behavior.
- **Command-Option-Q:** queue panel. **Command-Option-P:** expanded Now Playing.
- Use Playback and View menus for playback, shuffle/repeat, volume, Search, queue and Now Playing. Use Music for the
  selected item's Play/Shuffle/Play Next/Add to Queue/Add to Playlist/Favorite/Go to Album or Artist actions.
- Start music, minimize/close the window and use media keys/Control Center; reopen the window. The existing engine and
  queue should continue. Menu playback also retains that engine after the last window closes. The optional menu-bar
  mini player was not added.

## 4. P8.6 — drag, keyboard access and restoration

1. Select several table rows, including rows beyond the first loaded page. Drag from a cell into the queue, before a
   particular row, at End of queue or onto the footer Queue button. Preserve selected display order and repeated songs;
   the current occurrence must keep playing. Click every column header in both directions and scroll a 10k+ catalog.
2. Drag songs or a collection onto a playlist card/header. Drag onto **Playlists in the sidebar** to choose from a paged
   picker or create a playlist. Also use Music > Add to Playlist without dragging. Confirm the server playlist changed,
   duplicate songs were preserved, and playlist listings/details refresh. Playback should not be replaced by this edit.
3. Try Tab/Shift-Tab, arrows and Return through browsing and queue controls. In the queue use Return to play, Delete to
   remove, and Queue > Move Selected Up/Down (Command-Option-Up/Down). Music and Queue menus expose the context actions
   without a pointer. Text fields retain normal editing. Native keyboard-navigation preferences still apply.
4. Turn on VoiceOver and check music labels/favorite state, sliders, queue rows, move/remove actions, Add to Playlist and
   completion announcements. Test a long title and the minimum window with queue open.
5. Reopen a window through macOS restoration: position/size follow the system policy; sidebar visibility, destination,
   detail route, queue panel and sorting should return for that account. Sign out and sign in as another account: old
   navigation and in-flight drag actions must not carry over. Restoring navigation must not start audio. Audio queue/
   position restoration is the existing separate paused-queue behavior.

The agent's hosted tests exercise these state/actions and actual NSItemProvider bytes. The owner accepts the
documented Mac command/drag/restoration checks. Full results and environment limitations are in PLAN.md.
Phase 6 is implemented and functionally accepted; see §5. Phase 7 and dynamic TV Top Shelf remain deferred.

## 5. Phase 6 — offline, cache, recovery and accessibility

Phase 6 is implemented and the owner accepts P6.1–P6.5 functional checks. These steps remain reference coverage;
only active-transfer scroll performance needs the focused retest in §0.
Update the iPhone with **Ephyrio-iOS-Startup**, the Mac with **Ephyrio-macOS**, and Apple TV with **Ephyrio-tvOS**.
Install over the existing apps to preserve sign-in. The silent preview and automated fixtures do not test your server.
Audio downloads are available on iPhone and its connected CarPlay; Mac and TV receive metadata caching and recovery.
The stronger server/account scope can reset an older saved queue or recent-search list once during this upgrade.

### P6.1 — iPhone downloads and background transfers

1. Long-press a song and choose **Download**. Repeat from an album and playlist menu, including a playlist containing
   the same song twice. In **Downloads**, verify progress, available/total collection counts and storage usage. There
   should be one stored audio file per song; the collection must preserve its repeated songs and original order.
2. Download MP3 and FLAC originals and at least one format requiring MP3 conversion (for example Opus). Include a long
   album/playlist. Server download/transcoding permissions must allow the request. Failures must expose Retry and must
   not publish an unplayable file as available offline.
3. Cancel while downloading, retry, and remove a download. Cancellation/removal must not reappear when a late transfer
   finishes. Check collection cancellation as well as individual songs. Retry a failed/cancelled collection and confirm
   already completed songs are reused. Removing downloads must not delete anything from Jellyfin.
4. Start a larger transfer, leave Ephyrio in the background and lock the iPhone after first unlock. Reopen and check
   completion/progress. Also reopen after an interrupted transfer. Swiping the app away is a separate case: iOS may
   cancel background transfers after force-quit; reopen Ephyrio to reconcile/retry remaining work.
5. With **Download using cellular** off, leave Wi-Fi and verify transfers wait rather than using cellular data. Enable
   it and verify progress resumes. Changing the option restarts active attempts under the new policy, so a transfer's
   progress can reset. Test cancel/retry while connectivity is unavailable, then restore the connection.
6. Sign out during a download. Playback and transfers must stop. Another account/server must not see those downloads;
   signing back into the original account should restore its completed files. Check an expired/revoked token: sign-in
   must end instead of repeatedly retrying the rejected request.
7. If a test device encounters insufficient storage, confirm the transfer fails with a useful message and never
   appears available offline. After freeing space, Retry should complete without damaging existing downloads.

### P6.2 — offline listening and CarPlay

1. Finish downloading several songs and a collection, then enable Airplane Mode and disable Wi-Fi. Open **Downloads**,
   play an individual song, Play downloaded music and an album/playlist's song list. Check seek, next/previous, shuffle,
   repeat, repeated playlist entries and background/lock-screen controls. Listening must not depend on the server.
2. Quit/reopen while offline. Downloaded tracks and collections must return; a restored audio queue should be paused.
   A collection with only some completed songs must clearly show its available count and offer only available songs.
3. Connect CarPlay while the phone has no usable network. **Home** should show **Downloaded music**, with Previous/Next
   page rows when needed. Tap songs beyond the first page and check the selected song/queue on both displays. Test
   Limited/Normal and offline/online transitions; the same player must continue without duplicate playback.
4. Return online. Normal CarPlay Home shelves should return. Locally downloaded tracks should still play from their
   local files. Check normal streaming of a song you did not download. Download management stays on the iPhone.

### P6.3 — cached library and sync on iPhone, Mac and Apple TV

1. Stay online for the first sync. **Settings > Sync library now** performs a complete reconciliation. Open Library,
   different sorts, Favorites, Genres, details and Search, then quit/reopen. Cached lists should appear promptly while
   background sync runs. Keep a library list open through sync: it must update rather than remain on a loading screen.
2. Add and rename music on Jellyfin, change favorites and playlist membership, then reopen after five minutes or use
   Sync library now. Check additions, names, counts, artwork changes and correct sorting/A–Z positions. External user
   data changes use a separate user-data watermark. Metadata sync does not download audio.
3. Delete an album/song/playlist on Jellyfin and perform **Sync library now**. Its metadata must disappear. Incremental
   sync alone cannot discover deletions; the next synchronization also performs a complete scan when the previous
   complete scan is at least a day old. No daily background execution is guaranteed by the OS.
4. Interrupt connectivity during synchronization, then reconnect/retry. Previously saved metadata must remain usable;
   an incomplete scan must not empty a kind of library. Check a large catalog beyond the first page.
5. Go offline and revisit cached lists/details/search results. First-time uncached requests can fail with Retry; cached
   metadata does not mean audio is downloaded. On TV, the OS may purge metadata caches. Reconnect to rebuild them.
6. Clear cache in Settings: cached covers, Home and library metadata are rebuilt, while downloaded iPhone audio remains.
   Test another account/server and return to the original: cached libraries, search, navigation and queued work must
   not cross accounts. Keep device time automatic when checking timestamp-based incremental sync.

### P6.4 — errors and recovery

1. Make the server unavailable during browsing, search, playback, sync and downloading. Verify understandable error
   messages, usable Retry/Cancel/Dismiss actions and recovery when it returns. A failed track should be announced even
   if playback skips successfully to the next one. Messages must not expose authenticated stream URLs or tokens.
2. Retry a failed read/download. Automatic retries are bounded with increasing waits; authentication failures and
   cancellation must stop immediately. Playlist creation/addition is not automatically repeated: verify a failed write
   cannot silently create duplicate playlists/songs. Listening must continue if a dashboard/history report fails.
3. Sign out while the server is slow/unavailable: reporting must not hold sign-out indefinitely. Sign into another
   account and confirm old queued reports cannot use the new token. **Limitation:** reporting retries are bounded and
   there is no durable offline listening-history outbox. Offline/exhausted reports may not reach Jellyfin or count as
   listens; server accounting after an ambiguous network failure is not guaranteed exactly once.

### P6.5 — accessibility

1. On iPhone, enable the largest Accessibility Text Size and Bold Text. Check Home cards, Library rows, details/actions,
   Downloads, Settings, playlist picker and Now Playing. Long titles should wrap in the scrollable metadata area, and player controls must remain
   reachable. Also check a small phone/iPad and landscape.
2. Enable VoiceOver. Navigate from song/album/playlist menus to Downloads; read progress and offline state; cancel,
   retry and remove using actions without requiring a swipe. Read the current song, favorite/shuffle/repeat states,
   adjust seek, and move/remove queue entries through actions. The A–Z index is one adjustable control.
3. Check error/recovery announcements and confirmations. They should be spoken once per action, with readable retry
   and dismiss controls. With Reduce Motion, mini-player dismissal and notices should avoid unnecessary motion.
4. Check green buttons/selected chips, muted metadata and error banners with Increase Contrast. Native Mac keyboard/
   VoiceOver checks from §4 still apply. On Apple TV, check focus, VoiceOver, long names and seek controls with the Siri
   Remote; the previously accepted neutral styling should remain intact.

Automated test results and platform limitations are recorded in PLAN.md. Physical background delivery, live server
conversion/filter behavior, actual offline CarPlay, screen-reader speech and device typography remain owner acceptance.
Phase 7 and optional dynamic TV Top Shelf remain deferred.
