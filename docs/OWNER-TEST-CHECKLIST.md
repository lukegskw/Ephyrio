# Owner test checklist

Updated 2026-11-15. Earlier phone, real-car browsing, TV presentation and Mac shell/icon checks remain accepted.
Mac P8.2–P8.6 are implemented. Native Mac gestures/VoiceOver and real-server acceptance remain owner checks.

## 0. Retest the corrections from 2026-11-15

The owner accepts P6.3, P6.4 and P6.5. P6.1/P6.2 and the remaining Mac keyboard/drag checks were blocked by the
reported failures. The corrected signed iPhone build was installed over the existing app, preserving its data.

1. **Mac Keychain:** build/run JellyBeat-macOS. It now uses Apple Development signing. Existing items can still ask
   for authorization when moving from the old ad-hoc build: use the login-Keychain password (normally your Mac login
   password) and **Always Allow**, not your Jellyfin password. Quit/reopen, then rebuild/reopen to check that access
   remains authorized. Keep the existing app data and Keychain items.
2. **Mac favorites:** add and remove a song, album and artist while Home is open, and from details/Now Playing. Home's
   Favorites shelf must reconcile immediately after the server accepts the change. Also check the filtered Favorites
   list and another window. A rejected write must not change the local favorite state.
3. **Mac related artwork:** from a song menu choose Go to Album and Go to Artist. Their own covers should load along
   with the correct title/content, and navigation must leave the current playback queue intact.
4. **Mac window/player:** start actual streaming, close the window with its red close button or Command-W and leave
   it closed briefly. Audio should continue; test Dock/Control Center pause/next, then reopen through the Dock or
   Command-F. The same queue must remain responsive. Quit normally: music stops; reopen with a paused restored queue.
   Also check relaunch after force-quit. The previous recursive focus crash must not return. Resume §3/§4 afterwards.
5. **Downloads:** unlock the updated iPhone, open Downloads and Retry one of the existing failed songs. No clearing or
   re-download setup is required. It should become available offline instead of showing the old storage message.
   Then retry a failed album/playlist and continue P6.1/P6.2 below, including Airplane Mode and physical CarPlay.

For Siri without the car, first say **“Tocar Anthrax no JellyBeat” directly to the physical iPhone**. Distinguish the
CarPlay window of an iOS Simulator (Apple does not support Siri acceptance there) from **CarPlay Simulator connected
to a real iPhone**. In Xcode 27's Device Hub, select the USB-connected iPhone and choose **Device > CarPlay Simulator**;
see Apple's [current guide](https://developer.apple.com/download/files/CarPlay-Developer-Guide.pdf), page 9, and
[iOS Simulator limitations](https://developer.apple.com/documentation/carplay/using-the-carplay-simulator).
The agent's physical connection remained at Connecting while the phone was locked; Mac-microphone routing was not
validated and no microphone permission or audio setting was changed. Physical CarPlay voice acceptance remains open.

## 1. Siri — retest the music-provider registration fix

The owner enabled Siri for JellyBeat but Siri said the app did not support playback. The app was missing its
INSupportedMediaCategories music declaration. It now declares INMediaCategoryMusic as well as INPlayMediaIntent.
A compiled-app test reproduces the omission and passes after the fix. Tests also verify the Objective-C resolve,
confirm and handle selectors that Siri calls. Authorization by itself could not replace this registration.

The corrected Phase 6 follow-up build is installed on the owner's iPhone; §0 covers the latest retests.
Open the updated app once and keep the existing signed-in account. Siri was
already enabled by the owner; no permission reset or app deletion is required. The reported command was “Tocar Anthrax”;
first retest “Tocar Anthrax no JellyBeat” to name the provider explicitly. Hosted tests cover the parsed request as an
artist, generic music and unknown media type; actual Siri speech recognition still needs this retest. Try a named song, album, artist and
playlist, explicitly saying JellyBeat. Also try shuffle, resuming the queue, an ambiguous name and an unavailable
server. Check the phone locked after first unlock. Confirm that Siri no longer rejects the app as unsupported and
that playback uses the same phone/CarPlay queue. Voice recognition and actual head-unit behavior are not proven by
hosted tests. In CarPlay, also check the Search Siri row with no prior query while alternating Limited/Normal.

## 2. Mac — run the real app

Choose **JellyBeat-macOS > My Mac** and Command-R. Do not use `--ui-testing-mac` for your server: that argument selects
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

The agent's hosted tests exercise these state/actions and actual NSItemProvider bytes. Native UI gestures, screen-reader
speech and physical media keys still need acceptance. Full latest results and any environment limitations are in PLAN.md.
Phase 6 is now implemented; see §5. Phase 7 and dynamic TV Top Shelf remain deferred.

## 5. Phase 6 — offline, cache, recovery and accessibility

Phase 6 is implemented. The owner accepts P6.3/P6.4/P6.5; their steps remain below as reference. P6.1/P6.2 resume
after the download correction in §0. Run the remaining tests later against your server.
Update the iPhone with **JellyBeat-iOS-Startup**, the Mac with **JellyBeat-macOS**, and Apple TV with **JellyBeat-tvOS**.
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
4. Start a larger transfer, leave JellyBeat in the background and lock the iPhone after first unlock. Reopen and check
   completion/progress. Also reopen after an interrupted transfer. Swiping the app away is a separate case: iOS may
   cancel background transfers after force-quit; reopen JellyBeat to reconcile/retry remaining work.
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
