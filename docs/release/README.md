# Apple store release preparation

Prepared 2026-11-15; review status updated 2026-11-21. The owner created Ephyrio in App Store Connect: bundle
`com.gigliodev.ephyrio`, Apple ID **6835109205**. The owner reports iOS 1.0 ready for distribution and macOS 1.0
rejected under Guideline 4.1(c) for the former Jellyfin subtitle. The last shared App Store Connect view showed tvOS
awaiting review; verify its current status before acting. The owner selected localized replacement subtitles; they
are in [METADATA.draft.json](METADATA.draft.json). App Store Connect has not been changed by this documentation update.
The owner accepts the previous functional corrections and confirms Apple Developer/App Store Connect access.
The first version will be free; an optional subscription for future advanced features is a later project.

## Release order

| Step | Work the agent can prepare | Owner participation |
|---|---|---|
| 1. Product identity | Check candidate names and prepare the final display name, icon exports and copy. | Choose the public name after reviewing the findings. |
| 2. Localization | Translate the app and store materials; implement system default plus a selectable language; check layouts. | Review terminology and help obtain native-language editorial checks. |
| 3. Distribution audit | Configure and validate Release signing, privacy resources, notices, version/build and archives. | Complete Apple account agreements and declarations that require the Account Holder. |
| 4. Public information | Prepare privacy and App Review instructions; use the owner-selected existing support page. | The approved policy is published; deploy the prepared review-only demo server and provide private reviewer access. |
| 5. Store materials | Capture the localized app; compose screenshots, promotional graphics and optional videos. | Review the concrete exported materials and approve the demo catalog's media rights. |
| 6. App Store Connect | Prepare the app/platform records, localized metadata and uploaded builds. | Sign in/complete 2FA when needed; confirm territories, contact details and account declarations. |
| 7. TestFlight | Prepare a focused distribution-build checklist and process feedback. | Test installed store-signed builds on iPhone/iPad, Mac, TV and real CarPlay. |
| 8. Review and release | Prepare submissions, respond to technical review feedback and track platform status. | Resolve any Account Holder/legal questions and choose the public release timing. |

Use one app record with iOS, macOS and tvOS platform versions and the existing bundle ID
`com.gigliodev.ephyrio`. Apple supports this multi-platform purchase/download arrangement. CarPlay is included in
the iPhone app; it does not have a separate store product. The audio entitlement was approved for the old App ID; the new App ID/profile must be verified.
See [Apple: Add platforms](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-platforms/).

## What is already present

- Native iPhone/iPad, Mac and TV targets, one shared playback engine and accepted functional checks.
- Paid developer team; CarPlay Audio was approved/enabled for the old App ID (ADR-005). Verify it for the new identity (ADR-035).
- Original jellyfish icon/visual identity; iPhone, Mac and native layered TV assets exist.
- Minimum versions in project.yml: iOS/iPadOS 18, tvOS 18 and macOS 15.
- Password/Quick Connect authentication, Keychain storage, server browsing and playback.
- Downloads/local listening on iPhone and connected CarPlay. Mac/TV cache metadata; they do not download audio.

## Findings to address before upload

1. **Localization is implemented.** Shared catalogs contain six languages with system default and a selectable
   override. Automated validation passes; owner/native-language editorial acceptance remains. See [LOCALIZATION.md](LOCALIZATION.md).
2. **iPad is enabled:** `TARGETED_DEVICE_FAMILY = 1,2`. Include it in distribution testing and store materials.
3. **Mac signing:** Apple Development is currently forced for the Mac target. Keep stable development signing, but
   configure/validate an appropriate Mac App Store distribution archive instead of uploading the development build.
4. **Privacy manifests:** the app-owned manifest is implemented (see DISTRIBUTION.md). Validate packaged resources and remaining declarations, including
   UserDefaults, uptime and file metadata, and the resolved SDK resources. Do not submit invented reason codes.
5. **Network policy:** HTTP support is intentional for user-selected local servers. Prepare the ATS justification
   recorded in ADR-007; use HTTPS for the review server. Do not remove local-server functionality merely to hide a flag.
6. **Versioning:** the renamed app uses first-public version 1.0/build 1. Increment build numbers for later uploads;
   final archives and App Store Connect versions must agree.
7. **Privacy/export forms:** finish the actual data-flow and encryption assessment before filling answers. No analytics
   SDK was found in the inspected app sources, but that alone does not establish the final App Privacy answer.
8. **Dependency notices:** Jellyfin Swift SDK 3.4.0 uses MPL-2.0; Get uses MIT; Swift dependencies have their own
   notices. Prepare bundled acknowledgements and applicable covered-source availability information for the versions
   actually archived. Final app licensing is an owner decision; no repository license is invented here.
9. **Release SDK:** validate an archive made with an Apple-supported public Xcode/SDK at upload time. Existing Debug
   builds and device installation are not App Store validation or TestFlight acceptance.
10. **Public URLs and reviewer access:** support and the approved Ephyrio privacy policy are published. A functioning external review catalog is still needed.
    Credentials belong in App Review information, never in committed documentation or promotional captures.

Apple's [privacy manifest documentation](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files)
and [App Privacy definitions](https://developer.apple.com/app-store/app-privacy-details/) distinguish API declarations
from the store's data-collection label. Review both against the final archive and actual services.

## Free first, optional Pro later

Launch with a free download and the currently accepted feature set. Do not promise "free forever" or advertise
unfinished paid features. The suggested product boundary keeps existing free functionality and adds optional Pro
capabilities later; the owner has not yet approved that detailed boundary.

Before implementing subscriptions, define meaningful continuing value, cross-platform access, purchase restoration,
offline entitlement handling and the expiration experience. Apple requires ongoing value for auto-renewable
subscriptions. A static list of features is not by itself evidence of that value.
See [App Review Guidelines 3.1.2](https://developer.apple.com/app-store/review/guidelines/#subscriptions).

## Materials in this kit

- [Localization scope and acceptance](LOCALIZATION.md).
- [Screenshots, promotional art and video brief](STORE-ASSETS.md).
- [Regenerate all store materials from versioned sources](REGENERATING.md).
- [App Review and public-information preparation](APP-REVIEW.md).
- [Support channels and bug-reporting proposal](SUPPORT.md).
- [Ephyrio preliminary availability check](NAME-CHECK.md).
- [Localized store-copy drafts](METADATA.draft.json): editable source text, not an upload payload. Subtitle/promotion/description lengths and UTF-8 keyword budgets have been checked against [Apple’s metadata fields](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/).

All 120 localized native screenshots and twelve promotional graphics are exported from actual DEBUG views with
the original demo catalog. They require owner/editorial review. The thirty Mac captures were completed on November 16
after the owner opened the app; native window access is working.
Optional App Store product-page previews have not been produced; App Review demonstration videos are separate.
See [the publication handoff](HANDOFF.md) for concrete paths and remaining owner actions. The Ephyrio privacy policy
is approved and published. All three platform builds were reported in TestFlight; App Review decisions now differ
by platform, and no public release is confirmed.

## Immediate owner decisions

- Public name is Ephyrio, chosen by the owner with a new App Store record. Name-check findings remain documented;
  this does not certify trademark/domain clearance.
- Support uses the existing [owner-selected page](https://lukegskw.github.io/vouchpass-frontend/support). No new domain/site/reporting service. The [approved Ephyrio privacy policy](https://lukegskw.github.io/vouchpass-frontend/privacy-ephyrio) is published.
- Review-server hosting/access and permission to use its music/artwork in review and marketing.
- Release territories and the Account Holder's applicable trader/account declarations. For EU distribution,
  [Apple requires a trader-status assessment](https://developer.apple.com/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements/);
  do not infer a legal status from the app being free.

P9.1 localization and public links are implemented, and all 120 native screenshots/12 promotional exports are ready.
The correct Apple Developer account works through Xcode Organizer; the command-line No Accounts error is a separate
limitation. Graphical iOS validation exposed a missing-orientation bundle defect, now corrected and rearchived. Mac
Apple validation passes; see [DISTRIBUTION.md](DISTRIBUTION.md) for the current platform table. The NAS catalog files
are copied and checksum-verified; the owner has temporarily taken the demo offline. The exact publication sequence,
archive paths, store fields and remaining owner decisions are in [HANDOFF.md](HANDOFF.md). Previous functional
acceptance remains closed; this release still needs distribution processing/TestFlight and owner declarations.

Three App Store header/search/universal creative PNGs and their editable SVG sources are now included. The original
120 screenshot PNGs are tracked in docs/design/store/captures; generated build exports remain ignored. Rebuild the
current kit with `python3 scripts/rebuild-release-materials.py` (add `--with-demo` for the synthesized catalog ZIP).
See [REGENERATING.md](REGENERATING.md) for the source map and exact reproduction limits.
