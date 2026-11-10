# Architecture & design decisions (ADRs)

## ADR-001: Visual identity "Verdão" (subtle green on graphite)

**Date:** 2026-11-10
**Status:** Accepted

### Context
The app needs its own visual identity (see CLAUDE.md: original identity, no copied branding). Three directions were mocked up in `docs/design/`: a dark teal/coral theme, a subtle neobrutalism theme (discarded), and a green theme. The owner chose the subtle green theme.

### Decision
Use the "Verdão" theme, subtle edition. Reference mockups: `docs/design/index-green.html`, `ios-green.html`, `carplay-green.html`, `tvos-green.html` (tokens in `docs/design/style.css` + `green.css`).

Design tokens (dark appearance):

| Token | Value | Use |
|---|---|---|
| ink | `#0d100e` | Base background |
| ink-2 | `#141815` | Cards, tab bar |
| ink-3 | `#1c211e` | Chips, mini-player, ghost buttons |
| line | `#28302b` | Separators, borders |
| text | `#f3f5f3` | Primary text |
| muted | `#8f9a93` | Secondary text |
| accent | `#2bb673` | Playback, active state, progress, focus ring |
| brand tint | `#006437` | Only as a faint tint (~30% opacity) behind Now Playing and album headers |
| gold | `#e9c46a` | Favorites and small highlights |

Rules:
- Surfaces stay neutral graphite. Green is an accent, not a surface color.
- Palette only: no club crest, logo or other third-party marks.
- Artwork comes from the server; the mockup gradients are placeholders.
- macOS uses the same tokens and dark appearance (mockup: `docs/design/macos-green.html`).
- Tokens live in `Shared/` (color assets / a `Theme` type) so iOS, tvOS and macOS share them.
- CarPlay uses system templates (`CPTabBarTemplate`, `CPListTemplate`, `CPNowPlayingTemplate`). The theme does **not** apply to its chrome. Only artwork, tab/button icons and content are ours. Do not try to restyle CarPlay.

### Consequences
- iOS, tvOS and macOS share one token set; no per-platform palettes.
- Dark appearance is the primary design. A light appearance is not designed yet; add a task if needed.
- Contrast of `#2bb673` on `ink` must be checked as part of P6.5 (accessibility).

## ADR-002: App name "Biolume" and logo

**Date:** 2026-11-10
**Status:** Accepted

### Context
The working name "JellyMusic" was provisional. The first-choice name "Medusa" was rejected: an app named "Medusa - Jellyfin Client" (Entertainment) already exists on the US App Store, plus several other "Medusa" apps. Candidates were checked by exact-name search on the US App Store; "Biolume" had zero hits.

### Decision
- App name: **Biolume**. Replaces "JellyMusic" everywhere (schemes `Biolume-iOS`, `Biolume-tvOS`, `Biolume-macOS`, `Biolume.xcodeproj`, `BiolumeApp`, `Client="Biolume"` in the auth header). `JellyCore` keeps its name: it is the Jellyfin-facing core package, not the product name.
- Logo: a glowing jellyfish bell whose tentacles act as equalizer bars, using the ADR-001 colors (accent `#2bb673`, brand tint `#006437`, gold spark `#e9c46a` on graphite `#0d100e`). Files: `docs/design/logo/biolume-icon.svg` (opaque 1024 master, no pre-rounded corners), `biolume-mark.svg`, `biolume-lockup.svg`. Preview: `docs/design/logo.html`.

### Consequences
- Not yet verified: trademark registries (USPTO/EUIPO), other App Store regions, domain and social handles, and Jellyfin's brand guidelines for referring to Jellyfin in store copy. Do these before any public release (TestFlight/App Store).
- The logo is a provisional master. Before shipping: outline the lockup text, export the required icon sizes (Xcode asset catalog; tvOS needs layered imagery) and check legibility at small sizes.

## ADR-003: XcodeGen to generate the Xcode project

**Date:** 2026-11-10
**Status:** Accepted

### Context
The repo needs three app targets (iOS, tvOS, macOS) plus a local Swift package. A hand-maintained `.xcodeproj` is hard for agents to edit and produces noisy diffs.

### Decision
Use [XcodeGen](https://github.com/yonaskolb/XcodeGen) (installed with Homebrew, v2.46.0) to generate `Biolume.xcodeproj` from `project.yml`. It is a development tool only: it adds no code or dependency to the app. The generated project is git-ignored; run `xcodegen generate` after changing `project.yml` or the file layout.

### Consequences
- Anyone building the app needs XcodeGen installed (`brew install xcodegen`).
- Target settings (bundle ID, deployment targets, entitlements, schemes) live in `project.yml`, not in Xcode's UI. Edits made in Xcode's UI are lost on the next generate.

## ADR-004: Simulator destinations and bundle ID

**Date:** 2026-11-10
**Status:** Accepted

### Context
The verification commands named `iPhone 16` and `Apple TV`, which do not exist on this machine (Xcode 27.2: iPhone 17, Apple TV 4K (4th generation)).

### Decision
Verification destinations: `platform=iOS Simulator,name=iPhone 17` and `platform=tvOS Simulator,name=Apple TV 4K (4th generation)`. Bundle ID for all three apps: `com.gigliodev.biolume` (same ID across platforms, for universal purchase). Deployment targets: iOS 18, tvOS 18, macOS 15.

### Consequences
Another machine may have different simulator names; adjust the commands in `CLAUDE.md` and `PLAN.md` together if so.

## ADR-005: Apple Developer account and CarPlay entitlement

**Date:** 2026-11-10
**Status:** Accepted

### Context
Running on a device, using CarPlay and distributing the app need a paid Apple Developer account and, for CarPlay, an approved entitlement.

### Decision
- Apple Developer **Team ID: `Q2U989KS97`** (not a secret). Set as `DEVELOPMENT_TEAM` in `project.yml`.
- **CarPlay Audio** entitlement (`com.apple.developer.carplay-audio`) was requested on 2026-11-10 for bundle ID `com.gigliodev.biolume`. Status: pending Apple approval.

### Consequences
- Until approval, CarPlay is developed and tested only in the CarPlay Simulator (P4.1-P4.6). Do not add the entitlement to a build that is signed for a real device before approval: signing fails without it in the provisioning profile.
- When approved: enable the CarPlay Audio capability for the App ID, regenerate the provisioning profile, add the entitlement to the iOS target in `project.yml` and unblock P4.7.
