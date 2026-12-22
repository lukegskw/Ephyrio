# Contributing

Thank you for helping improve Ephyrio.

## Prerequisites

- macOS with Xcode 16+ (Swift 6 strict concurrency; developed with Xcode 27.2)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- Python 3.9+ (for localization and notice checks)

## Building & running

1. Generate the Xcode project (it is git-ignored):
   ```bash
   xcodegen generate
   ```
2. Open `Ephyrio.xcodeproj` and choose a simulator destination (`Ephyrio-iOS`, `Ephyrio-tvOS`, `Ephyrio-macOS`, or `Ephyrio-watchOS`). Simulator builds require no Apple Developer Team.
3. For **physical device builds**:
   ```bash
   cp Configs/Local.xcconfig.example Configs/Local.xcconfig
   ```
   Set `DEVELOPMENT_TEAM` in `Configs/Local.xcconfig` (git-ignored) and adjust the bundle identifier prefix in `project.yml` if needed.
   Note: `iOS/App/Ephyrio.entitlements` includes `com.apple.developer.carplay-audio`, which requires Apple approval per Team ID. Remove that key locally if signing for a personal device without CarPlay entitlement approval.

## Verification

Never commit server URLs, usernames, passwords, tokens, or `.p8` / `.env.local` files.

```bash
swift test --package-path Packages/JellyCore
python3 scripts/check-localizations.py
python3 scripts/generate-notices.py --check
xcodebuild -scheme Ephyrio-iOS -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:EphyrioTests-iOS build test
xcodebuild -scheme Ephyrio-macOS -destination 'platform=macOS' -only-testing:EphyrioTests-macOS build test
xcodebuild -scheme Ephyrio-tvOS -destination 'platform=tvOS Simulator,name=Apple TV 4K (4th generation)' build
xcodebuild -scheme Ephyrio-watchOS -destination 'generic/platform=watchOS Simulator' build
```

Live server tests in `Packages/JellyCore` are opt-in via environment variables (`EPHYRIO_LIVE_URL`, and `EPHYRIO_LIVE_COUNT_PLAYS=1` / `EPHYRIO_LIVE_WRITE_PLAYLIST=1` for mutating tests).

## Pull requests

- Keep changes focused, readable, and aligned with the invariants in [CLAUDE.md](CLAUDE.md).
- Run `xcodegen generate` after adding, removing, or moving files or editing `project.yml`.
- Contributions are licensed under [MPL-2.0](LICENSE).
