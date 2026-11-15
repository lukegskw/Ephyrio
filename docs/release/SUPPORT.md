# Support channel

The owner selected a single external support page on 2026-11-15:

https://lukegskw.github.io/vouchpass-frontend/support

Ephyrio exposes a localized Support button in onboarding and Settings on iPhone/iPad and Mac. Apple TV shows a
QR code containing exactly the same URL, because tvOS has no general-purpose web browser. The app does not add
account information, server addresses, logs, diagnostics, attachments or query parameters to the link. The user
chooses whether to contact support on that page. No new domain, support website, report form, ticket service,
telemetry SDK or diagnostics upload is part of this release scope. This supersedes the earlier support proposal.

The exact page was observed in Chrome displaying its support contact. A command-line request returned HTTP 404,
while the client-rendered page worked; do not conclude from the status alone that the support UI is inaccessible.
Verify the link from Safari and the shipped targets before submission. This repository does not modify that site.

App Store Connect's customer Support URL should use this same address. Private App Review contact details and
a public privacy-policy URL that covers Ephyrio are separate submission requirements. The owner approved and published
https://lukegskw.github.io/vouchpass-frontend/privacy-ephyrio on 2026-11-15. The existing page's
VouchPass document title does not establish that any privacy notice on that site applies to Ephyrio.
