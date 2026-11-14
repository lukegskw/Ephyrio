# Owner test checklist

Updated 2026-11-14. Previous iPhone, real-car CarPlay and physical Apple TV functional checks are accepted, apart from
the follow-ups below. Install/run the latest build for each platform; report the action and result if something fails.

## 1. Mac — accepted

The owner confirms that the Mac icon is now correct (2026-11-14). P8.1, the silent preview and the icon follow-up are
closed; no repeat is requested. Mac content, queue editing and login remain P8.2/P8.3/P8.5 and were not started.

## 2. CarPlay — browsing accepted, Siri voice pending

The owner accepts A–Z browsing, adaptive paging, song browsing and automatic Search in CarPlay Simulator. Siri voice
was not tested there; the owner will try it in the car. Only the latest presentation changes need another quick look:

- A–Z entries now use a list icon, with correct proportions instead of squeezed “Abc” lettering.
- The native Siri assistant is first in **Library, Playlists and Search**, including the grouped Search Results list.
  Switch Limited/Normal: it should stay first. Search keeps its automatic keyboard; return from the keyboard or use
  Limited mode to see the Search root's Siri option. No unsupported assistant cell is injected into the system keyboard.
- Signed-out/disconnected templates remove the assistant. The shared intent handler and playback behavior are unchanged.

For the pending real-car voice check: enable Siri in JellyBeat's iPhone Settings if needed, then use the assistant row
or vehicle Siri button. Examples in Siri's configured language: “Play AC/DC on JellyBeat”, “Play the album Dark Asylum
on JellyBeat”, “Play the playlist <name> on JellyBeat”. Try a song, an ambiguous name, shuffle and resuming the queue.
Also check the phone locked after its first unlock. An expired account should require sign-in; missing content or an
unavailable server must not start unrelated music.

The hosted tests verify intent/template behavior, not actual Siri voice recognition or head-unit rendering.
[CARPLAY-LIMITS.md](CARPLAY-LIMITS.md) records the platform restrictions and implementation boundaries.

## 3. Apple TV — presentation cleanup

Existing physical TV functionality is accepted. The latest request removes:

- Repeated navigation headings below the five root tabs. Album/artist/playlist and other drill-down titles remain.
- The visible “Left or right to seek…” instruction. The compact timeline keeps its bar and both times; left/right still
  seeks ten seconds and up/down leaves the timeline. The instruction remains available as an accessibility hint.
- Normal “Playing”/“Paused” text under Queue/Favorite. The play/pause button conveys its action; useful buffering/error
  messages still appear when needed.

Check the new layout on the TV. Simulator remote tests and reviewed screenshots cover root navigation, playback,
focused/unfocused seeking and the requested text removals. Native icon/neutral controls remain in place; dynamic Top
Shelf stays deferred.

For installation on a previously paired TV: select **JellyBeat-tvOS**, choose the physical Apple TV destination and run
with Command-R, without `--ui-testing-tv`. The project requires tvOS 18+. To pair another TV, use **Settings > Remotes
and Devices > Remote App and Devices** on the TV, then **Xcode > Open Developer Tool > Device Hub > + > Pair Nearby
Device… > Apple TV** on the Mac, and enter the TV's PIN. Pairing exposes Developer Settings; tvOS has no separate
iPhone-style Developer Mode switch. See Apple's [Device Hub guide](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub),
[pairing help](https://help.apple.com/xcode/mac/current/en.lproj/devbc48d1bad.html) and
[Developer Mode documentation](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device).

## 4. Earlier iPhone checks — accepted

Home shelf distinctions, player gestures, Add to playlist and icon checks are accepted. No repeat is requested.
Phases 6/7 remain deferred, except the Siri playback work explicitly requested with this CarPlay follow-up.
