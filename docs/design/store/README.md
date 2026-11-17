# Versioned store design sources

These files are source material. Generated upload packages still belong in ignored `build/`.

- `creative/`: three self-contained editable SVG compositions for Apple's product-page header, search results and
  universal placement. The original Ephyrio mark is embedded as vector paths. The Ephyrio brand name is outlined
  from Helvetica Neue Bold; rendering these SVGs requires no installed font or image-generation service. There is
  no translated copy, so the same art can be reused in all six supported store languages.
- `captures/`: the 120 native public-fixture PNGs captured on November 15–16 for version 1.0 (1), preserved exactly.
  The snapshot is approximately 61.5 MiB, with every file under 2 MB. These are source screenshots, not build binaries.
  `manifest.json` records dimensions, SHA-256 and provenance. The Mac images were obtained through native CUA window
  captures; the other families are native simulator captures. No private server/account data is included.

This snapshot allows rebuilding the existing store kit without repeating interactive Mac captures. It does not
create new screenshots automatically when the app's interface changes. Capture/review the revised actual views and
replace their source PNGs and manifest together when publishing a new visual revision.

See [regeneration instructions](../../release/REGENERATING.md). The original logo files remain in
[`../logo/`](../logo/); synthesized demo audio and its original cover sources are documented in
[release/media](../../release/media/README.md).
