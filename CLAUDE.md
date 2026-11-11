# CLAUDE.md

Native Jellyfin music player for iOS, CarPlay, tvOS and macOS.

## Before doing anything
1. Read `PLAN.md` fully, especially section 0 (handoff protocol), **0.1 Current state** (what exists, what to do next, live tests, traps) and the **Progress** table.
2. Read `docs/DECISIONS.md` (ADR-001 to ADR-009).
3. Work on exactly one task at a time, and update the Progress table before you stop.
4. Tasks whose acceptance criteria need a real device or the owner's server stay `[~]` ("waiting for the owner") until the owner reports the result. Never mark them `[x]` on tests alone.

## Rules
- Swift 6 strict concurrency, SwiftUI, `@Observable`. No Combine in new code.
- `Packages/JellyCore` must not import SwiftUI, UIKit, AppKit or CarPlay, and must build for iOS, tvOS and macOS.
- Closures given to Apple APIs that call back on their own queue (MediaPlayer remote commands and artwork, AVFoundation observers, NotificationCenter, NWPathMonitor) must be marked `@Sendable`. Formed inside `@MainActor` code they are bound to the main actor and the Swift 6 runtime crashes the app when the system calls them from another thread. `SendableClosureRuleTests` enforces it for the APIs it lists.
- One shared `PlayerEngine` instance per process, used by the phone/TV/Mac UI, CarPlay and Remote Commands.
- No new third-party dependencies without an ADR in `docs/DECISIONS.md`.
- Never commit server URLs, usernames, passwords or tokens.
- Original visual identity: do not copy another app's branding, icons or visuals.
- Commit format: `P<phase>.<task>: <message>`, one commit per task or follow-up, with the attribution line the harness asks for.
- Tests must be able to fail: break the code on purpose, see a test go red, restore. Never loosen an assertion to get green; when a test fails, look at the values first. No fixed sleeps for async results (poll). Observer-style services stop when released, so tests keep a reference. Details in `PLAN.md` 0.1.
- Progress notes say what was **not** verified, and are corrected when they turn out wrong.
- Live tests against a real server are opt-in through environment variables (`JELLYBEAT_LIVE_URL`, and `JELLYBEAT_LIVE_COUNT_PLAYS=1` for the one that changes data) and need the owner to approve a Quick Connect code. Never put the URL, a username, a password or a token in a file or commit.
- Do not log or print stream URLs: the access token is in the query (`StreamURLBuilder.redacted` hides it).

## Be gentle with the owner's machine
The owner's laptop fan gets loud under load. Run heavy commands (`swift test`, `xcodebuild`, UI tests) **one at a time**, never as parallel tool calls, and throttle them: `nice -n 15`, `xcodebuild -jobs 2 -parallel-testing-enabled NO`. Do not loop whole suites to "check stability" or saturate the CPU on purpose; when a mutation check needs a test run, run only the affected suite (`--filter`, `-only-testing`). Run the full verification once per task, at the end.

## Instruction files
`CLAUDE.md` is the only place with the rules. `.codex/AGENTS.md` (for other agent tools) just points here; do not copy rules into it.

## Project generation
The Xcode project is generated from `project.yml`. After changing it (or adding/removing files), run `xcodegen generate`. Do not hand-edit `JellyBeat.xcodeproj`.

## Verify before marking a task done
Run all of these (they take a few minutes; run them one at a time, not in one long command). Package tests also run on the iOS simulator because some code only exists on iOS/tvOS and the Keychain test is macOS-only.
```bash
swift test --package-path Packages/JellyCore
xcodebuild -scheme JellyBeat-iOS -destination 'platform=iOS Simulator,name=iPhone 17' build test
xcodebuild -scheme JellyBeat-tvOS -destination 'platform=tvOS Simulator,name=Apple TV 4K (4th generation)' build
xcodebuild -scheme JellyBeat-macOS -destination 'platform=macOS' build
cd Packages/JellyCore && xcodebuild -scheme JellyCore -destination 'platform=iOS Simulator,name=iPhone 17' test
```
