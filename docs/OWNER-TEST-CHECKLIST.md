# Owner test checklist

Updated 2026-11-14. Previous iPhone, real-car CarPlay and physical Apple TV functional checks are accepted, apart from
the follow-ups below. Install/run the latest build for each platform; report the action and result if something fails.

## 1. Mac — accepted shell, icon cache follow-up

The source PNGs, compiled ICNS and macOS `NSWorkspace` icon for the built app contain the shared artwork without a
white margin. The previously supplied Mac PNG did contain opaque white corners. The current registered system icon
was inspected; it is graphite to the edge of the system mask. The built bundle was re-registered with Launch Services,
without clearing global caches. This points to an older/cached Dock image; the owner's Dock itself was not captured.

Quit JellyBeat fully with Command-Q, then run the current **JellyBeat-macOS** build. If a pinned item still shows the
old frame, remove that Dock item and add the current app from Xcode's Products > JellyBeat > Show in Finder.
The normal system edge highlight is expected; the old thick white frame is not in the artwork.

P8.1 and the agent's silent preview are accepted. Mac content, queue editing and login remain P8.2/P8.3/P8.5.

## 2. CarPlay — new A–Z and Siri routes

Album/playlist song browsing and automatic Search activation are accepted. The owner reports that header
Previous/Next are absent on the head unit, so use these routes in the latest iPhone build:

- **Library > Artists A–Z / Albums A–Z:** choose a group and a later letter, such as M or Z. Try `#` and an empty letter.
  “A–Z Index” returns to the groups without adding a navigation level. Open an artist/album and its songs; browsing
  must leave the current music alone until Play/Shuffle/a song is selected.
- With the vehicle's **Limited** mode, Next/Previous page rows should be at the beginning of a long list. Reach a
  later page and a later alphabet letter. Changing Limited/Normal should re-page without stopping playback. The app
  chooses up to 12 rows while limited, also respecting any smaller native limit; this is not a universal CarPlay cap.
- In JellyBeat's iPhone **Settings > Siri**, select **Enable Siri** if needed. Allow Siri when iOS asks. Use the system
  assistant row in CarPlay's Library or the vehicle's Siri button. Examples, in Siri's configured language:
  “Play AC/DC on JellyBeat”, “Play the album Dark Asylum on JellyBeat”, “Play the playlist <name> on JellyBeat”.
  Also try a song, a duplicate album name (Siri should clarify), shuffle and resuming the existing queue.
- Check a voice request with the phone locked after its first unlock. A signed-out/expired account should require
  opening/signing into the app. No matching content or an unavailable server must not play an arbitrary result.

Siri voice recognition and the actual head-unit restrictions cannot be established by the hosted intent/template
tests. [CARPLAY-LIMITS.md](CARPLAY-LIMITS.md) records the documented restrictions and implementation boundaries.

## 3. Apple TV — accepted functionality, new visual fixes

The owner reports that the physical TV functions work. Only these follow-ups need another look:

- On the TV Home screen, JellyBeat should have its jellyfish/headphones icon instead of the placeholder. The asset now
  contains native foreground/background layers, with the same artwork as the other platforms.
- Now Playing controls should be neutral; green remains a small accent for progress and active shuffle/repeat.
- Focus and leave the timeline: the bar, both times and the seek hint must remain visible. Left/right must still seek
  ten seconds; up/down must leave the timeline. Check a long title too.

The agent reviews simulator screenshots and runs real XCUIRemote tests. Physical visual acceptance of these changes
remains open. Dynamic Top Shelf is still deferred; the icon's static branding images do not add an extension.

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
