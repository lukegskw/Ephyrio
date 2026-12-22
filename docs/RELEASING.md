# Releasing Ephyrio

## 1. Pre-flight checks

```bash
python3 scripts/check-localizations.py
python3 scripts/generate-notices.py --check
swift test --package-path Packages/JellyCore
```

If dependencies changed, regenerate `Shared/Resources/ThirdPartyNotices.txt` with `python3 scripts/generate-notices.py` (never edit it by hand).

## 2. macOS direct distribution (`.dmg`, Developer ID + Notarization)

Requires a **Developer ID Application** certificate in your login Keychain and an App Store Connect API key (`.p8`) configured in git-ignored `.env.local` (copy `.env.local.example`).

```bash
# Full universal (arm64 + x86_64) Release archive, DMG packaging, signing, notarization, stapling, and SHA-256:
./scripts/build-macos-dmg.sh

# Dry run without submitting to Apple Notary Service:
./scripts/build-macos-dmg.sh --skip-notarize
```

Outputs land in git-ignored `build/macos-direct/`:
- `Ephyrio-<version>-macOS.dmg`
- `Ephyrio-<version>-macOS.dmg.sha256`

Publish to GitHub Releases:

```bash
gh release create v<version> \
  build/macos-direct/Ephyrio-<version>-macOS.dmg \
  build/macos-direct/Ephyrio-<version>-macOS.dmg.sha256 \
  --title "Ephyrio <version>" \
  --generate-notes
```

The GitHub Pages site (`website/`) automatically reads the latest GitHub Release asset URL, version tag, and SHA-256 file.

## 3. App Store Connect (Fastlane `deliver`)

Metadata copy lives in `docs/release/METADATA.draft.json`. Requires Fastlane `>= 2.243.0` and `.env.local` with `ASC_KEY_ID`, `ASC_ISSUER_ID`, and `ASC_KEY_FILEPATH`.

```bash
python3 scripts/prepare-fastlane.py    # stage & validate into build/fastlane/
fastlane validate                      # offline Fastlane validation (screenshots + creative assets)
fastlane status                        # read-only App Store Connect status across iOS, macOS, tvOS
fastlane metadata_only                 # upload localized metadata only (platform:all|ios|mac|tv)
fastlane screenshots_only              # upload marketing screenshots only
fastlane creative_assets_only          # upload iOS header & search creative assets
fastlane push_all version:X.Y.Z        # push metadata + screenshots + iOS creative assets
```

Binary archives (`.ipa` / `.pkg`) are validated and uploaded through Xcode Organizer. Private App Review credentials, App Privacy questionnaires, and pricing/territories are managed in App Store Connect and never committed.

## 4. Store visual materials

Editable SVG sources live in `docs/design/logo/` and `docs/design/store/creative/`. Original demo covers live in `docs/release/media/covers/`.

To regenerate marketing screenshots or creative assets, place the raw app captures under `build/store-captures-backup/` (or set `EPHYRIO_CAPTURES_DIR`), then run:

```bash
python3 scripts/create-store-creative.py
python3 scripts/render-marketing-screenshots.py
python3 scripts/rebuild-release-materials.py   # optional --with-demo (requires rsvg-convert, magick, ffmpeg)
```
