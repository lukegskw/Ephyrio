# Ephyrio release-preparation verification

Final implementation checks on 2026-11-15. Physical localization/Siri, the public demo backend, TestFlight and
App Store acceptance remain owner/release checks, not conclusions from these results.

| Check | Result |
|---|---|
| Complete iOS app/hosted/UI matrix, four workers | 181 passed, zero failures |
| JellyCore on macOS | 534 cases passed; nine opt-in live cases skipped |
| JellyCore on iOS Simulator | 543 cases passed; nine opt-in live cases skipped |
| Mac hosted tests/build | 25 passed, zero failures |
| Apple TV build/UI/remote/focus tests | 6 passed, zero failures |
| New-ID physical iOS development build/signing | Passed; Siri and CarPlay capabilities verified |
| Catalog/format/extraction checks | 447 Localizable keys; six languages; translated permissions included |
| Compiled translation/plural checks | Passed on iOS/Mac; deliberate English-bundle mutation failed with 15 issues |
| Live language/persistence UI flow | English → Portuguese → relaunch → System passed with the same music/player |
| German layout QA | Onboarding and minimum-width Mac Home/Settings inspected |
| Fresh signed-out launch, no debugger | Final animation finished at 2,141 ms; no >100 ms frame gaps |
| Dependency notices | Seven actual Xcode checkout revisions match the generated notices; vendored notices included |
| Approved public privacy page | Production build/browser verified; direct route returns HTTP 200 |
| NAS demo Compose | Validated isolation, read-only demo media, pinned image and loopback-only port; not deployed |

## Failures found and resolved

The first complete translated iOS run was 178/181: native Clear text/Reorder labels followed the simulator's newly
supported Portuguese language. Standard English XCTest launch arguments made the fixtures deterministic. Queue
order, playback state and search assertions were not relaxed; the 12 affected tests and complete rerun passed.

The TV timeline regression still expected a comma, while the localized accessibility string now uses a colon.
The exact expected label was updated; all six TV tests pass.

A later complete Core run exposed a test setup race: it sought a still-playing AVPlayer to 2 s, then expected an
exact 2 s snapshot even though playback had legitimately advanced to 2.112314243 s while awaiting the seek. The
fixture now pauses before seeking and retains all exact-position assertions. Focused real-audio tests pass;
a deliberate +1 s restore bug fails two assertions. Production playback code was restored unchanged. Complete
Core runs subsequently pass on both platforms. The earlier scheduler-dependent sign-out timeout assertion was
also replaced with an injected deadline/ordering check; disabling the timeout completion made it fail.

## Release archives and distribution blocker

The following real Release archives were generated locally, with their identifiers, version/build, Store ID,
privacy manifest, six resource localizations, encryption flag and third-party notices checked:

- `build/releases/Ephyrio-iOS.xcarchive` — arm64
- `build/releases/Ephyrio-tvOS.xcarchive` — arm64
- `build/releases/Ephyrio-macOS.xcarchive` — arm64 and x86_64

The archives and export diagnostics are ignored by git. `build/releases/verification.json` records the outcomes.
All three archives succeeded. All three App Store exports exited 70: `No Accounts`, missing distribution
certificates and missing distribution profiles. Mac additionally requires Mac App Distribution and Mac Installer
Distribution signing. These are **not distribution-ready exports**, and nothing was uploaded to Apple.

Owner action: check Xcode → Settings → Accounts, connect the Apple Developer account/team, then retry distribution
from Organizer or the export command. No password, API key or verification code belongs in this repository/chat.
The existing cached development signature/profile does not establish distribution access.

The attempted new-app iPhone installation returned CoreDevice connection error 4000; the old JellyBeat installation
was not uninstalled. The isolated simulator used for clean timing was deleted after verification. Native Mac UI
test execution still requires the host's disabled developer automation permission; it was not changed. Mac hosted
tests and direct silent preview inspection passed.
