# Publication handoff

Ephyrio 1.0 (1), App Store Connect **6835109205**, bundle **com.gigliodev.ephyrio**. The first release is free.
No TestFlight upload, review submission or public app release has happened. This checklist distinguishes prepared
materials from work that requires the owner or a functioning distribution session.

## 1. Populate the demo server

The owner deployed the separate server and created its initial administrator. Through the existing browser session,
the agent added **Ephyrio Demo**, disabled external metadata/image providers for the fictional catalog and completed
the wizard. External public-info requests return HTTP 200 and confirm setup is complete. No password/account was
created, changed or saved by this task. The Users page last checked on November 15 showed only one administrative account; a separate limited
reviewer still needs to be created by the owner or specifically authorized. The administrator is preserved.

Use `build/release-materials/Ephyrio-Demo-Catalog.zip` (approximately 38 MB): four albums, four fictional performers,
twelve original instrumental tracks, album/artist artwork, tags and a playlist. The exact copying/library/account
steps are in [media/README.md](media/README.md). No private music is required.

- Copy the **contents of media/** to NAS `<demo-media-path>/` through SMB/Ugreen file management.
- The Music library at **/data/music** is already configured; scan it after copying the files.
- Create a limited reviewer account; permit music playback/transcoding/downloads, favorites and playlist editing.
- As the reviewer, create Coastal evenings and favorite a song, album and artist. Expect 4 albums/4 artists/12 tracks.
- Verify HTTPS access from cellular with VPN disabled, including playback, artwork, search and a download.

The NAS media share was not mounted on this Mac, and no NAS storage credentials were supplied. Jellyfin's web client
does not provide ordinary audio uploads. The agent has **not** copied/scanned this package; confirm any later owner
copy before repeating those steps.
The real URL and credentials remain outside repository files; supply them only in private App Review fields.

## 2. Restore distribution access

Open Xcode → Settings → Accounts and verify the Apple Developer account and team **Q2U989KS97**. Complete any
requested sign-in/2FA or agreements yourself. Do not paste credentials/codes into repository files or chat.

Fresh actual Release archives exist in `build/releases/2026-11-16/`. Earlier export-only retries on all platforms failed with
**No Accounts** and missing distribution signing identities/profiles. Mac also needs its distribution installer
signature. Cached Apple Development signing is sufficient for local development but does not prove App Store access.
After the account works, retry export/Organizer validation, inspect distribution Siri/CarPlay entitlements, upload,
and check Apple's processing results. See [DISTRIBUTION.md](DISTRIBUTION.md) and [VERIFICATION.md](VERIFICATION.md).

## 3. Review the concrete materials

Generated deliverables are local/ignored, reproducible from the scripts:

| Material | Location |
|---|---|
| Real native screenshots and clickable gallery | `build/release-materials/screenshots/index.html` |
| Twelve localized social graphics, PNG and editable SVG | `build/release-materials/promotional/index.html` |
| Eighteen localized platform text sets | `build/release-materials/metadata/<platform>/<locale>/` |
| Review instructions without credentials | `build/release-materials/metadata/review-notes-template.txt` |
| TestFlight test instructions | `build/release-materials/metadata/testflight-what-to-test.txt` |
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

The prior iOS app run was 180/181, with an animation-test snapshot race corrected and its four-test suite passing.
On November 16 Core Mac passed a complete 534-test run and isolated real iOS audio passed 4/4. A later full iOS run
exposed a test polling/continuation race; non-spinning bounded polling and required gate prerequisites retain the
same three-second deadline and exact assertions. A complete 543-test run then passed, and a deliberate load-bypass
mutation was rejected. Subsequent full runs on both platforms still showed intermittent real-audio failures,
including a bounded run preventing idle sleep. The audio gate remains open; no production player change, skipped
failure or timeout increase is used to claim green. Details are in [VERIFICATION.md](VERIFICATION.md).

App preview videos are optional and have not been produced; the recommended first submission uses screenshots.
The storyboard/specification remains in [STORE-ASSETS.md](STORE-ASSETS.md). No static slideshow is presented as an
actual app preview. Social graphics contain no App Store badge or availability claim.

## 4. Complete the owner-only store information

In the existing Ephyrio record, add/check **iOS, macOS and tvOS 1.0**. CarPlay is included in iOS, not a fourth record.
Use the Music category and Free pricing. Enter the exported locale fields and the approved Support/Privacy URLs.
Choose manual release so each platform can be checked after approval.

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
