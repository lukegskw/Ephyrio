# Support and bug-reporting proposal

Prepared 2026-11-15 in response to the owner's publication questions. This is a concrete proposed release scope;
no support endpoint, mailbox, ticket system, diagnostics upload or in-app Help screen has been deployed.
The public name/domain is still undecided.

## Apple-facing and customer-facing contacts

| Audience | Required/prepared information | Destination |
|---|---|---|
| Customers | A working public Support URL with actual contact information and help. | Product page → support website. |
| App Review | Contact name, email and phone for questions about the submission, plus private review access details. | App Store Connect App Review information. |

Apple describes these separate fields in [Platform version information](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/).
The website/mailbox can be the initial customer support channel. No staffed live chat is proposed for the first release.
Any applicable public business contact requirements are a separate account/compliance step in APP-REVIEW.md.

## What established apps demonstrate

- **Spotify:** a help center, a contact route and community support; its community issue guide asks for useful
  reproduction/context such as the app version. [Contact](https://support.spotify.com/us/article/contact-us/),
  [issue-reporting guide](https://community.spotify.com/forum/en/kb/articles/831-how-do-i-report-an-issue-i-am-experiencing-with-the-app).
- **Signal:** user-triggered debug-log sharing and support requests for problems; its desktop flow lets the user
  inspect/edit the debug log. [Debug logs](https://support.signal.org/hc/en-us/articles/360007318591-Debug-Logs-and-Crash-Reports).
- **Firefox for iOS:** a structured in-app report for broken websites, optional screenshot/context and a report
  preview. [Reporting flow](https://support.mozilla.org/en-US/kb/report-site-issues-firefox-ios).

These are patterns to adapt, not evidence that the JellyBeat implementation already has any of these services.
The useful common pattern is self-service help plus a structured report and a central triage queue.

## Proposed first-release scope

### Public support site

Provide localized setup/troubleshooting articles and a private report/contact form. Initial topics: connecting a
Jellyfin server, login/Quick Connect, playback/transcoding, downloads/offline scope, CarPlay/Siri and platform-specific
controls. Show a public support email under the chosen domain. Keep privacy information and support reachable even
if the app will not launch or cannot sign in.

Route submissions and email to one private support queue. A mailbox plus a small form is enough initially; a hosted
help desk can replace the inbox when volume justifies it. Avoid requiring a GitHub account to obtain support.
Do not automatically publish customer reports. Optional public issue tracking can receive curated, sanitized issues.

### In-app entry points

| Platform | Proposed access |
|---|---|
| iPhone/iPad | Settings → Help → Help Center / Report a Problem / Contact Support; also available from onboarding. |
| Mac | Help menu and Settings → Help, using the same report destination. |
| Apple TV | Settings → Help with a short URL and QR code for completing the report on a phone/computer. |
| CarPlay | Report from the iPhone, with CarPlay as an issue category; keep report entry out of the driving UI. |

TV QR codes should carry only the public help address and explicitly approved non-sensitive technical context.
Do not embed a Jellyfin address, username, access token or authentication/session handle in the QR code.

### Report contents and handling

Ask for a brief description and what the user expected versus observed, with reproduction steps when available.
Offer categories for connection/login, playback, browsing/favorites, downloads, Siri/CarPlay and interface.
Prefill app version/build, platform/OS and app language. Device model and Jellyfin version can be included when
available and disclosed in the preview. A reply email and screenshots are user supplied; clearly distinguish required
fields from optional ones. No separate support account should be required.

Return a report reference and confirmation. Suggested internal states: New → Needs information → Confirmed →
In progress → Fixed in version → Closed. Store enough contact information to ask a follow-up when the user opted in.
Do not promise a response time until the owner chooses one that can be maintained.

### Optional diagnostics

Start with a small allowlist of technical fields and structured operation/error codes, not a dump of arbitrary
network logs, the app container or Keychain. Never include passwords, tokens, authenticated URLs, server addresses,
usernames, track names, playlist contents or listening history by default. User-entered text and screenshots may
contain personal information; give the user a chance to inspect the whole report before submission.

Attachments need explicit selection and bounded size. Define retention/deletion and the actual support provider
before shipping. Reflect support emails, reports and any diagnostics service in the public privacy policy and
reassess the store declarations against [Apple's App Privacy definitions](https://developer.apple.com/app-store/app-privacy-details/).
No new analytics/crash SDK is selected by this proposal.

## Crash reports complement manual reports

Use Apple's crash reports and retained archive/dSYM files first. App Store crash visibility depends on the user's
diagnostic-sharing choices; TestFlight testers share crash reports automatically. Apple's reports cannot replace a
description of an incorrect favorite, blank view or other non-crashing problem.
[Apple: acquiring crash reports](https://developer.apple.com/documentation/xcode/acquiring-crash-reports-and-diagnostic-logs).

Current project audit found DEBUG-only startup tracing, not a customer-facing Release diagnostic-export flow. The
new report/diagnostic scope needs implementation and meaningful redaction/preview/transport tests before publication.

## Remaining decisions and acceptance

The owner must choose the public name/domain, support email/provider and public contact identity. Decide whether
the initial form goes to a mailbox or an existing ticket service, plus retention and a realistic response policy.
This does not require buying a large support suite before launch.

Before submission, verify working support/contact/privacy links from every target and onboarding; actual successful
delivery, reference/confirmation, failure/retry without duplicate reports, localized labels, TV QR destination,
accessible form controls and attachment review. Verify with adversarial fixtures that credentials/private server
metadata never enter automatically attached diagnostics. Public customer reports must remain private by default.
