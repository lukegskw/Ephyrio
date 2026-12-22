# Publication handoff

Ephyrio 1.0 (1), App Store Connect **6835109205**, bundle **com.gigliodev.ephyrio**. The first release is free.
The owner reports all three builds in TestFlight and that the iOS and tvOS versions are released. macOS 1.0 (1) was
rejected on 2026-12-10 under Guideline 5.2.5 because the shared App Store subtitle included `CarPlay` (`CarPlay, Offline & TV Player`
and localized equivalents). The owner selected replacement subtitles (`Stream Your Own Library` and localized equivalents across
all nine store locales), now in [METADATA.draft.json](METADATA.draft.json). This repository update does not change App Store
Connect. Update the shared subtitle across all active localizations in App Information and resubmit the rejected Mac
version (metadata-only; no new build is required).

## 1. Populate the demo server

The owner deployed the separate server, created its administrator and copied the original catalog. Through the
existing browser session, the agent configured **Ephyrio Demo** at **/data/music**, disabled external metadata/image
providers for the fictional catalog and completed the wizard. On November 16 the mounted NAS media directory was
checked: all **21 media files**, including twelve recordings, match the local originals byte-for-byte by SHA-256.
There is no need to copy the package again unless the NAS files change.

The owner previously reported the demo server offline. A read-only request to its public endpoint returned HTTP 200
on November 18, but credentials, library contents and playback were not verified. Recheck these before the next
review submission. After confirming the server is available:

- Scan the existing Music library and confirm 4 albums, 4 artists and 12 tracks.
- Verify the separate **non-admin** reviewer account and its access to this library. The Users page last checked
  on November 15 showed only the administrator; the current account list cannot be checked while offline.
- Permit playback/transcoding/downloads, favorites and playlist editing; keep administration/deletion disabled.
- As the reviewer, create Coastal evenings and favorite a song, album and artist.
- Verify HTTPS access from cellular with VPN disabled, including playback, artwork, search and a download.

The exact account/library steps are in [media/README.md](media/README.md). The demo ZIP is at
`build/release-materials/Ephyrio-Demo-Catalog.zip`. No password/account was created, changed or saved by this task.
The real URL and credentials remain outside repository files; supply them only in private App Review fields.

## 2. Validate and upload using Xcode Organizer

**The owner's Apple Developer account is present and usable in Xcode.** On November 16 Settings → Apple Accounts
showed the correct team **Q2U989KS97**, administrator role and Certificates, Identifiers & Profiles access.
The graphical Organizer successfully authenticated with Apple and reached server-side binary validation.
Do not add another account or reset Keychain on the basis of the command-line `No Accounts` error.

`xcodebuild -exportArchive` still fails with No Accounts/missing local distribution identities and profiles. The
local identities are Apple Development and Developer ID Application; neither proves App Store distribution signing.
This command-line limitation is separate from the working graphical session. Organizer can use Apple's managed
signing; do not require a new local distribution certificate unless its actual distribution flow requests one.
See [Apple's cloud-managed signing documentation](https://developer.apple.com/help/account/certificates/cloud-managed-certificates/).

The first graphical iOS validation found **90474: missing UISupportedInterfaceOrientations**, a real bundle issue.
The four orientations required for iPad multitasking are now declared in `project.yml`, and the project/plist were
regenerated. The corrected archive is `build/releases/app-store/Ephyrio-iOS.xcarchive`; do not upload the earlier
08:03 archive from `build/releases/2026-11-16/`. All three platforms now **pass Apple's Organizer validation**. The corrected iOS archive is dated **18:05**, with
Validated status at **18:11**; the earlier **08:03** entry remains failed. Mac/tvOS archives are dated 08:05/08:04.
The complete archive table is in [DISTRIBUTION.md](DISTRIBUTION.md).

The demo may stay offline while preparing store fields and uploading builds. Reactivate it before backend tests
and review submission. No Apple account/certificate action is currently required for the working Organizer path.

For each platform:

1. Open its `.xcarchive` in Xcode (File → Open), then Window → Organizer → Archives.
2. Check bundle **com.gigliodev.ephyrio**, version **1.0 (1)** and the correct platform/team.
3. Use **Validate App → Validate** with the recommended App Store Connect settings. Resolve any actual diagnostic
   before uploading; archive/build success alone is not validation.
4. Use **Distribute App → App Store Connect** and review signing/capabilities and destination before the final upload.
5. After upload, wait for processing in App Store Connect → Ephyrio → TestFlight. Verify that Apple reports no
   processing error. A successful validation does not itself upload a TestFlight build.

See [DISTRIBUTION.md](DISTRIBUTION.md) for the archive table and [VERIFICATION.md](VERIFICATION.md) for test evidence.

## 3. Review the concrete materials

Generated deliverables are local/ignored, reproducible from the scripts:

| Material | Location |
|---|---|
| Real native screenshots and clickable gallery | `build/release-materials/screenshots/index.html` |
| Twelve localized social graphics, PNG and editable SVG | `build/release-materials/promotional/index.html` |
| Header/search/universal artwork, PNG and SVG | `build/release-materials/creative/index.html` |
| One-command reconstruction from Git sources | [REGENERATING.md](REGENERATING.md) |
| Eighteen localized platform text sets | `build/release-materials/metadata/<platform>/<locale>/` |
| Review instructions without credentials | `build/release-materials/metadata/review-notes-template.txt` |
| TestFlight test instructions | `build/release-materials/metadata/testflight-what-to-test.txt` |
| Automated Fastlane upload guide | [FASTLANE.md](FASTLANE.md) |
| Demo catalog ZIP | `build/release-materials/Ephyrio-Demo-Catalog.zip` |

Six languages: English, Brazilian Portuguese, Spanish, German, French and Italian. Review terminology/line wrapping
and the original demo recordings/artwork before publication. These exports use the app's actual native views with
silent local fictional data; they are not an authenticated-backend test or a Release demo login. The capture-only
switches are compiled out of Release. Feature claims exclude Phase 7 subscriptions, lyrics, crossfade and equalizer.

All **120 native screenshots** are now included. On November 16 the owner opened Ephyrio, normal window access
worked, and the thirty Mac captures were completed through CUA. They show Home, Albums, Search, Artists and Queue
in six languages, with the complete native sidebar and controls. Mac exports retain the original 1280×800 size;
decoded JPEG window captures are converted to opaque RGB PNGs without resizing/redrawing the UI. The original app
was returned to normal onboarding with System language selected. No security/sandbox setting changed.

Earlier capture-preparation test failures and their corrections remain documented in [VERIFICATION.md](VERIFICATION.md).
The active-session follow-up passes the **complete Core Mac 534-case** and **complete Core iOS 543-case** runs,
including real audio, with nine opt-in server skips on each platform. No production player source, audio deadline or
assertion was changed. Silent direct AVQueuePlayer checks also work on USB/default and built-in output routes.
The cause of earlier intermittent HAL35 failures is not established; no host/device repair is claimed. The final complete iOS app/hosted/UI regression also passes **181/181** with zero failures/skips, confirmed from
xcresult. Actual TestFlight-device checks remain necessary, as for any distribution build.

App preview videos are optional and have not been produced; the recommended first submission uses screenshots.
The storyboard/specification remains in [STORE-ASSETS.md](STORE-ASSETS.md). No static slideshow is presented as an
actual app preview. Social graphics contain no App Store badge or availability claim.

## 4. Complete the owner-only store information

The owner reports that the iOS and tvOS versions are released, while macOS 1.0 (1) was rejected on 2026-12-10 under
Guideline 5.2.5 for `CarPlay` in the shared subtitle. CarPlay belongs to iOS. For the Mac rejection, update the shared
subtitle in every active store locale using [METADATA.draft.json](METADATA.draft.json), then resubmit the Mac version
(metadata-only; no new binary is required). The selected English (US) text is `Stream Your Own Library`. Keep review
recordings/account notes in their platform review information; they are separate from public App Store product-page previews.

Complete the forms in this order:

1. **General → App Information:** set the owner-approved subtitle for every locale, then check Music category,
   content rights and age rating. App Information is shared across platforms; see the current Mac rejection note in
   [APP-REVIEW.md](APP-REVIEW.md).
2. **App Store → App Privacy:** enter the approved policy URL and complete the questionnaire against the actual app.
3. **Monetization → Pricing and Availability:** choose Free and the owner's intended territories; finish any required
   business/trader/account information in the account's Business section.
4. Open each **1.0** platform page. Add English (US), Portuguese (Brazil), Spanish (Spain), German, French and Italian
   through the locale selector. Copy the files in `build/release-materials/metadata/<platform>/<locale>/` into the
   matching promotion/description/keywords fields; name/subtitle belong to App Information. Do not paste every file
   into the platform description. Leave Marketing URL blank unless the owner has a real marketing page.
5. Upload the five matching PNGs from `build/release-materials/screenshots/<family>/<locale>/`. iOS has separate
   iPhone and iPad slots; macOS uses Mac, tvOS uses TV. Keep the exported order. The gallery/manifest identifies each
   scene and locale. Social promotional graphics are separate assets, not screenshot-slot replacements.
   In **Header and search results**, upload `creative/header.png` to Header and `creative/search-results.png` to
   Search results. Alternatively use `creative/universal.png` for both. These language-independent files can be reused
   in all six locales. Check Apple's device/orientation previews before submission; do not upload `creative/review/` crops.
6. Fill copyright and private App Review contact/login/notes. Use the review-notes template and only the limited
   review account; never the NAS administrator. Apple must be able to reach the demo without Tailscale/VPN setup.
7. Select the processed **1.0 (1)** build for that platform and resolve Apple's actual required-field messages.
8. Choose **Manually release this version** if following the recommended controlled first release. On the inspected
   Mac page Apple's default was automatic; this task has not changed that selection.

The exported screenshot sizes match [Apple's current specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/):

| Folder family | Pixels | Store slot |
|---|---|---|
| iPhone | 1206 × 2622 | iPhone with Dynamic Island, medium display |
| iPad | 2064 × 2752 | iPad 13-inch |
| Mac | 1280 × 800 | Mac |
| TV | 1920 × 1080 | Apple TV |

Support: https://lukegskw.github.io/vouchpass-frontend/support

Privacy: https://lukegskw.github.io/vouchpass-frontend/privacy-ephyrio

The owner must confirm the legal copyright name, private review contact, TestFlight feedback contact, territories,
content-rights declaration, age-rating answers, App Privacy answers and applicable trader/account information.
No legal status, address or declarations have been guessed. The app does not collect developer analytics, but the
App Privacy assessment must still consider actual services and retention. Existing approved privacy/support pages
are live. No additional website, domain or report backend is required by this project scope.

Reference: [Apple platform version fields](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/),
[TestFlight information](https://developer.apple.com/help/app-store-connect/test-a-beta-version/provide-test-information/),
[App Privacy definitions](https://developer.apple.com/app-store/app-privacy-details/).

## 5. Test the actual TestFlight builds

Earlier functional acceptance remains closed. Focus the distribution check on the new identity and six languages:

1. Clean Ephyrio sign-in, default system language, manual language override and relaunch on iPhone/iPad, Mac and TV.
2. Public demo login without VPN; album/artist images, search, playback/seek, queue restore and shared favorites/playlists.
3. iPhone/iPad download → airplane mode → local playback → removal. Inspect background completion and scrolling.
4. Physical CarPlay limited mode/A–Z, Search/Siri entry points and actual voice playback. Simulators do not establish
   real Siri recognition. Enable Siri access for the separate Ephyrio installation.
5. Mac keyboard/media controls, drag/drop and close/reopen a playing window; TV focus/seek/queue/return to tabs.
6. Support, Privacy and offline Licenses on each platform. Confirm the uploaded build/version and device icons.

Do not remove the old JellyBeat installation to test Ephyrio; its separate container/data is preserved. Report only
new-identity/distribution/localization regressions, rather than repeating all previously accepted phase tests.

## 6. Submit and keep the backend available

Select each processed build, provide the private demo login/URL and App Review contact, finish all required fields,
then submit the platform versions. Keep the demo NAS/Funnel and review credentials working throughout review.
Respond to actual review feedback, then release according to the owner's chosen timing. Submission/approval/release
are separate states; prepared source files and successful development builds do not establish any of them.
