# Regenerate the store materials

`build/release-materials/` is intentionally ignored: it contains rendered copies, ZIPs and temporary capture/build
artifacts. Everything needed to reconstruct the store kit is now versioned outside that directory. No signing
identity, Xcode build, live server, login or image-generation request is required to reconstruct the existing kit.

## One-command store kit

On macOS, use Python 3.9+ and the existing external rendering tools. If they are absent:

```sh
brew install librsvg imagemagick ffmpeg
```

From the repository root:

```sh
python3 scripts/rebuild-release-materials.py
```

This restores the original 120 screenshot PNGs, validates their checksums/dimensions, recreates their gallery/contact
sheets, renders three App Store creative assets and twelve social graphics, exports eighteen localized metadata
sets and writes `build/release-materials/Ephyrio-Store-Kit-Draft.zip` with per-file SHA-256 checksums.

To also regenerate the separate original demo audio/ZIP:

```sh
python3 scripts/rebuild-release-materials.py --with-demo
```

The twelve recordings are synthesized locally; this takes longer. The four original AI-generated cover PNGs are
already versioned, so they are reused rather than requesting new images. Regenerating audio never deploys it to NAS
or changes the running Jellyfin catalog. FFmpeg/ffprobe are required only for this optional audio step.

To prove reconstruction without using an existing export directory:

```sh
python3 scripts/rebuild-release-materials.py --output build/release-materials-clean
```

## Sources in Git

| Material | Versioned source |
|---|---|
| Header/search/universal artwork | `docs/design/store/creative/*.svg` |
| Original native screenshot snapshot | `docs/design/store/captures/` and its SHA-256 manifest |
| App identity | `docs/design/logo/` |
| Six-language metadata | `docs/release/METADATA.draft.json` |
| Social layouts and copy | `scripts/create-release-materials.py` |
| Demo recordings/compositions | `scripts/create-demo-catalog.py` |
| Original demo cover images/prompts | `docs/release/media/covers/`, `cover-prompts.json` |
| Capture fixtures | `Shared/Components/StoreCaptureMode.swift`, `SharedUITests/`, platform UI tests |
| Native capture workflow | `scripts/capture-store.py`, `scripts/recognize-capture.swift`, [STORE-ASSETS.md](STORE-ASSETS.md) |

Edit localized App Store names, subtitles, descriptions, promotion and keywords in `METADATA.draft.json`.
Files under `build/release-materials/metadata/` are generated and ignored by Git; regenerate the kit after edits so
the copy ready for App Store Connect matches the tracked source. To stage and upload localized metadata and marketing
screenshots automatically via Fastlane `deliver`, see [FASTLANE.md](FASTLANE.md).

The screenshot snapshot is intentionally versioned: rendering scripts alone could not recover those exact Mac
window pixels after deleting `build/`. Raw CUA JPEG intermediates are no longer required to reconstruct the PNGs.
Archives, provisioning profiles, private logs and credentials remain outside Git. The ZIP includes generated
upload PNGs/SVGs and release documentation, not a second copy of the entire screenshot-source directory.

## Regenerate only the new creative assets

```sh
python3 scripts/create-store-creative.py
python3 scripts/create-store-creative.py --verify
```

Output: `build/release-materials/creative/`. Upload `header.png` to Header and `search-results.png` to Search results,
or use `universal.png` for both. Reuse the same files in every store locale. The gallery and `review/` crops help
inspect the required safe areas; the crops themselves are not upload assets. Preview actual device/orientation
treatments in App Store Connect before submitting. See [Apple's creative specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/creative-assets-specifications/).

## What regeneration guarantees

Source screenshot PNGs are restored byte-for-byte and checked against the versioned manifest. Creative sources have
outlined brand lettering and no font dependency. Rendered social graphics use the existing system font layout.
Rasterizer/font/encoder versions can change rendered bytes, and ZIP entry timestamps can differ; the pipeline checks
the actual files' new checksums, dimensions and opaque RGB format. Demo audio encoders can likewise change file
bytes between FFmpeg versions. Do not promise identical ZIP hashes across toolchains.

The retained screenshot snapshot reflects the captured UI revision. To show a later interface, recapture the real
app, visually review it, and update the source PNGs/manifest; never generate a fictional interface from these images.
