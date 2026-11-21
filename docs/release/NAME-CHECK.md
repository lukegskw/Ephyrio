# Ephyrio preliminary name check

Checked 2026-11-15. The owner likes Ephyrio and requested an availability check. This section records the preliminary check. The owner subsequently created the Ephyrio App Store record and authorized the rename; see the update below.

| Check | Observed result | Limit |
|---|---|---|
| Published iOS apps: US, Brazil, Germany | No exact Ephyrio app title in Apple Search API results; US fuzzy matches were unrelated. | Unpublished/reserved names and other territories are not covered. |
| Published Mac apps: US | No results from Apple's macSoftware search. | Not a reservation or trademark check. |
| ephyrio.com | Registry RDAP returned HTTP 404, no registration record. | Suggests unregistered; registrar availability/premium/reserved status and price are not confirmed. |
| ephyrio.app | Registry RDAP returned HTTP 404, no registration record. | Same limitation; no domain was purchased or reserved. |
| Music use | An artist uses the exact name EPHYRIO on Apple Music and Amazon Music. | This is relevant existing music use; it does not by itself decide legal availability for software. |
| Trademark lead | Trademarkia indexes EPHYRIO, US application 99249526, class 11, sanitary/lighting products. | The USPTO API required authentication; the entry's current official status was not independently verified. |
| EU/global trademark clearance | Indexed web searches did not provide a definitive official result. | No comprehensive EUIPO, WIPO or similar-name clearance was completed. |

## Evidence and conclusion

- [Apple iOS search, US](https://itunes.apple.com/search?term=Ephyrio&entity=software&country=us&limit=50),
  [Brazil](https://itunes.apple.com/search?term=Ephyrio&entity=software&country=br&limit=50),
  [Germany](https://itunes.apple.com/search?term=Ephyrio&entity=software&country=de&limit=50),
  [Mac, US](https://itunes.apple.com/search?term=Ephyrio&entity=macSoftware&country=us&limit=50).
- Registry endpoints were resolved from [IANA RDAP bootstrap](https://data.iana.org/rdap/dns.json):
  [ephyrio.com](https://rdap.verisign.com/com/v1/domain/ephyrio.com),
  [ephyrio.app](https://pubapi.registry.google/rdap/domain/ephyrio.app).
- [EPHYRIO release on Apple Music](https://music.apple.com/us/album/1852630567) and
  [EPHYRIO on Amazon Music](https://music.amazon.com/albums/B0G4PRJDKX).
- [Secondary trademark index](https://www.trademarkia.com/ephyrio-99249526);
  [official USPTO TSDR entry point](https://tsdr.uspto.gov/#caseNumber=99249526&caseSearchType=US_APPLICATION&caseType=DEFAULT&searchType=statusSearch).

Ephyrio is a candidate, not a cleared/reserved name. App search and domain registration are separate from trademark
rights. Verify the official register and relevant similar names before investing in final promotional assets; confirm
Apple's acceptance by creating/reserving the chosen app name in App Store Connect. No such record was created here.

The biological inspiration is *ephyra*, the juvenile jellyfish stage; Ephyrio itself is a coined variation.
[Smithsonian explanation](https://ocean.si.edu/ocean-life/invertebrates/jellyfish-born).
Jellyfin's [branding policy](https://jellyfin.org/docs/general/contributing/branding/) discourages Jelly+word names
and allows interoperability references in subtitles/descriptions. It does not explicitly prohibit JellyBeat.
At the time of this preliminary check, the bundle ID and CarPlay entitlement were unchanged pending the owner's
decision; the owner later chose Ephyrio and created its App Store Connect record (see the update below).

**App Store review update (2026-11-21):** Apple rejected the macOS listing under Guideline 4.1(c) because its English
(US) subtitle was `Your Jellyfin music player`. Regardless of Jellyfin's own allowance for interoperability
references, the owner chose to remove the brand from every App Store subtitle. The selected localized copy is in
[METADATA.draft.json](METADATA.draft.json); compatibility is explained in the descriptions instead.


## Owner decision after the preliminary check

On 2026-11-15 the owner reported creating Ephyrio in App Store Connect with bundle `com.gigliodev.ephyrio` and Apple
ID `6835109205`, and authorized updating the application/project. The name-selection/App Store record step is now
owner-confirmed. The earlier domain and trademark observations remain limited to the checks described above;
creating the store record does not establish domain ownership or legal clearance. No further name decision is needed
for implementation. New capabilities/provisioning must target the new App ID (ADR-035).
