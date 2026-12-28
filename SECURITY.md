# Security policy

Agrent for iOS is the native client of the Agrent farm-operations service. It
holds a person's session, their farm's records and other people's messages on
a phone that can be lost, sold or handed on. This document says how to report
a vulnerability in the app, what to expect in return, and the safe-harbour
commitments that apply to good-faith research.

## Reporting a vulnerability

Report it **privately**, through GitHub:
[Report a vulnerability](../../security/advisories/new). If that page is not
available here, use the same page of the
[server's repository](https://github.com/RodnaPamet/agri-saas/security/advisories/new)
and say the report is about the iOS app; the same people read both.

If neither works, open a public issue saying only that you have a private
report to share, and wait for an answer. Do NOT paste the details.

Please do not open a public issue, pull request or discussion about a
suspected vulnerability: disclosure before a fix puts people at risk, and an
installed app is not updated the moment a fix exists.

A complete report usually has:

- what the problem is and what it allows;
- the steps to reproduce it;
- the app's version and build («Профил» or TestFlight shows them), the iOS
  version and the phone, or the commit you read;
- a way to reach you. Anonymous reports are accepted, and are slower.

Leave real people's data out of it: no names, messages, field outlines or
tokens, your own included.

## What to expect

| Phase | Target |
| --- | --- |
| Acknowledgement of receipt | Within 2 business days |
| First assessment of severity | Within 5 business days |
| Status updates | At least weekly while the report is open |
| Fix | 30 days for high/critical, 90 days for medium/low (best effort) |
| Public disclosure | Agreed with you, once a fixed build is available |

If we cannot reproduce it or think it is out of scope, we say why.

## Scope

In scope:

- the app in this repository (`Agrent/`): sign-in and the session, what it
  keeps on the phone, what it sends and to whom, the links and notifications
  it opens, and the web pages it shows;
- the build and upload to TestFlight (`.github/`).

The server, its API and the web app belong to
[agri-saas](https://github.com/RodnaPamet/agri-saas); report those there. If
you are not sure which side a problem is on, report it to either.

Out of scope:

- anything that needs a jailbroken or already compromised phone, or its
  passcode;
- third parties' own services (Apple, Google, Microsoft, Open-Meteo, Sentry);
- denial of service, social engineering and physical attacks;
- a scanner's output with no demonstrated effect.

## Safe harbour

We will not take legal action against research that:

1. makes a good-faith effort to follow this policy;
2. avoids privacy violations, destruction of data and interruption of the
   service;
3. uses only accounts and farms you own or have written permission to test.
   The app talks to the live service, so a message, a listing or a report you
   send reaches real people;
4. gives us a reasonable time to fix the problem before it is made public.

## Recognition

With your permission we thank you in the release notes of the fix. If you
prefer to stay anonymous, say so in the report.

## What the app does today

Useful when scoping a report; a way around any of these is worth saying
prominently.

- The session's tokens are in the Keychain, on this device only
  (`TokenStore`). Signing out revokes the session on the server where it can
  be reached, and clears the phone either way (`SessionReset`).
- No URL disk cache (`NoURLCache`). The one cache on disk is `ResponseCache`,
  keyed by person and farm and emptied on every sign-in and sign-out. Messages
  and administration data are never in it.
- One thing of messaging is on disk: a person's own unsent direct messages and
  the names of their conversations (with each one's id, and whether it is their
  own request still unanswered), encrypted with a key in the Keychain on
  this device only, and out of backups (`MessageVault`). Nothing the other
  person wrote. Sign-out, account deletion and a suspension erase both the file
  and the key.
- Previews, exports and voice recordings are on disk only while in use, under
  file protection, and leftovers are removed at launch and at sign-out.
- Pictures from other people are decoded to a bounded size.
- The app switcher shows a cover instead of a signed-in screen.
- Places go to the weather services rounded, and requests to third parties
  carry no session.
- The key that signs and uploads a build is on the build machine only while
  Apple's tools and this repository's scripts run.
- CI refuses credential-shaped strings anywhere in the tree, fixtures
  included. This repository is public, and its fixtures are synthetic.
