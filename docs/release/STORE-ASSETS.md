# Store assets and video brief

Status (updated 2026-11-21): **120 real native screenshots** validated for iPhone/iPad/Mac/Apple TV (five scenes × six locales),
plus twelve localized social graphics and three App Store creative assets, all with editable SVG sources. Optional App Store product-page previews have not been produced; App Review demonstration videos are a separate deliverable.
These are owner-review drafts, not uploaded/accepted App Store assets.

Local galleries: `build/release-materials/screenshots/index.html`, `build/release-materials/promotional/index.html`
and `build/release-materials/creative/index.html`.
The generated `Ephyrio-Store-Kit-Draft.zip` packages the exports, metadata and this documentation. The separate
`Ephyrio-Demo-Catalog.zip` contains the original audio. Start with [HANDOFF.md](HANDOFF.md).

## Visual direction

Retain the original jellyfish, graphite surfaces, restrained green accent and warm secondary detail. Use actual app
captures with concise benefit headlines. Keep typography readable at store thumbnail size. Finalize the public name
before exporting lockups. Use fictional/original or explicitly licensed music, covers and artist portraits; do not
reuse commercial album artwork or recordings from the owner's private library in public marketing without rights.

Screenshots should show the actual UI. Generative art can supply original demo covers or backgrounds; it must not
invent controls, features or an interface that the app does not have. Keep editable composition sources and raw captures.

## Initial export targets

Apple currently accepts 1–10 screenshots per device size, PNG/JPEG without alpha. These chosen sizes are examples
from the accepted sets, checked 2026-11-15:

| Family | Initial screenshot size | Planned scenes per language |
|---|---|---|
| iPhone, Dynamic Island medium | 1206 × 2622, portrait | 5 |
| iPad, 13-inch | 2064 × 2752, portrait | 5 |
| Mac | 1280 × 800, native landscape 16:10 | 5 |
| Apple TV | 1920 × 1080, landscape | 5 |

Source: [Apple screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/).
Recheck the accepted sets before upload. Six languages with five scenes across four families produces **120 planned
exports**, now complete. CarPlay is described in the iOS store copy; no separate
CarPlay screenshot export is claimed. It
does not have a separate app record. Recheck special iPhone Duo requirements if release moves to April 2027 or later.

## Exported scene list

| Order | iPhone/iPad | Mac | Apple TV |
|---|---|---|---|
| 1 | Home | Home + persistent player | Home shelves |
| 2 | Search results | Albums | Library categories |
| 3 | Now Playing | Search | Search results |
| 4 | Editable queue | Artists | Now Playing + timeline |
| 5 | Completed Downloads | Queue inspector | Queue popover |

Downloads are an iPhone feature. Do not imply offline audio downloads on Mac/TV. Show Siri only as actually shipped
and accepted; never advertise Phase 7 lyrics, equalizer, crossfade, widgets or multi-server as part of this release.

Six localized 16:9 and 1:1 social graphics are exported from the existing vector identity and actual iPhone player
capture. They use the original demo covers. These promotional files are separate from App Store screenshot slots.
Use official Apple badges only under their applicable usage rules. No badge or "available now" claim before release.

## Product-page header and search results

Three original vector compositions now use the Ephyrio jellyfish/headphones, graphite/green/gold palette, flowing
lines and an outlined brand name. They have no language-specific copy, so the same files serve all six store locales.
The existing logo is reused; no new AI-generated branding or invented app UI is involved.

| Placement | PNG filename | Canvas | Apple art safe area (x, y, width, height) |
|---|---|---|---|
| Product-page header | `creative/header.png` | 3840 × 1646 | 1097, 493, 1646, 661 |
| Search results | `creative/search-results.png` | 3840 × 2560 | 836, 765, 2168, 1030 |
| Universal alternative for both | `creative/universal.png` | 5244 × 2950 | 1921, 660, 1402, 962 |

Source: [Apple creative specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/creative-assets-specifications/).
The export tool checks source annotations, actual rendered essential-artwork bounds, dimensions, RGB/no alpha and
source/output hashes. Full compositions and safe-area crops were inspected. Open the gallery to compare them; files
under `creative/review/` are inspection crops, not uploads. Use either the dedicated header/search pair or the
universal alternative. Owner review of Apple's actual device/orientation previews remains required before submission.

Editable self-contained SVGs are tracked in `docs/design/store/creative/`; letters are outlined so these exports do
not depend on a locally installed typeface. Regenerate with `python3 scripts/create-store-creative.py`.

## Optional app previews

Videos are optional. Apple's upload requirements include **15–30 seconds**, up to **500 MB**, and landscape for Mac/TV.
Prepare distinct platform captures; use the accepted video resolution for the device family rather than assuming it
equals screenshot resolution. Export and validate the codec, dimensions, duration and frame rate against
[Apple's preview specification](https://developer.apple.com/help/app-store-connect/reference/app-information/app-preview-specifications/).

Suggested 25-second storyboards, based on the working app:

| Time | iPhone | Mac | TV |
|---|---|---|---|
| 0–5 s | Browse Home | Browse library | Browse shelves |
| 5–10 s | Search/open an album | Search/open album | Open album |
| 10–17 s | Play/pause + queue | Queue + a keyboard action | Player + timeline seek |
| 17–22 s | Open completed Downloads | Organize a playlist | Search/favorites |
| 22–25 s | Return to the actual player | Return to the player | Return to Now Playing |

Use owned/licensed audio or a silent cut with captions; retain separate narration/caption tracks for localization.
Provide localized poster frames and review legibility on a physical screen. A storyboard is not a finished video.

## Export checks

Validate dimensions, no alpha, color profile, spelling, locale, accurate feature claims and the complete status of
each capture. Keep authentication credentials/server addresses and DEBUG panels out of public media. Confirm that
the raw capture is from the app and that final compositions do not conceal material differences from release behavior.

## Reproduce and remaining limits

The current store kit can now be reconstructed **without rerunning the app**:

```sh
python3 scripts/rebuild-release-materials.py
```

The original 120 native screenshot PNGs and their checksum manifest are preserved in `docs/design/store/captures/`.
Full dependency/source/optional demo-audio instructions are in [REGENERATING.md](REGENERATING.md). The workflow below
is for capturing a later UI revision, not a prerequisite for restoring the current kit.

`scripts/capture-store.py` installs Debug builds on the task-owned simulators listed in the ignored
`build/release-materials/capture-devices.json`. It copies original cover/audio fixtures into their cache, chooses the
real view/language, polls for pixel stability, checks visible text with offline Vision OCR, and exports RGB PNGs.
Only fictional local metadata is used; no authentication or real stream is opened. Completed-download file sizes
come from the actual original audio, rather than the three-byte unit-test fixture. No switches/artwork ship in Release.

```sh
python3 scripts/capture-store.py --products /path/to/Xcode/Build/Products
python3 scripts/capture-store.py --verify
python3 scripts/create-store-creative.py
python3 scripts/create-release-materials.py --graphics --package
```

The run initially caught duplicate TV scenes: the system app switcher was stable while the app was opening. OCR
now requires actual app content, with a bounded foreground activation, before accepting a shot. All 120 final
captures pass dimensions/RGB/no-alpha/unique-scene checks. A deliberately incorrect dimension was rejected.
All six languages' contact sheets and full-resolution representatives were visually inspected; editorial acceptance
still belongs to the owner. The iPad system status-bar date can follow the device language while the app override differs.

Mac attempts on November 15 initially stalled in `_libsecinit_appsandbox`. AppKit cache snapshots lacked the native
sidebar and were rejected/deleted; the exporter was removed. On November 16 the owner opened Ephyrio, native window
access worked, and all thirty Mac captures were obtained through CUA with the complete sidebar/controls visible.
The app was returned to normal onboarding with System language selected. No security permission or sandbox setting
was changed, and no real library metadata/credentials entered the store captures.

To reproduce the Mac presentation, use
`capture-store.py --present-mac --locale en-US --scene home --products /path/to/Xcode/Build/Products` to present one
silent native scene. Capture the real window through CUA and navigate Home/Albums/Search/Artists/Queue. Repeat for
the six app-language overrides. Retain the native 1280×800 size. CUA can supply JPEG bytes even when a caller named
the raw file .png; the importer checks decoded dimensions and exports opaque RGB PNGs without resizing the UI:

```sh
python3 scripts/capture-store.py --import-mac build/release-materials/mac-native
python3 scripts/capture-store.py --verify
```

Default verification includes all four families. Raw capture intermediates remain ignored; the final native PNG source snapshot/checksums are now versioned, while
the recreated gallery/contact sheets remain in the ignored release-materials directory. Full-resolution representatives and the complete
contact sheet were inspected; final editorial/marketing approval remains with the owner.
