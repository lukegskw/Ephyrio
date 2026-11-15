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

## Original catalog and store capture follow-up

The earlier table is the green baseline before capture preparation, not a claim that every later rerun passed.
Follow-up results on 2026-11-15:

| Check | Actual result |
|---|---|
| Native iOS/tvOS/macOS Debug builds | Passed; latest Mac-only DEBUG presenter build also passed |
| Current Release archives | All three passed; iOS/tvOS arm64, Mac arm64+x86_64 |
| Release archive inspection | Correct identity/version, six locales, privacy/notices; capture flags/artwork absent |
| Current iOS distribution export | Exit 70, No Accounts/missing distribution signing; no upload |
| Full iOS app/UI | **180/181**; one animation-test snapshot race, described below |
| Corrected animation UI suite | **4/4 passed**; deliberate wrong Reduce Motion value fails 1/1 |
| Core macOS | 534 tests attempted, two real-playback tests failed; nine opt-in live skipped |
| Focused real Mac audio after closing capture simulators | Still failed; no assertion or player change |
| Core iOS | Framework attempted 543 tests with 11 real-playback issues; HAL/AudioQueue start error **35**, FigPlayer -12864. Final xcresult reports 542 (532 passed, 1 failed, 9 skipped) after timeout/recovery; a zero-test recovery is not counted as success. |
| Fresh normal iOS simulator launch, no debugger/fixture flags | App init 663 ms; animation 1,002–2,414 ms; no >100 ms gaps recorded |
| Original demo package | Twelve tagged/covered audio files; all 23 package checksums pass; corruption rejected |
| Store capture exports | **90** RGB PNGs, correct dimensions/no alpha/unique scenes; OCR and contact-sheet QA |
| Promotional exports | **12** localized PNGs + editable SVGs, dimensions/RGB verified |
| Store copy exports | **18** localized platform sets; field limits pass; 101-byte keyword mutation rejected |
| Public demo setup | Owner administrator preserved; agent configured Music library and completed wizard; external API HTTP 200/setup complete |

The animation test previously queried `exists`, then separately `value` after the short overlay had disappeared.
The existing DEBUG freeze-frame flag now makes both semantic assertions mandatory. An unfrozen Reduce Motion launch
retains the exact automatic-dismissal/navigation checks. Temporarily labelling Reduce Motion as animated failed the
static-value assertion; production code was restored. Four launch tests pass; no second complete 181-test run is claimed.

The real-audio failures remain unresolved in this session. The player sources did not change, an isolated AVPlayer
probe also did not advance, and iOS logs expose an output-start failure. This is evidence suggesting a host audio
problem, not proof of its cause or a substitute for rerunning those tests in a working session. No failing audio test was skipped,
deadline increased or assertion relaxed to obtain green. Live server cases remain opt-in and were not run.

Mac capture attempts initially stalled in sandbox initialization. AppKit cache snapshots omitted native sidebar
content and were discarded; that implementation was removed. CUA later reported no window for both disposable and
original signed previews. Strict code-signature verification passes, but no Mac screenshot is accepted. Owner help
restoring normal window/audio availability is needed; no security settings were changed. All disposable capture
copies/processes were cleaned up, original app registration restored, and task-owned simulators shut down.

The original music has not been copied to NAS storage. The browser Users list has only the owner-created administrator;
a least-privilege review account, scan, playlist/favorites seed and authenticated external streaming/download check
remain pending. No account credentials, stream URLs or real server endpoint were placed in files or commits.
