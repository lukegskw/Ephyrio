# Owner test checklist

Updated 2026-11-14. This checklist collects the remaining owner checks from earlier tasks and P8.1.
Install the current build for the relevant platform. If something fails, report the section, action and result.

## 1. Mac — P8.1 accepted; icon updated

The owner reports that the app looks good. As requested, the agent ran the silent preview: navigation through all eight
sections preserved the track and position; transport, seeking, volume, shuffle/repeat and opening/closing the queue worked.
The icon now uses the same artwork as iPhone, with a full background and no white margin; check it in Dock/Finder.
Real content is P8.2, the editable queue is P8.3, and sign-in/Settings are P8.5.

## 2. CarPlay — follow-ups after the real-car tests

Use the current iPhone build in CarPlay.

- Select Search: the keyboard should appear immediately when the vehicle permits text entry.
- Switch quickly from Search to another tab: the keyboard must not appear over the other tab.
- In Library/Playlists, select an album/playlist: its songs should open without starting audio. Test Play/Shuffle and
  a song further down the list; the queue must preserve the complete collection.
- When the vehicle restricts text entry, typing should become unavailable while existing search results remain playable.
  Start new searches when the vehicle permits them.
- In a long list, check Previous/Next in the navigation bar and advance beyond the first items. When switching between
  Full/Limited, pages should adapt to the new limit and return to the first page without stopping playback.

Shortening lists while the car moves is documented CarPlay behavior; approximately 13 items is not a universal
JellyBeat limit. The original P4.1–P4.9 implementation and resilience/real-car tests are already accepted.

## 3. Physical Apple TV — P5.1–P5.4 and P5.6

Pairing and installation with Xcode 27.2:

1. Connect Mac and Apple TV to the same network. On the TV, open **Settings > Remotes and Devices > Remote App and Devices**.
2. In Xcode, open **Xcode > Open Developer Tool > Device Hub > + > Pair Nearby Device… > Apple TV**.
3. Select the TV and enter its displayed PIN on the Mac. Pairing makes Developer Settings available; tvOS does not have
   the iPhone's Developer Mode switch.
4. Select the **JellyBeat-tvOS** scheme, your physical TV as the destination, and your team in Signing & Capabilities
   if requested. Run with **⌘R**. The project requires tvOS 18+.
5. Open JellyBeat on the TV and sign in with a password or Quick Connect. For normal use, run without `--ui-testing-tv`.

If the TV does not appear, check local discovery/Bonjour and IPv6 on the local network.
Sources: [Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub),
[Apple TV pairing](https://help.apple.com/xcode/mac/current/en.lproj/devbc48d1bad.html) and
[Developer Mode/tvOS](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device).

After installation:

- Visit Home, Library, Search, Now Playing and Settings using the Siri Remote.
- Check all six Home shelves, artwork and focus. Browse a long library and open an album, playlist and artist.
  Test Play/Shuffle, a song further down a collection and an artist mix; check streaming and the complete queue.
- In Now Playing, test play/pause, previous/next, shuffle/repeat, favorite and selecting another queue entry.
  Focus the timeline: left/right should seek by 10 seconds; up/down should leave that control.
- Search with the native keyboard and Siri Remote dictation. Check grouped results, playback and recent searches.
- Hold the TV button to open Control Center: check title, artwork, progress and play/pause.
- In Settings, change quality, clear the cache and sign out. Signing out should stop playback and clear the queue.

Simulator coverage already exercises navigation/focus and the main commands. Dictation, audio and Control Center
on a physical Apple TV remain unverified. Top Shelf is optional and has not been implemented.

## 4. iPhone — earlier checks accepted

The owner confirmed that item 4 is OK: Home shelf distinctions, player/mini-player gestures, Add to playlist
and the icon. These checks are closed.

## 5. Optional checks and overall status

- Multi-hour sessions, Opus/WebM sources and the favorite control on CarPlay/Watch have not been verified on hardware.
- The iPhone launch animation was accepted after two fresh installs without the debugger. Sign-in, streaming,
  queue/restoration, quality, server reporting and CarPlay resilience are also accepted.
- Phases 6 and 7 are deferred at the owner's request. Downloads/offline, the full cache, accessibility, Siri/App Intents
  and the remaining tasks in those phases are outside this round. After P8.1, the next Mac task is P8.2.
