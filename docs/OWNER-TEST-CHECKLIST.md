# Owner test checklist

Updated 2026-11-14. Earlier phone, real-car browsing, TV presentation and Mac shell/icon checks remain accepted.
Mac P8.2–P8.6 are implemented. Native Mac gestures/VoiceOver and real-server acceptance remain owner checks.

## 1. Siri — retest the music-provider registration fix

The owner enabled Siri for JellyBeat but Siri said the app did not support playback. The app was missing its
INSupportedMediaCategories music declaration. It now declares INMediaCategoryMusic as well as INPlayMediaIntent.
A compiled-app test reproduces the omission and passes after the fix. Tests also verify the Objective-C resolve,
confirm and handle selectors that Siri calls. Authorization by itself could not replace this registration.

The updated build is installed on the owner's iPhone. Open it once and keep the existing signed-in account. Siri was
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
Phases 6/7 and dynamic TV Top Shelf remain deferred.
