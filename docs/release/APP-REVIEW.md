# Review and public information preparation

Status: working checklist, updated 2026-12-10 after macOS App Review Guideline 5.2.5 feedback. No credentials, public contact details or server addresses belong in this file.

Customer support and in-app bug-reporting scope are specified in [SUPPORT.md](SUPPORT.md). App Review contact
information is separate from the public support page and is entered in the private submission fields.

## Reviewer access

Prepare a dedicated least-privilege Jellyfin demo user, an external HTTPS endpoint and a small original/licensed music
catalog. Include albums, artists, playlists and a downloadable song, with any required streaming/transcoding permission.
Verify the endpoint from outside the home network, without a VPN. Keep it running throughout review.

Apple asks for full reviewer access to account-based functionality and an active backend. Provide the working server,
username/password and instructions privately through App Review information. An internal DEBUG fixture is not a
Release demo mode. See [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/).

## Draft reviewer notes

This application is an independent music client for a user-supplied Jellyfin server. Music is not bundled or sold.
The first release is free and contains no subscription purchase. Use the review account supplied in the private
App Review fields. Sign in using the password flow; Quick Connect is also supported.

Browse Home/Library, search an artist, open an album and play its songs. Favorites and playlist changes are stored on
the chosen Jellyfin server. On iPhone, use a song/album/playlist menu to download music, then open Downloads for local
playback. CarPlay is part of the iPhone build. Mac and TV provide metadata caching, not audio downloads.

## Current review status and subtitle decision (2026-12-10)

The owner reports that the iOS and tvOS versions are released, while macOS 1.0 (1) was rejected on 2026-12-10 under
Guideline 5.2.5 (Legal - Intellectual Property) because the shared App Store subtitle used `CarPlay` (`CarPlay, Offline & TV Player` and localized equivalents, including `Mac` in `en-GB`).

The owner selected `"Stream Your Own Library"` for English (US) and localized equivalents across all nine store locales
in [METADATA.draft.json](METADATA.draft.json). All Apple product trademarks (`CarPlay`, `Mac`, `TV`, etc.) and
`Jellyfin` remain excluded from the shared subtitle. Factual compatibility wording remains in the titles and longer
descriptions. Apple documents app name and subtitle as shared App Information across platforms, so verify every active
localization in App Store Connect.

No App Store Connect metadata has been changed by this repository update. The owner must save the new subtitle across
all active localizations in **General → App Information** and resubmit the macOS 1.0 (1) version (no new binary build
is required).

HTTP access supports independently hosted local Jellyfin servers whose address is chosen by the user. The supplied
review endpoint uses HTTPS. Final ATS notes should name the actual reviewed behavior and reference ADR-007.

## Privacy/support pages and final assessment

The public privacy policy must accurately cover the final application and any site/server services:

- Server address, login and token handling: credentials go to the selected server; the token is stored in Keychain.
- Metadata, preferences, recents, artwork, paused queue state and iPhone audio stored locally.
- Playback history/session reporting and favorite/playlist mutations sent to the selected Jellyfin server.
- Siri request handling and relevant Apple services; no claim that the app controls Apple's own processing.
- Cache/download clearing, sign-out behavior and contact/support handling.
- Any developer-operated demo/support/website logs or vendors, retention and a real public contact identity.

Apple defines collection in terms of accessible off-device retention. Complete the final App Privacy assessment
against actual data flows and third-party services; do not equate "no analytics SDK found" with an automatic
"Data Not Collected" answer. [Apple App Privacy details](https://developer.apple.com/app-store/app-privacy-details/).

The support page should explain server requirements, connection/login, stream/transcode permissions, download scope,
CarPlay and how to contact support. The owner-selected Support URL and explicitly approved Ephyrio privacy policy
are now published on the existing hosting. The app opens these pages (QR on TV). No additional reporting service
was implemented. The final account declarations still require the owner.

## Account and archive checklist

- Choose the public name and check it in App Store Connect; keep the already approved bundle identity.
- Add the three platform versions, set the free price and selected territories.
- Complete age/content rating and applicable account/compliance forms using the final supported content/features.
- The Account Holder must assess trader status and supply any required verified public business contact details;
  [Apple's EU trader guidance](https://developer.apple.com/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements/)
  describes the fields and verification. Do not guess the owner's legal status.
- Audit privacy manifests, encryption/export answers, permissions and dependency acknowledgements.
- Inspect actual distribution provisioning profiles for CarPlay/Siri and the Mac sandbox/network entitlement.
- Validate each Release archive in Organizer, upload, inspect processing warnings and test the installed TestFlight build.
- Check native Mac distribution separately from iPhone/iPad compatibility on Apple silicon; avoid presenting two
  unintended Mac offerings. Vision Pro is not a separately implemented native platform in this project.
- Finish localized screenshots and metadata, reviewer access and manual release scheduling. Submit platform versions
  with their proper build selections; approval and release status can differ between platforms.
