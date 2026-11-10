# CLAUDE.md

Native Jellyfin music player for iOS, CarPlay, tvOS and macOS.

## Before doing anything
1. Read `PLAN.md` fully, especially section 0 (handoff protocol) and the **Progress** table.
2. Read `docs/DECISIONS.md` if it exists.
3. Work on exactly one task at a time, and update the Progress table before you stop.

## Rules
- Swift 6 strict concurrency, SwiftUI, `@Observable`. No Combine in new code.
- `Packages/JellyCore` must not import SwiftUI, UIKit, AppKit or CarPlay, and must build for iOS, tvOS and macOS.
- Closures given to Apple APIs that call back on their own queue (MediaPlayer remote commands and artwork, AVFoundation observers, NotificationCenter, NWPathMonitor) must be marked `@Sendable`. Formed inside `@MainActor` code they are bound to the main actor and the Swift 6 runtime crashes the app when the system calls them from another thread. `SendableClosureRuleTests` enforces it for the APIs it lists.
- One shared `PlayerEngine` instance per process, used by the phone/TV/Mac UI, CarPlay and Remote Commands.
- No new third-party dependencies without an ADR in `docs/DECISIONS.md`.
- Never commit server URLs, usernames, passwords or tokens.
- Original visual identity: do not copy another app's branding, icons or visuals.
- Commit format: `P<phase>.<task>: <message>`.

## Project generation
The Xcode project is generated from `project.yml`. After changing it (or adding/removing files), run `xcodegen generate`. Do not hand-edit `JellyBeat.xcodeproj`.

## Verify before marking a task done
```bash
swift test --package-path Packages/JellyCore
xcodebuild -scheme JellyBeat-iOS -destination 'platform=iOS Simulator,name=iPhone 17' build test
xcodebuild -scheme JellyBeat-tvOS -destination 'platform=tvOS Simulator,name=Apple TV 4K (4th generation)' build
xcodebuild -scheme JellyBeat-macOS -destination 'platform=macOS' build   # once the macOS target exists (P1.1)
```
