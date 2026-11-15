# Localization implementation brief

Status: implemented in P9.1; automated and layout verification in progress. Native-language editorial review remains pending.

## Initial language set

| Catalog locale | Name shown to the user | Store locale |
|---|---|---|
| en | English | en-US |
| pt-BR | Português (Brasil) | pt-BR |
| es | Español | es-ES |
| de | Deutsch | de-DE |
| fr | Français | fr-FR |
| it | Italiano | it |

These six languages are packaged in each app. Store copy and supported application languages must agree at submission time.

## Required behavior

1. Default to the device's preferred supported language; use English when no supported match exists.
2. Provide **System language** and explicit language choices in Settings on iPhone/iPad, Mac and TV, including a
   path from onboarding. Persist the choice locally on that device, independently of Jellyfin account credentials.
3. CarPlay follows the iPhone's app language. Rebuild visible template labels when it changes, without creating a
   second player or replacing playback/queue state. Native Siri/system prompts follow Apple's language controls.
4. Changing language preserves authentication, downloads, playback and queue. Define/test any navigation or focus
   reset explicitly; do not destroy account services to redraw translated labels.
5. Keep music metadata, server names, usernames and playlist contents in the language supplied by the server.
   Translate app-owned labels, validation, errors, counts, menus, shortcuts' descriptions and accessibility text.
6. Include onboarding, password/Quick Connect, permissions, Settings, empty/retry/loading states, notices, Downloads,
   CarPlay, Mac Commands/context menus and TV focus/remote labels. Catalog coverage alone does not prove call-site coverage.

## Implementation constraints

Use String Catalogs and standard localized formatting/plural rules. Audit dynamic String values separately from
SwiftUI literals, including model-provided errors and CarPlay's Foundation/UIKit strings. Respect the chosen locale
for app-owned formatting and preserve server metadata verbatim. Keep machine IDs, persistence keys, request paths
and test accessibility identifiers stable. Do not use method swizzling or private localization APIs.

Keep the core package free of UI framework imports. Resolve the app's strings consistently for SwiftUI and native
surfaces. Test the actual resource bundles rather than trusting a table containing translations.
Apple documents [string catalogs](https://developer.apple.com/documentation/xcode/localizing-and-varying-text-with-a-string-catalog)
and [preparing app text for translation](https://developer.apple.com/documentation/xcode/preparing-your-apps-text-for-translation).

## Acceptance before screenshots

- Verify first launch under each system language, explicit override, returning to System language, relaunch and fallback.
- Check each actual app target's packaged resources, permission text and model/menu/CarPlay strings.
- Exercise zero/one/many counts, long names and long translated labels at minimum Mac width and large iPhone text.
- Check TV focus contrast/overflow and restricted CarPlay lists with the longer German/French strings.
- Switch language while a queue exists and while downloading; verify the same engine, position, account and files.
- Keep existing English fixture tests deterministic by selecting English in their launch configuration.
- Add a small meaningful localization UI matrix and resource/format validation; deliberately break a translation or
  selection path to prove the regression can fail. Run the normal cross-platform checks after implementation.
- Obtain native-language editorial review for store text and terminology. Until then, translations remain drafts.

## Implementation and limits

`Shared/Resources/Localizable.xcstrings` and `InfoPlist.xcstrings` are shared by all three app targets. Typed
`L10n.text` calls preserve compiler extraction and locale-aware interpolation/plurals; `L10n.key` is reserved for
known app-owned Core/native labels. The core library stays free of UI/localization dependencies. Runtime metadata
is rendered verbatim. The shared observable preference uses the app's own UserDefaults domain; no account or
player is recreated. Regional variants resolve to the supported base language (Portuguese to pt-BR), then English
when none of the preferred languages is supported. A manual choice persists across sign-out and app relaunch.

CarPlay rebuilds its native templates when the app language changes, preserving the selected tab and shared player.
A pushed browse/search stack returns to that tab's root during this explicit language change. Vehicle restrictions
are reapplied. Siri's own assistant labels, system prompts and standard Mac menus use Apple's system/app settings;
they are not changed through private preferences. Localized permission descriptions are packaged for those prompts.

DEBUG-only fixture launches default to English. `--app-language <code>` enables an ephemeral preview override;
`--language-test-suite <unique-name>` isolates the persistence UI regression. Neither bypass exists in Release.

Run `python3 scripts/check-localizations.py`, optionally with `--extracted-dir <compiler-output-directory>`. It
checks language coverage and format arguments; hosted tests inspect the actual compiled resources and plurals.
A deliberate English-bundle mutation produced 15 failures in the hosted localization regression and was restored.
The iPhone UI regression verifies Portuguese, live labels, unchanged music metadata/player, relaunch and System
language. German onboarding and the minimum-width Mac Home/Settings were inspected. Fresh signed-out iOS startup
completed at 1,901 ms, compared with 1,896 ms immediately before localization, with no >100 ms animation gaps.

Final cross-platform results and remaining owner checks are recorded in the owner checklist and PLAN.md.


The first complete localized iOS matrix ran 181 tests: 178 passed; three UI tests failed because they looked for
native English Clear text/Reorder labels while the newly localized app enabled the simulator's Portuguese system
labels (Clear text was observed as Limpar texto). Fixture launchers now explicitly select English through standard
XCTest launch arguments. App production code does not change Apple's language preferences. Queue order, player state
and search assertions remain strict. The final rerun is recorded in PLAN.md. Cache byte counts also use the selected
locale; the English zero unit is now Foundation's `Zero kB`, while German renders `0 kB`.
