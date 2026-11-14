# CarPlay list limits while driving

Updated 2026-11-14.

The restriction exists: vehicles can limit lists and the keyboard, and CarPlay enforces those rules.
The limit is not universally 13. Apple documents that
[`CPListTemplate.maximumItemCount`](https://developer.apple.com/documentation/carplay/cplisttemplate/maximumitemcount)
depends on vehicle restrictions and must be read at runtime; notifications come from
[`CPSessionConfiguration`](https://developer.apple.com/documentation/carplay/cpsessionconfiguration).

The earlier explanation was incomplete. In addition to the platform restriction, the app had an adaptation gap:
Library/Playlists retained the limit read at connection and did not respond to changes. A large page could be truncated
before its Next Page row. No vehicle diagnostic was collected to establish the exact cause of the observed 13 entries.

The fix re-reads capacity, rebuilds pages when it changes and also provides Previous/Next in the navigation bar.
Navigation therefore does not rely solely on a row at the end of the list. System restrictions remain enforced.
Tests traverse every artist in a simulated library with reduced capacity and verify expansion when the limit is lifted.
Confirmation in the real car remains pending.

## What Apple Music and Spotify offer

- [Apple recommends More or Siri for options missing from certain lists while driving](https://support.apple.com/en-euro/guide/iphone/iphebcc8e9e6/27/ios/27).
  This is not a promise of unrestricted visual library browsing while moving.
- [Spotify documents playback by name using Siri](https://support.spotify.com/na-en/article/siri-and-spotify/):
  songs, artists, albums and playlists. A
  [historical Spotify moderator response about the same list truncation](https://community.spotify.com/forum/en/discussion/4703592/while-using-carplay-it-will-only-load-the-first-10-playlists-no-more-but-other-times-it-works)
  attributes it to the car's CarPlay integration. The current Spotify interface was not inspected in full.

JellyBeat now offers adaptive pagination with navigation-bar controls, alongside the existing Recent/Favorites Home
shortcuts. An A–Z index and Siri playback would reduce navigation through large libraries, but neither is implemented.
Typed search continues to depend on the vehicle's permission.
