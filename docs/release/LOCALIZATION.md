# Localization implementation brief

Status: requested and scoped; not implemented by the release-preparation audit.

## Initial language set

| Catalog locale | Name shown to the user | Store locale |
|---|---|---|
| en | English | en-US |
| pt-BR | Português (Brasil) | pt-BR |
| es | Español | es-ES |
| de | Deutsch | de-DE |
| fr | Français | fr-FR |
| it | Italiano | it |

This is the initial proposed set for wider reach, not a claim of current app support. More languages can be added
after this pipeline is validated. Store copy and supported application languages must agree at submission time.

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

No resource catalog, language picker or live language switching was added in P9.0. P9.1 is the next code task.
