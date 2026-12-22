# Automated App Store Connect uploads (Fastlane)

Ephyrio (`com.gigliodev.ephyrio`, Apple ID `6835109205`, Team `Q2U989KS97`) uses **Fastlane `deliver`** to stage, validate, and upload localized metadata, marketing screenshots, and iOS Product Page Header / Search results creative assets across **iOS (iPhone + iPad + Apple Watch)**, **macOS**, and **tvOS** using an App Store Connect API Key (`.p8`).

See **ADR-043** in [DECISIONS.md](../DECISIONS.md) for the architecture rationale.

## Prerequisites

1. **Fastlane >= 2.243.0** (earlier releases such as `2.229.1` do not recognize `1206×2622`, `2064×2752`, or `416×496`):
   ```sh
   brew upgrade fastlane
   fastlane --version
   ```
2. **App Store Connect API Key** (`.p8` with *Admin* or *App Manager* access to Ephyrio):
   ```sh
   cp .env.local.example .env.local
   ```
   Fill in `ASC_KEY_ID`, `ASC_ISSUER_ID`, and `ASC_KEY_FILEPATH`. `.env.local` and `*.p8` are git-ignored; never commit or print them.
3. **Rendered marketing screenshots** (whenever UI or screenshot copy changes):
   ```sh
   python3 scripts/render-marketing-screenshots.py
   ```
   Output lives in `build/release-materials/marketing-screenshots/<Family>/<locale>/*.png`.

## Single sources of truth

Do not edit files under `build/fastlane/` directly — `scripts/prepare-fastlane.py` regenerates them from:

- Metadata copy: [METADATA.draft.json](METADATA.draft.json)
- Marketing screenshots: `build/release-materials/marketing-screenshots/` (rendered by `scripts/render-marketing-screenshots.py`)
- iOS creative assets: `build/release-materials/creative/` (rendered by `scripts/create-store-creative.py`)

### Adding `release_notes` ("What's New")

`docs/release/METADATA.draft.json` is aligned to `1.0.3` and includes platform-scoped `release_notes` across all nine locales (`iOS`, `macOS`, `tvOS`), keeping platform-specific features (such as Chromecast and Apple Watch) strictly inside `iOS`. For future updates, update `version` and each locale's `release_notes`:

- Shared across all three platforms (plain string):
  ```json
  "release_notes": "Synced lyrics from your Jellyfin server, Chromecast on iOS, and Apple Watch companion remote."
  ```
- Platform-specific (object keyed by `iOS`, `macOS`, `tvOS`, or lowercase equivalents):
  ```json
  "release_notes": {
    "iOS": "Synced lyrics, Chromecast casting, and Apple Watch companion remote.",
    "macOS": "Synced lyrics and keyboard shortcut improvements.",
    "tvOS": "Synced lyrics designed for the living room."
  }
  ```

When omitted or empty, `release_notes.txt` is not generated and existing App Store Connect text is left untouched.

## Commands

Run all commands from the repository root.

### Read-only checks and staging

```sh
# Stage metadata + screenshots + iOS creative assets into build/fastlane/ and validate limits + RGB PNG headers
python3 scripts/prepare-fastlane.py

# Stage + validate every screenshot and creative asset placement through Fastlane (offline)
fastlane validate
fastlane validate creative_mode:universal

# Inspect live/editable versions, locales, screenshot display types, and iOS creative asset placements
fastlane status

# Pull existing App Store Connect metadata into build/fastlane/pulled/
fastlane pull_metadata
fastlane pull_metadata platform:tv
fastlane ios pull_metadata
fastlane mac pull_metadata
```

By default, `pull_metadata` removes `review_information/` after downloading so private App Review credentials are not left on disk. Pass `include_review_info:true` only when you intentionally need it locally.

### Uploads (mutates App Store Connect)

Uploads default to `skip_binary_upload: true`, `submit_for_review: false`, and `overwrite_screenshots: true` (when uploading screenshots).

```sh
# Metadata only across all three platforms
fastlane metadata_only

# Metadata only for a single platform (or updating live-editable fields)
fastlane metadata_only platform:mac
fastlane metadata_only platform:ios edit_live:true
fastlane ios metadata_only
fastlane mac metadata_only

# Screenshots only (requires an editable version on App Store Connect)
fastlane screenshots_only
fastlane screenshots_only platform:tv
fastlane ios screenshots_only
fastlane mac screenshots_only

# iOS creative assets only (Product Page Header + Search results; editable version required)
fastlane creative_assets_only
fastlane creative_assets_only creative_mode:universal
fastlane ios creative_assets_only

# Metadata, screenshots, and iOS creative assets across all three platforms
fastlane push_all
fastlane push_all version:1.0.4
fastlane push_all platform:ios version:1.0.4
fastlane push_all skip_creative_assets:true
```

Passing `version:X.Y.Z` tells `deliver` to ensure that App Store version exists (creating it if needed) before uploading. Without `version`, `deliver` edits the currently editable version for each platform.

## Screenshot mapping

`scripts/prepare-fastlane.py` stages images into `build/fastlane/screenshots/<platform>/<locale>/<nn>_<device>.png` and validates exact 8-bit RGB PNG dimensions with no alpha channel:

| Platform folder | Source family | Filename token | Dimensions | Fastlane / ASC `DisplayType` |
|---|---|---|---|---|
| `ios` | `iPhone` | `iphone` | `1206×2622` | `APP_IPHONE_61` |
| `ios` | `iPad` | `ipadPro129` | `2064×2752` | `APP_IPAD_PRO_3GEN_129` |
| `ios` | `Watch` | `watch` | `416×496` | `APP_WATCH_SERIES_10` |
| `macos` | `Mac` | `mac` | `1280×800` | `APP_DESKTOP` |
| `tvos` | `TV` | `tv` | `1920×1080` | `APP_APPLE_TV` |

## iOS creative assets (Header & Search results)

Fastlane `2.243.0` natively uploads creative assets via `Deliver::UploadCreativeAssets` (`PRODUCT_PAGE_HEADER_ASSET` and `APP_STORE_SEARCH_RESULTS_ASSET`, placement group `DEFAULT_PROFILE`). Apple only supports these slots on **iOS/iPadOS** and requires an **editable** App Store version (not `edit_live:true`).

| Mode (`creative_mode`) | File | Dimensions | Placement type(s) |
|---|---|---|---|
| `dedicated` (default) | `header.png` | `3840×1646` | `PRODUCT_PAGE_HEADER_ASSET` |
| `dedicated` (default) | `search-results.png` | `3840×2560` | `APP_STORE_SEARCH_RESULTS_ASSET` |
| `universal` | `universal.png` | `5244×2950` | Both placements (uploaded once and reused) |

`scripts/prepare-fastlane.py` validates every file as an 8-bit RGB PNG without alpha and writes `build/fastlane/creative/placements.json`. `push_all` includes creative assets on iOS by default (pass `skip_creative_assets:true` to skip them).

## Limits and safety

- **Not uploaded by `deliver`:** binary archives (`.ipa`/`.pkg` uploaded via Xcode Organizer), App Privacy questionnaires, pricing/territories, and private App Review credentials.
- **No `platform :tv` Fastfile block:** Fastlane only defines `[:ios, :mac, :android]` as official Fastfile platforms. Use `platform:tv` on the top-level lanes (`fastlane status`, `fastlane pull_metadata platform:tv`, `fastlane push_all platform:tv`, etc.) to avoid unsupported-platform warnings.
- **Secrets:** `.env.local`, `*.p8`, `/build/`, `fastlane/report.xml`, and `fastlane/Preview.html` are git-ignored.
