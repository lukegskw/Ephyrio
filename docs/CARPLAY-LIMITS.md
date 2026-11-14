# CarPlay list limits while driving

Updated 2026-11-14.

Vehicles can restrict lists and the keyboard. Apple documents that
[`CPListTemplate.maximumItemCount`](https://developer.apple.com/documentation/carplay/cplisttemplate/maximumitemcount)
depends on vehicle restrictions; apps receive changes through
[`CPSessionConfiguration`](https://developer.apple.com/documentation/carplay/cpsessionconfiguration).
Approximately 13 entries is not a universal platform limit.

The owner confirmed that normal mode restores all entries, but the added Previous/Next navigation-bar buttons do
not appear on their head unit. We have not captured that vehicle's reported capacity. Header navigation is therefore
an optional convenience, not the primary way to reach the library.

## JellyBeat's alternatives

- **Library > Artists A–Z / Albums A–Z:** choose a short group, then a letter. These steps replace the contents of one
  template; opening an artist, album and its songs still fits the navigation-depth budget. Numbers/symbols start at
  `#`; the final letter includes names sorting after Z. Boundaries use the server's existing alphabetical offsets,
  including its treatment of leading articles and accents. Only the requested window is downloaded.
- **Short driving pages:** while `.lists` is restricted, the app uses at most 12 rows, or the smaller reported native
  capacity. Twelve is a conservative app presentation choice, not a claim about every vehicle. Previous/Next rows
  come before content in this mode, so truncating the tail cannot hide Next. Changes reset to page zero and preserve
  playback. Normal mode continues to use native capacity.
- **Siri:** ask for a named song, album, artist or playlist on JellyBeat. The Library, Playlists and Search roots (plus grouped Search Results) offer the system assistant
  cell first, with the same placement after vehicle-limit changes. Enable Siri from JellyBeat's iPhone Settings when needed. In-app `INPlayMediaIntent` handling uses the same
  authenticated library and player as the phone/CarPlay. Duplicate names are disambiguated; selected identifiers are
  temporary and account-scoped. A newer phone/CarPlay play request supersedes a pending Siri lookup. Albums/playlists preserve their complete queue and support shuffle; artists use the existing Most Played route. A nameless request
  resumes an existing queue. Authentication/network failures return a Siri error rather than starting unrelated music.
- Recent/Favorites on Home remain quick routes. Typed Search still depends on permission to use the keyboard.

Siri currently supports named music and queue resumption; genre/mood requests, queue insertion, speed changes,
Spotlight indexing and interaction donations are outside this follow-up. The owner accepts A–Z browsing/paging in CarPlay Simulator; Siri voice recognition and first-use authorization
will be checked in the car. Automated tests exercise matching, ambiguity,
account changes, superseded requests, intent dispatch, bounded index pages and all catalog windows.

Apple's [in-app SiriKit configuration](https://developer.apple.com/documentation/xcode/configuring-siri-support)
and [app-delegate dispatch](https://developer.apple.com/documentation/uikit/uiapplicationdelegate/application(_:handlerfor:))
allow resolving/confirming/handling directly in an iOS 14+ multi-scene app; JellyBeat does not need an Intents extension
or another player process. The iPhone signing profile must include the Siri capability as well as CarPlay Audio.

## What Apple Music and Spotify offer

- [Apple recommends More or Siri for options missing from certain lists while driving](https://support.apple.com/en-euro/guide/iphone/iphebcc8e9e6/27/ios/27).
  This does not promise unrestricted visual library browsing while moving.
- [Spotify documents named playback using Siri](https://support.spotify.com/na-en/article/siri-and-spotify/): songs,
  artists, albums and playlists. The current Spotify CarPlay interface was not exhaustively inspected.

These documented voice routes informed JellyBeat's implementation. We do not claim that either app uses JellyBeat's
index layout, or that an app can disable a vehicle's restrictions.
