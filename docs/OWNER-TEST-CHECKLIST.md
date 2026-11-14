# Owner test checklist

Updated 2026-11-14. Earlier iPhone, real-car CarPlay, physical Apple TV and Mac shell/icon checks are accepted.
The current changes are restricted Search Siri visibility and Mac P8.2/P8.3/P8.5.

## 1. Mac — account, browsing and queue

Run **JellyBeat-macOS** on **My Mac** with Command-R. Remove `--ui-testing-mac` from launch arguments to use your server.
That argument intentionally selects a silent, fictional library and cannot authenticate or stream audio.

1. **Account:** connect to the server, sign in with password or Quick Connect, then quit/reopen. The account should
   remain signed in. Open **JellyBeat > Settings…** with Command-comma: check server/account, select streaming quality,
   clear covers/Home cache and recent searches. Sign out should stop music and return every window to onboarding.
2. **Browse:** Home shelves, Albums, Artists, Tracks, Genres, Favorites and Playlists. Albums/playlists must open their
   songs before playing. Try an artist's albums, most-played songs and mix; a genre should open its albums.
3. **Search:** type, submit and reuse a recent search; open album/artist/playlist results. Song results play. Try a
   missing name and an unavailable server, then Retry. The search debounce and account-scoped recents are shared core logic.
4. **Large catalog:** scroll through 10k+ songs. Click each Table column (Title, Artist, Album, Time, Favorite)
   in both directions. The order must apply to the whole catalog, including unloaded pages. The silent fixture contains 12,000
   fictional songs; smooth native scrolling and the owner's server sort behavior still need acceptance.
5. **Playback:** play/shuffle an album or playlist; select a middle song; use right-click Play Next/Add to Queue/
   Favorite/Go to Album or Artist. Check actual audio, seek, volume and queue restoration after quitting (paused).
6. **Queue/Now Playing:** toggle the trailing queue panel; play/remove an occurrence and drag it before another row or
   to End of queue. Include a repeated song: editing one occurrence must preserve the other and the currently playing
   occurrence. Right-click Move Up/Down is also available. Click footer artwork to expand Now Playing; test its controls,
   favorite and Queue button. Check the minimum window and a long title with the inspector open.
7. Close the window while playing and reopen it: audio and the shared queue should continue. Check media keys and
   Control Center using the existing shared remote service. Dedicated menu/keyboard integration is still P8.4;
   cross-library track drops, full keyboard polish and window-state restoration remain P8.6.

The agent ran eight hosted Mac tests (including duplicate/stale queue IDs and stale playback answers) and builds.
Native visual automation is currently unavailable (`cgWindowNotFound` for both JellyBeat and Xcode); no new Mac visual
acceptance is claimed. Two existing local real-audio integration tests also failed on this Mac and the iOS simulator (audio HAL StartIO
error 35 was logged); actual server streaming is an owner check. See PLAN.md for exact regression results.

## 2. CarPlay — restricted Search Siri

With no previous query, select **Limited** mode, then **Search**. It should show the native Siri assistant first and
an informational Keyboard unavailable row. Toggle Normal/Limited several times; Siri should stay first. Check an empty
search result as well. Normal Search should still open its native keyboard immediately on iOS 27+.

The earlier Search root had no list items, so CarPlay displayed its full-screen empty view over the assistant. A
signed-in empty/error list now retains a disabled informational row. Library/Playlists placement and A–Z are accepted.

Siri voice was previously deferred to the car: enable Siri in JellyBeat's iPhone Settings if needed, then use the
assistant or vehicle Siri button. Try a song, album, artist and playlist, ambiguity, shuffle and resuming the queue.
Check with the phone locked after first unlock. An expired account must require sign-in; unavailable content/server
must not start unrelated music. Hosted tests verify dispatch/templates, not voice recognition or head-unit rendering.
[CARPLAY-LIMITS.md](CARPLAY-LIMITS.md) records the restrictions and implementation boundaries.

## 3. Apple TV and earlier iPhone checks — accepted

The owner reports that everything is OK across platforms except restricted Search Siri. The TV headings/captions,
neutral controls, timeline and icon follow-up are closed. No repeat of accepted phone/TV functional checks is requested.
Phases 6/7 and optional dynamic Top Shelf remain deferred.
