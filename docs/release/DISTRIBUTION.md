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
owner-created administrator. An original twelve-track catalog ZIP is ready. All 21 media files on the mounted NAS share now match the
originals by SHA-256. The owner has temporarily taken the demo server offline; reviewer/account scan and authenticated
public playback remain pending after reactivation. All 120 native captures are now exported; editorial acceptance, distribution validation and
TestFlight remain release gates. See [HANDOFF.md](HANDOFF.md).

## Current signing diagnosis (2026-11-16)

The owner's Apple Developer account **is present** in Xcode Settings → Apple Accounts. The graphical session shows
team **Q2U989KS97**, administrator access and Certificates, Identifiers & Profiles. Organizer authenticates and
performs server-side App Store Connect validation. The earlier instruction to add/connect an account was too broad.

Fresh command-line exports still exit 70 with `No Accounts`, no local iOS Distribution identity and no matching
App Store profile. The command-line session does not enumerate the account even while the graphical session works.
Both paths use `/Applications/Xcode.app` (27.2, 27B52) and the same macOS user. No missing-token/authentication error
was found; do not invent an expired password, missing 2FA or missing developer membership as the cause.

The local signing identities are Apple Development and Developer ID Application. No local Apple/Mac App/Mac
Installer Distribution identity/private-key pair was found. This is **not** a reason to block the working Organizer
flow: [cloud-managed signing](https://developer.apple.com/help/account/certificates/cloud-managed-certificates/)
can provide distribution signing without a local Apple Distribution identity. Mac validation succeeded through
Organizer without requiring the owner to create a local certificate. No account was removed, Keychain reset,
certificate revoked or password changed. Use Organizer for this release; command-line export remains unverified.

## Release archives and Apple validation

All archives are version **1.0 (1)** with bundle **com.gigliodev.ephyrio** and App Store ID **6835109205**. Their
six resource localizations, privacy manifest, encryption flag, notices and architectures were inspected. The Mac
archive is universal (arm64/x86_64). Capture switches and StoreCovers are absent from Release.

The first **graphical** iOS validation failed with Apple error **90474**, missing `UISupportedInterfaceOrientations`
for iPad multitasking. This is a bundle configuration defect, separate from command-line signing. `project.yml`
now declares portrait, upside-down portrait and both landscape orientations; `xcodegen generate` regenerated the
tracked plist/project. The new actual Release archive contains all four values. The earlier 08:03 iOS archive
without those values must not be uploaded. Apple's [orientation key documentation](https://developer.apple.com/documentation/bundleresources/information-property-list/uisupportedinterfaceorientations)
describes the declaration.

| Platform | Archive to use | Latest Organizer validation |
|---|---|---|
| iOS / iPadOS / CarPlay | `build/releases/app-store/Ephyrio-iOS.xcarchive` | **Passed** after correcting iPad orientations: “Your app successfully passed all validation checks.” |
| macOS | `build/releases/2026-11-16/Ephyrio-macOS.xcarchive` | **Passed**: “Your app successfully passed all validation checks.” |
| tvOS | `build/releases/2026-11-16/Ephyrio-tvOS.xcarchive` | **Passed**: “Your app successfully passed all validation checks.” |

The downloaded iOS **distribution** provisioning profile was inspected: `get-task-allow` is false, there is no
development device list, and both **Siri** and **CarPlay Audio** are enabled. Corresponding Mac/tvOS distribution
profiles are also present. This verifies provisioning configuration, not physical Siri recognition or a processed
TestFlight installation.

Open these archives in Xcode to import them into Organizer. Validation is not an uploaded/processed TestFlight build
or App Review approval. At the time of this November 16 archive-validation entry, no upload or review submission had
occurred. The owner later reported all three builds in TestFlight and submitted platform versions; current review
status is summarized in [HANDOFF.md](HANDOFF.md). Exact upload/form steps are there; test chronology and historical
failed runs are in [VERIFICATION.md](VERIFICATION.md).

## Owner distribution update (2026-11-17)

The owner reports all three builds uploaded and available in TestFlight. This supersedes the historical not-uploaded
status of the agent's November 16 validation session. The owner subsequently reported iOS 1.0 ready for distribution,
macOS 1.0 rejected under Guideline 4.1(c) for its English (US) subtitle, and a prior App Store Connect view with tvOS
awaiting review. No public release has been reported. See [HANDOFF.md](HANDOFF.md) for the selected replacement copy
and next owner actions.
