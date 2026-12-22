# CLAUDE.md

Ephyrio is a native Jellyfin music player for iOS/iPadOS, CarPlay, tvOS, macOS, and watchOS.
The code is the documentation — keep changes crisp and avoid sprawling Markdown docs or diaries.

## Architecture & invariants
- **Language & state:** Swift 6 strict concurrency (`complete`), SwiftUI, `@Observable`. No Combine in new code.
- **Core isolation:** `Packages/JellyCore` must not import SwiftUI, UIKit, AppKit, CarPlay, or WatchKit, and must build for iOS, tvOS, and macOS.
- **Dependencies:** Keep minimal — `jellyfin-sdk-swift` in `JellyCore` and `google-cast-ios-sdk` (`GoogleCastDynamic`) strictly on `Ephyrio-iOS` (Wi-Fi/Bonjour only, no Bluetooth permission). Update `Shared/Resources/ThirdPartyNotices.txt` via `python3 scripts/generate-notices.py` when dependencies change.
- **Single engine:** One shared `PlayerEngine` per process via `AppEnvironment.shared`, shared across UI, CarPlay, Siri, Watch bridge, and remote commands.
- **Apple callback safety:** Closures passed to Apple APIs that call back on their own queue (MediaPlayer, AVFoundation observers, NotificationCenter, NWPathMonitor, CarPlay, Google Cast) must be marked `@Sendable`. `SendableClosureRuleTests` enforces listed APIs.
- **Launch performance:** Do not use SwiftUI `Canvas` on the launch path (its first draw stalls the main thread). Measure fresh-install launch timing with `Ephyrio-iOS-Startup` (no LLDB).
- **Security:** Never commit server URLs, usernames, passwords, tokens, `.env.local`, `.p8`, or `Configs/Local.xcconfig`. Never log stream URLs (`StreamURLBuilder.redacted` hides tokens).
- **Docs & UI copy:** All repo documentation in English (conversations may be in Portuguese). User-facing strings must be localized across all 6 languages in `Shared/Resources/Localizable.xcstrings`.
- **Tests:** Tests must be able to fail; avoid fixed sleeps for async results (poll). Keep references to observer services in tests.
- **Live server tests:** Opt-in via `EPHYRIO_LIVE_URL` (plus `EPHYRIO_LIVE_COUNT_PLAYS=1` / `EPHYRIO_LIVE_WRITE_PLAYLIST=1` for mutating tests).

## Project generation
`Ephyrio.xcodeproj` is generated from `project.yml` and git-ignored. Run `xcodegen generate` after changing `project.yml` or adding/removing files. Signing team overrides live in git-ignored `Configs/Local.xcconfig` (see `Configs/Local.xcconfig.example`).

## Instruction files
`CLAUDE.md` is the single source of rules. `GEMINI.md` and `.codex/AGENTS.md` only point here.

## Verification
Do not run two `xcodebuild` commands on this project concurrently (build database lock); `swift test` may run alongside one. Always verify non-zero test counts when running hosted Swift Testing bundles.

```bash
swift test --package-path Packages/JellyCore
python3 scripts/check-localizations.py
python3 scripts/generate-notices.py --check
xcodebuild -scheme Ephyrio-iOS -destination 'platform=iOS Simulator,name=iPhone 17' -parallel-testing-enabled YES -parallel-testing-worker-count 4 build test
xcodebuild -scheme Ephyrio-tvOS -destination 'platform=tvOS Simulator,name=Apple TV 4K (4th generation)' build
xcodebuild -scheme Ephyrio-macOS -destination 'platform=macOS' -only-testing:EphyrioTests-macOS build test
xcodebuild -scheme Ephyrio-watchOS -destination 'generic/platform=watchOS Simulator' build
cd Packages/JellyCore && xcodebuild -scheme JellyCore -destination 'platform=iOS Simulator,name=iPhone 17' test
```
