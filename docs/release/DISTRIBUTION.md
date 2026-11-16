# Distribution audit

Prepared 2026-11-15 for Ephyrio 1.0 (1), bundle `com.gigliodev.ephyrio`, Apple ID `6835109205`.
This is a build/privacy audit, not a claim of App Store acceptance or legal clearance.

## App-owned required-reason APIs

| Category | Reason | Observed purpose |
|---|---|---|
| UserDefaults | CA92.1 | Device-local language, quality, recents and window/app preferences in this app's domain. |
| FileTimestamp | C617.1 | Read downloaded-file sizes/type and app-container file metadata for playback/download validation. |
| SystemBootTime | 35F9.1 | Measure elapsed intervals for download progress throttling; DEBUG launch/frame timing. |

`Shared/Resources/PrivacyInfo.xcprivacy` is packaged into each target. It declares no tracking domains or app-owned
analytics collection. Playback reports go to the user's selected Jellyfin server; they are documented in the
privacy policy rather than represented as a developer analytics service. App Store Connect's questionnaire still
needs review against the exact submitted binary and approved policy. Preserve the privacy bundles supplied by
SwiftNIO instead of copying SDK-only reason codes into the app's declaration.

Sources: Apple's [required-reason API documentation](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api)
and [category/reason definitions](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype).

## Encryption and networking

The app uses system networking/Keychain/CryptoKit; no proprietary encryption implementation or non-exempt encryption
feature was found. `ITSAppUsesNonExemptEncryption` is false in all targets. This follows the observed use of operating
system HTTPS/security APIs and Apple's [encryption guidance](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations).
This flag is not an answer to every possible account/export form.

HTTP access to owner-entered Jellyfin servers is intentional. ATS exceptions are retained; review notes explain
that the server address belongs to the user and that onboarding warns about unencrypted HTTP. The public review
server should use HTTPS. No private endpoint, account or authenticated stream URL belongs in release artifacts/docs.

## Third-party notices

`Shared/Resources/ThirdPartyNotices.txt` contains licenses/notices and exact source revision URLs for the seven
resolved dependencies, plus SwiftNIO's vendored BSD/MIT material. The unmodified Jellyfin Swift SDK's MPL 2.0 and
source availability are included. Native Settings provides an offline Licenses reader on each platform. The app's
own license is not invented or changed here.

Generate from the resolved checkouts with `python3 scripts/generate-notices.py`, then verify with `--check`.
The generator checks revisions and refuses modified dependency trees. The vendored uSHET notice is preserved at
`docs/release/licenses/uSHET-LICENSE.txt` from its pinned upstream revision.

## Public pages and review access

The owner approved and published the Ephyrio policy in the existing frontend. Its production build and actual
browser rendering were verified:

- Privacy: https://lukegskw.github.io/vouchpass-frontend/privacy-ephyrio
- Support: https://lukegskw.github.io/vouchpass-frontend/support

Both use the existing GitHub Pages SPA routing. The support entry point only opens that external page; the app does
not generate reports or attach data. Apple TV provides QR codes. See [SUPPORT.md](SUPPORT.md).

The owner requested a separate demo compose on the Ugreen NAS with Portainer/Tailscale. It is prepared in the
Portainer repository; see [demo/README.md](demo/README.md). The owner now reports it publicly deployed; external
public-info requests succeed and setup is now complete. The agent configured the isolated Music library using the
owner-created administrator. An original twelve-track catalog ZIP is ready; NAS copying, a limited reviewer account
and authenticated playback remain pending. All 120 native captures are now exported; editorial acceptance, distribution validation and
TestFlight remain release gates. See [HANDOFF.md](HANDOFF.md).

## Archive evidence

The local machine initially had one Apple Development identity and no Apple Distribution identity. New-ID development
signing verifies Siri/CarPlay. Actual Release archives, their embedded manifests/localizations/notices and export
outcomes must be checked before claiming a distribution-ready build. Final results are recorded in PLAN.md.

All three Release archives now pass local metadata/resource checks, including universal Mac slices. Actual App Store
export failed on all three with No Accounts/missing distribution identities and profiles. See VERIFICATION.md and
the ignored build/releases/verification.json. No App Store/TestFlight upload occurred.

Fresh archives incorporating the capture-preparation source are in `build/releases/current/`. Their identity,
version, six locales, privacy/notices and binary architectures were verified. Capture switches and StoreCovers are
absent from Release. A new iOS export attempt also exits 70 with No Accounts. No further TV/Mac export retry is useful
until the same account blocker is resolved. The last Mac-only DEBUG presenter adjustment does not enter Release.

On November 16 all three archives were rebuilt in `build/releases/2026-11-16/` after completing the newly extracted
Mac type-description translation. Their identity/version, locales, manifests/notices and architectures pass inspection;
all six Mac type-description values match the compiled catalog. Fresh archives were not exported; last known export
failure is No Accounts. The native capture blocker is resolved, while real-audio test intermittency remains recorded.
