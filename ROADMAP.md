# Agrent iOS — UI roadmap

Scope set by the owner on 2026-09-21: **calculator, exchange, locations, admin**
— not the full web experience. The web app has 70 operator pages; this plan
covers four areas and deliberately leaves the rest on the laptop.

## How changes land

**Branch → PR → CI → merge.** Not direct pushes to `master`.

Everything before 2026-09-21 went straight to `master` — 24 commits, no pull
requests, no automated gate. The history is clean and each commit is
separately revertible, but nothing was ever checked by anything except the
author running the tests locally.

CI (`.github/workflows/ci.yml`) runs on every PR and every push to `master`:

| | |
|---|---|
| Guards | no committed credentials; `Agrent.xcodeproj` and `Agrent/Info.plist` stay untracked |
| Generate | `xcodegen generate` — the project is derived, so CI builds it the way a developer does |
| Verify | `CFBundleURLSchemes` contains `bg.agrent.app` — the silent failure that only shows at sign-in |
| Test | full suite on a simulator resolved at runtime, not pinned |
| Warnings | fails on any source warning — 0 allowed since Swift 6 language mode (P4.6, #195) |

The credential guard is not hypothetical: a GitHub PAT was pasted into this
file during development. It was caught before it was committed, but only
because someone looked, and this repo is public.

## Where we are

Shipped and proven end to end on a device simulator (2026-09-21):

| | |
|---|---|
| Auth | PKCE → system browser → code exchange → Keychain → bearer on `/api/t/**` |
| Journal | list renders live tenant data |
| Build | `xcodegen generate` → `xcodebuild` clean, 0 errors |

**Known-unverified, carried deliberately** — do not let a green build launder these:

- `LogEntryType`'s five added cases (`SEEDING`, `TRANSPLANTING`, `IRRIGATION`,
  `LAB_TEST`, `GRAZING`) and the removal of `OTHER`. The live tenant holds only
  `INPUT_APPLICATION` and `ACTIVITY`, so nothing has ever exercised them. Set
  equality against `enums.prisma` was checked by READING. First real `Сеитба`
  entry is the first live test.
- ~~`notes` was displayed nowhere, so nobody knew what was in it.~~
  **CLOSED 2026-09-22 by the device.** The field is rich-text HTML on both
  ends, and the first screen to render it printed `<p>` tags at the operator.
  Of the entries in the live tenant carrying notes, **2 of 2** contain HTML —
  read out of the app's own `ResponseCache`, not assumed from the schema.
  Fixed both directions: `RichText` (#13 read, #14 write).

  **The lesson is worth more than the bug.** A field's format is not known
  until a screen displays it. `JournalRow` renders title, type, date and
  status and never touched `notes`, so the app carried a wrong assumption
  about a column for as long as it had no reason to look. Every remaining
  phase adds screens that display fields nothing has displayed before —
  parcels, members, listings — and each one is the first real test of what
  that field actually holds. Green CI cannot find this class; only rendering
  it can.
- ~~`APIClient`'s status switch has no `304` case.~~
  **CLOSED — it was already closed, and this entry was stale.** `0871eaf`
  took the line ("a 304 is a success, not Грешка от сървъра (304)"). Traced
  end to end 2026-09-23: `case 304 → APIError.notModified`, `CachedResource`
  serves the cached copy as `.fresh` rather than `.stale` — the server has
  just confirmed it is current — and only the 304-with-nothing-cached case
  surfaces, as «Данните не са променени.»
  **The lesson is the staleness, not the line.** This list exists to stop a
  green build laundering unverified work, and an entry that describes a gap
  which no longer exists laundering it just as effectively — it spends the
  reader's attention on a fixed problem and lends false weight to the
  entries beside it. Checking one cost four greps.

- ~~Five `LogEntryType` cases and the removal of `OTHER` were verified by
  READING `enums.prisma`; nothing has exercised them.~~
  **Superseded 2026-09-23.** Still unexercised, and it no longer matters the
  same way: the enum is now `LenientDecodable`, so an unrecognised value
  costs one row a neutral «Друг вид» chip instead of blanking the whole
  ДНЕВНИК. The frequency argument favoured strict — the server enum has
  changed once, at inception — and the asymmetry beat it. See
  `LogEntryType`'s header.

- ~~Google sign-in on TestFlight 0.1.0 (2.1) came back to the sign-in
  screen with nothing said (#379).~~ **FIXED 2026-10-21.** The cause: the
  sheet shared Safari's cookie jar. Safari held a website session for
  another account, so the server refused the Google account into it and
  sent the sheet back to `/login?error=…`, which the website doesn't show.
  The owner chose (2026-10-21) to give each sign-in its own empty jar
  (`prefersEphemeralWebBrowserSession = true`), even though Google now asks
  for the account each time. The website's half (showing its sign-in
  errors) is for agri-saas.
- ~~Sign-in rendered raw JSON and English.~~ **CLOSED 2026-09-23,** and it
  was found while checking the entry above rather than by looking for it.
  `AuthError.server` carried the whole response body and `friendly` returned
  it unchanged, with `error.localizedDescription` as the fallback — so the
  first screen a farmer sees could print `{"error":{"code":…}}` or
  "Could not connect to the server." under a Bulgarian heading. Both are
  defects the rest of the app had already fixed; sign-in was simply never
  revisited when they were.
- ~~The journal list was counted at "at least 10" of an expected 11.~~
  **CLOSED 2026-09-21: 11, confirmed on screen by the owner.** Matches the
  production count exactly (`INPUT_APPLICATION` 9 + `ACTIVITY` 2), so the
  database prediction and the rendered list agree.
- **`Retry-After` (#112) is held by unit tests and has never met a real
  429.** What changed: `APIClient` reads the header — never the body — on a
  429 or 503 and carries it as a fifth value on `APIError.http`; every 429
  now reads in Bulgarian, where the server's English sentence used to reach
  the farmer; and the outbox pauses the whole queue in memory, spends no
  attempt on a 429 and wakes itself at the server's moment
  (`Agrent/Core/RateLimit.swift`). The pause's alarm is the first trigger
  that outlives the signed-in screen, and a review found what that exposed:
  signed out inside a pause, the alarm drained with no token and stamped
  every queued spray REFUSED — permanently, for records the server never
  saw. A drain now stops on `notSignedIn` and touches nothing, which also
  covers the older case of a session that dies mid-drain. A 426 gets the same
  stop since #168, and nothing asks again until a relaunch; never met — this
  app has declared `x-agrent-client-version` since #169 — 1, 2 since #185
  (contract 2 went live with agri-saas #1390), and 3 since agri-saas's
  MultiPolygon narrowing (2026-10-09) — and the server's floor is 1 —
  so the banner's «…остаряла…» line, and the spray sheet's
  «Запази за по-късно» on a 426 (#169), have never rendered. No seam answers a
  429 or carries `Retry-After` — the unit suite runs with no seam at all,
  and the UI-test fixture protocol serves recorded GETs with 200 and refuses
  everything else with 501 — so the chain is proven in pieces: the parser
  against built responses, the pause against a fake clock, the drain's order
  by a source check, never end to end. Not verified:
  - the alarm across a real suspension. `ContinuousClock` counts the time
    away by contract; nobody has watched it on a device, and the foreground
    flush is the backstop if it does not;
  - whether production responses carry `Date`. It matters only for the date
    form of `Retry-After`, which this server never sends;
  - whether Upstash's sliding window counts rejected hits, which decides how
    long a streak of 429s lasts;
  - the banner's new line, «Изпращането продължава автоматично …», is new
    copy and not yet the owner's. It HAS been rendered — `OutboxBanner.swift`
    compiled against stand-ins for the store, inside `MainTabView`'s stack,
    on the iPhone 17e simulator, at Large, xxxLarge, accessibility3 and
    accessibility5 in both orientations — and that is what capped the
    banner: at accessibility5 the caption had left the tab 122 points in
    portrait and 42 in landscape. The banner now scrolls inside half the
    height, the tab keeps 332 and 141, and nothing moved at Large or
    xxxLarge. What is left at accessibility5, measured and not fixed: the
    caption sits below the banner's own fold, and «Изпращането» and
    «автоматично» break mid-word, as the headline and «Изпрати» already
    did there. Stacking the row at accessibility sizes would end the breaks
    but push «Изпрати» below the fold in landscape, so it waits with the
    caption's order and length for the owner;
  - neither the sentence VoiceOver reads for the banner nor the
    announcement «Изпрати» now makes when its own pass meets a 429 has been
    heard on a device. The announcement is high priority so the focus move
    that follows a vanished control does not cut it short — which is the
    documented behaviour, not an observed one;
  - `BgDate.time` on a phone set to 12-hour time;
  - ~~`RateLimitPause.messages` exists and nothing uses it: messaging is not
    built.~~ The conversation's composer uses it (#114): a send's 429 pauses
    the farm's message budget, the composer says until when, and nothing is
    sent when it reopens. Never met a real 429 either.
- **Exchange messaging's writes are built and NOT EXERCISED** (#114, PARITY
  Gap 7): open a thread, send, close, block, unblock and retract. And
  `read`, which fires on OPENING a conversation — so no real conversation
  has been opened from this app, and every screen was checked only against
  the synthetic fixtures under the seam, where every write is answered 501.
  What that leaves unverified:
  - `body` is plain text by READING `sanitizePlainText` (agri-saas
    `exchange-messaging.ts:563`), not by rendering one; the first real
    message is the first real test — the `notes` lesson above. Tombstones
    and `mine` have never been seen on the wire either;
  - the send key's replay (`replayed: true`) and `reopened` have never
    come back from a server;
  - the read race is INTERIM: a mark whose `readAt` passes the newest
    message shown is followed by one refetch. Revisit this entry when the
    server's `{upTo: messageId}` lands in `openapi.json`;
  - spec gaps at 11b00118: open-thread's 200 (already open) is prose, not a
    declared response; `Idempotency-Key` on the send is prose, not a
    declared header parameter; `Retry-After` is declared on none of the 429
    responses;
  - **device-only checks, none done:** Борса's four sections as a row of
    chips on a phone (measured in the simulator only: four segments ask for
    464pt, a phone has 370, so the chips take over) and at the
    accessibility sizes; the three bubbles (#1323) side by side on a real
    screen in sunlight — all three pairs are now MEASURED
    (`Palette.Bubble`, `PaletteTokenTests`), but whether a colleague's gold
    tint reads apart from the other side's neutral tint at arm's length is a
    device question; the scroll to the newest message, with and
    without Reduce Motion; the tab badge and the app menu row's «Борса (N)»;
    Voice Control telling «Изпрати съобщението» / "Send message" apart from
    the outbox banner's «Изпрати» / "Send"; the composer above the keyboard
    and the tab bar at the accessibility sizes.
- **Marking a field operation's parcel lines (#138, PARITY Gap 8) — built
  and NOT EXERCISED. The first real mark is the owner's.** A DONE deducts
  dose × area from the product's inventory lot and files an INPUT_APPLICATION
  entry in the ДНЕВНИК; un-completing reverses neither, and the last line
  moves the job to PENDING_REVIEW and queues the farm-record PDF. So nothing
  here has been sent to the server — development, CI and A11yShots included
  (the seam answers every mark 501) — and every piece is held by unit tests on
  fakes and by READING the route. What that leaves unverified:
  - `version` on each line of `GET /field-operations/{taskId}`. The spec's
    `OperationParcel` does not list it; the route returns the raw Prisma row,
    so it arrives by `.passthrough()`. Read in source, not seen in a
    response. Without it a line shows and offers no button;
  - the 409 body for this route (`currentVersion`, `currentStatus`,
    `expectedVersion` under `error.details`), the `alreadyApplied` replay,
    and the 403 `OPERATION_NOT_ASSIGNED_TO_YOU` — read in `field-operation
    .ts`, never met;
  - the outbox's replay of a mark and the conflict resolver («Запази моята»,
    «Използвай сървъра»), end to end — the drain is proven with a recording
    sender, the If-Match by a source check (no URLProtocol seam in the
    suite);
  - the task's move to PENDING_REVIEW after the last line, shown by a re-read
    of the task when the mark's answer says `resolved`;
  - **device-only:** the line buttons with gloves, and at the accessibility
    sizes (the capture is default size only); VoiceOver's sentence per line
    and per button; the conflict card on a real screen.
- **Private conversations (agri-saas #1323, #1298) — adopted from the spec,
  never seen on the wire.** `senderUserId` / `fromMyFarm`, the per-person
  `mine`, `unreadCount` and `hasUnread`, several threads per buyer farm and
  the audience's 404 are read out of `openapi.json` and
  `exchange-messaging.ts` at 7af43f9 and exercised only on synthetic
  fixtures. Unverified: a real colleague's message carrying `fromMyFarm`;
  the 404 state reached from a stale inbox (the seam answers unknown
  threads 501, not 404, so A11yShots cannot photograph it — it is held by
  unit tests); the sibling note on a real inbox. **Server follow-ups**,
  recorded in PARITY Gap 7: a sender name for same-farm senders; something
  per thread to tell sibling inbox rows apart; the person-level block
  (#1314), after which the block strings need re-reading.
- **List and form chrome #164 — measured on the iOS 26.5 simulator only.**
  There is no iOS 17 runtime on the build machine. Unverified:
  - Борса's search prompt is a PLATFORM limit, kept open on #164:
    `secondaryLabel` on `tertiarySystemFill`, 3.12:1 in light. A styled
    `Text` prompt and an appearance proxy were read back from a hosted
    `.searchable` field unchanged on iOS 26.5; iOS 17 may draw a different
    grey, and nobody has measured it there;
  - the date pill's open state is the tint in the DARK capture (#d4af37);
    light and «Слънце» come from the resolved colours, not a capture. The
    calendar popover the pill opens is system-drawn and not measured;
  - the pickers that left `.navigationLink` — the dashboard's crop, spatial
    import's crop, the product form's kind and unit (`MenuPicker`), the
    insurance form's parcel and coverage (`PagePicker`) — and the lists
    moved onto the page were not photographed (only Борса and «Нов запис»
    were, to save usage). They are held by the build, `FormSurfaceTests` and
    `ListChromeTests`.

## Decisions locked

1. **MapKit, not MapLibre.** No SPM map dependency. Parcel geometry renders as
   `MapPolygon` overlays on Apple's basemap. Consequence accepted: the phone
   will not look pixel-identical to the web, and Apple's rural Bulgarian
   imagery is weaker than the tile route the web uses.

   **AMENDED 2026-09-24 — THREE layers, cycled by one button.** The owner
   saw the satellite view and asked for it in the schematic's place; asked
   again, once the schematic was actually gone, to have it back as a third
   option. The button therefore cycles rather than toggles:

   1. **Точни очертания** — true outlines with holes, over imagery, with the
      vegetation indices. The default, by the owner's choice.
   2. **Опростена** — one rectangle per parcel, its bounding box, over
      imagery, coloured sown or fallow. No index tiles: Earth Engine clips
      them to the true shape, so under a box the colour stops short of the
      corners and reads as missing data.
   3. **Схема** — the 2026-09-21 layer below, unchanged.

   The four bullets below still hold, and now hold for ONE of three modes
   rather than for the default. That is the real change: a farmer with no
   signal has to reach the schematic deliberately instead of opening onto
   it. The stale banner is what speaks first, and it says the data is old
   rather than that the map cannot draw.

   **2026-09-21 — a second, schematic layer, toggled by one button.**
   Alongside the MapKit view, a *tileless* mode that draws the parcels
   directly from their coordinates: flat ground, minimal path strokes, parcel
   fills carrying state, labels. Rendered in SwiftUI (`Canvas` or `Path`) from
   the same GeoJSON, normalised to the view bounds.

   This is not decoration. It is the answer to the consequence accepted above:

   - **It needs no tiles, so it works with no signal.** A field with no
     coverage is the case the cache exists for, and Apple Maps cannot be
     relied on there. The schematic layer has nothing to fetch.
   - **Every colour is ours**, so it stays legible in direct sun where a
     satellite basemap washes out — see `DESIGN.md`, "Who this is for".
   - **Rural Bulgarian imagery quality stops mattering** in this mode.

   The visual spec is the `Локации` artboard in the design canvas, and it is
   binding rather than indicative — the values below are taken from it:

   ```
   ground            #6E6A52
   path (major)      #8C8770, 10px
   path (minor)      #7E7A63, 5–6px
   parcel, sown      fill #3E8E4F @ 0.55, stroke #2C6E3A 2.5px
   parcel, fallow    fill #9A9560 @ 0.55, stroke #6F6B3E 2.5px dashed 7/5
   label             #FFFFFF, 14px, weight 600
   ```

   **The toggle is one button with two states, not a menu.** Two modes only;
   a third would make it a picker and it stops being simple. Remember the
   choice per user.

   **REVERSED 2026-09-24 (owner): the PRECISE satellite map opens by
   default.** The schematic is still available, third in the cycle, but it
   is no longer what a farmer lands on. The paragraph below records what the
   first frame used to guarantee and no longer does.

   **Schematic opens by default** (owner, 2026-09-21). The map's first frame
   is therefore the one that cannot fail: no tiles to fetch, nothing to time
   out, no grey squares. A farmer opening Локации with no signal sees their
   fields. MapKit becomes the deliberate second look — for geographic
   context, which is when you actually want the imagery — rather than the
   thing you wait for and then discover is unavailable.

   It also means the app's slowest, most network-dependent screen no longer
   has a network-dependent first paint.

   Parcel fill still encodes state, so the accent-colour constraint in
   `DESIGN.md` holds in both modes: the app's accent cannot be green.
2. **Admin = `members` + `farm-profile` only.** `sso`, `scim`, `roles`,
   `api-keys`, `rbac` stay on the laptop. Nobody configures SAML on a phone.
3. **Read-caching everywhere, no offline writes.** Every screen serves
   last-known data when offline and says so. Writes still require connectivity.

   Two exceptions since, each deliberate. **Field operations ARE queued**
   (#45): `PendingOperations`, replayed with their own id as the key. And
   **exchange messaging is NOT read-cached** (#114, PARITY Gap 7): another
   farm's words stay off the disk, as the web keeps them, so offline the
   inbox and a conversation say «Няма интернет връзка.» rather than showing
   a copy. Nor is a message queued: a line of a negotiation delivered hours
   late is not the line that was written (`PendingOperations`' header).
   A PERSONAL message is, since #145 (owner, 2026-12-28): the person's own
   unsent words and the names of their conversations, encrypted
   (`MessageVault`), and nothing the other person wrote.
4. **Every English word an operator can see comes from the server.** Measured
   2026-09-22 over every user-visible string constructor in the app: the only
   non-Cyrillic literals are `Agrent`, a `·` separator, `%` and a currency-code
   fallback. There is no hard-coded English on any screen.

   The English that DOES reach the phone arrives in an error body, and today it
   arrives raw:

   ```
   Грешка от сървъра (404): {"error":{"code":"NOT_FOUND","message":"…"}}
   ```

   `readableBody` bounds the body to 300 characters but does not extract
   `.message`, so the operator gets a Bulgarian prefix followed by undecoded
   JSON. The server side is tracking 382 user-facing English messages authored
   below the i18n guards' reach; the client half of the fix is a `code` →
   Bulgarian map, and it belongs in **`Agrent/Core/UserMessage.swift`**, beside
   the mapping that is already there — not in a new module, because a second
   place to answer one question is how the next session finds the wrong one.
   `ConflictEnvelope` already decodes `{ error: { code, message } }` for 409,
   so the shape is proven; it just needs generalising. Waiting on the server's
   code list, which lands in batches.

5. **Colours come from agri-saas `design/tokens.json` (P2.8, 2026-10-06).**
   `Agrent/Design/Generated/Tokens.swift` is vendored by
   `scripts/sync-design-tokens.sh <agri-saas clone> [ref]`, which records the
   source commit and a body hash; a Guards step and `VendoredTokensTests` fail
   on any hand edit. `Palette` keeps its role API and only chooses WHICH token
   answers each role. Settings → arm: dark → dark, light → light, light +
   Increase Contrast → highContrast («Слънце»), dark + Increase Contrast →
   dark. That last row is deliberate: «Слънце» is the light palette plus a
   contrast overlay on the web, and there is no dark high-contrast arm.
   **Typography is NOT adopted:** tokens.json defines only font FAMILIES
   (`--font-display` Bricolage Grotesque, `--font-heading` Onest), with no
   sizes to map onto Dynamic Type, and bundling web fonts is not a token
   change. **Open, server-side:** agri-saas#1331 (brand text on
   `--brand-subtle`), agri-saas#1318 (focus ring). Map colours stay local,
   because they are data encodings and the web has no parcel map.

6. **Solid surfaces (P2.8, 2026-10-06).** No material carries text. The
   navigation bar is `--bg-page`, opaque once content scrolls under it and
   transparent over the page at the scroll edge (an opaque scroll edge hid
   large titles on iOS 26). The tab bar and every pinned band (`solidBar`)
   are `--bg-default` with a `--border-subtle` hairline, as the web's bottom
   bar is. Set through the UIKit appearance proxy (`SolidChrome`), one place
   for twenty `NavigationStack`s. **Not reachable on iOS 17 API:** the glass
   capsules iOS 26 draws behind bar buttons and around the floating tab bar.
   **Open:** `--brand-emphasis` (`accentDeep`) on `--bg-default` is 4.26 in
   dark, so it must not go on a bar; `Form`s in sheets still use the
   system's grouped greys (opaque, not token).

7. **The app declares the contract it was built against (#169, owner
   2026-10-07).** Every request carries `x-agrent-client-version:
   <ClientHeader.contractVersion>`, beside `X-Agrent-Client` and from the
   same `ClientHeader.stamp`. Today it is **1**, agri-saas's `x-api-version`
   (main 261463d). The server's gate (`src/middleware.ts`) reads it as an
   integer and answers 426 `client_version_unsupported` below
   `x-minimum-client-version`. An absent or unparseable header is served as
   compatible, so until #169 no floor could retire an iOS build.

   **The rule: raise it ONLY in a release that understands the newer
   contract — never on its own.** It is the app half of the app-first
   sequence in agri-saas `docs/api-compatibility.md`: the release that
   decodes the new shapes (and still the old ones, which it meets until the
   server moves) raises the number in the same change, ships, and is
   adopted; only then does the server bump its contract, and its floor
   rises after the support window as a change of its own. Raised early, the
   number claims an understanding the code lacks, and a build the server
   has moved past stays served and breaks on the new shapes. Never raised,
   a build that does understand is turned away once the floor passes 1.
   `ClientHeaderTests` pins the value so that neither happens by accident.
   It is not derived from `MARKETING_VERSION`: the app's version moves every
   release, the contract only on a break.

   What a refusal does here: the outbox stops and its banner asks for an
   update (#168), and the spray sheet keeps a record typed in the field for
   the updated app (#169; PARITY.md, Locations).

## Phase 0 — Foundations — DONE (2a8f6f1..d6d8798)

Shipped and proven on the simulator: five-tab shell, `os_log` diagnostics with
the three prohibitions enforced by SHAPE, `ResponseCache` + `LoadState`, and
the journal refactored onto it with a staleness banner. All four mutation
proofs ran; see the commits for each.

**Carried forward as gaps, neither blocking:**

- **The cache is unbounded.** No size cap, no entry limit, no TTL — only
  explicit `remove`/`removeAll`. It lives in `Library/Caches`, which iOS purges
  under storage pressure, so it cannot fill a disk. But that cuts both ways:
  the purge is the system's decision and can land right before an operator goes
  into a field. Bound it before Phase 3 puts map and parcel data in there.
- ~~**URLSession's disk cache shadowed `ResponseCache`.**~~ **CLOSED (#134).**
  `APIClient` was built from `URLSessionConfiguration.default`, whose
  `URLCache.shared` is disk-backed, so every 2xx GET agri-saas served without
  `no-store` — admin members, farm ЕГН/ЕИК/УРН, exchange threads — could land
  in `Cache.db` regardless of what `ResponseCache` chose to skip. Now OFF
  app-wide (owner, 2026-10-01): `NoURLCache`. Cost: no transparent
  `If-None-Match`, so ETagged routes answer full 200s. Not verified: what an
  old build actually left in a real device's `Cache.db` — the launch purge
  removes it either way.
- **No staleness ceiling.** Six-month-old data is served with its age shown.
  The age display is the mitigation and is probably right for a person who can
  judge — but it is a decision, not an oversight, and Phase 3 should revisit it
  for parcels.
- **A query string is never safe on iOS — on requests the app SENDS.**
  CFNetwork writes the full request URL, query included, to the unified log
  from Apple's own subsystems — the app
  cannot suppress it. Our logging is clean (verified: zero hits for JWT
  prefixes, bearer keys, body substrings, ids), but eight Apple lines carry the
  query anyway. **Bodies and the `Authorization` header are NOT logged.** So any
  future endpoint passing an id or anything personal must use a header or a
  body, never a query parameter. Bites Phase 2 filters and Phase 3 parcels.

  **Scope — read this before applying the rule.** It covers requests made
  through the networking stack. It does NOT cover the OAuth callback, which is
  also a URL carrying a secret in its query: `ASWebAuthenticationSession`
  returns it in-process, CFNetwork never sees it, and a live sign-in measured
  zero hits for it. Applied unscoped, this rule condemns the
  PKCE-over-custom-scheme design the app is built on, and would push a future
  session to replace a supported iOS pattern with something worse.
- ~~**The sign-in path has never run WITH logging attached.**~~ **CLOSED
  2026-09-21 16:48** by a real sign-out and sign-in from the owner. The auth
  path ran with logging present and the leak check over the live code exchange
  is clean — zero hits in our subsystem AND across the whole process for the
  JWT prefix, `accessToken`, `refreshToken`, `Bearer`, `code_verifier`,
  `code_challenge`, the `bg.agrent.app://` callback, the handoff cookie and
  live body substrings. (One `code=` match process-wide is UIKit's own
  `_UIViewServiceHostSessionErrorDomain Code=4`, not the OAuth code.)
  Verified by EXECUTION, not reading — which matters here because this is the
  one path where a leak would be a real compromise: the callback carries the
  auth code, the exchange body carries `code` + `code_verifier`, and its
  response carries both tokens.

  Also established: **the callback URL does NOT reach the unified log.**
  `ASWebAuthenticationSession` hands it back in-process and CFNetwork never
  sees it, so the CFNetwork query-string exposure noted ABOVE is correctly
  scoped to ordinary outbound requests and does NOT extend to the OAuth
  callback.
- `.debug` lines (request start, cache hit/miss/write) never persist to disk —
  good for privacy, but they can only be watched live, not audited with
  `log show`.

### What it built (for reference)

- **Navigation.** The app is currently `if signedIn { JournalListView }`. Needs
  a `TabView`: Journal · Calculator · Exchange · Locations · Admin (exactly 5,
  the iOS limit before "More").
- **Diagnostics.** The app has **no logging at all** — no `os_log`, no `print`,
  in any path. That cost a full day twice over: `no_handoff` surfaced as a raw
  JSON blob in a browser sheet, and a 404 surfaced as a blank screen. Both
  times the truth existed only in the OS network log. `os_log` through
  `APIClient` and `AuthClient`, subsystem `bg.agrent.app`, is foundation work.
- **`ResponseCache`.** Disk-backed, keyed by tenant + path. A `Loaded<T>` phase
  carrying `.fresh` / `.stale(Date)` so every screen can show age. Retrofitting
  this into five screens later is strictly worse than building it now.
- **Refactor `JournalStore` onto it** — proves the pattern on a screen already
  known to work, so a cache bug cannot hide behind a new feature.

## Phase 1 — Calculator

Smallest UI, no writes, no map. Proves the cache layer on a read-only surface.

**Server work first — the endpoint does not exist.** `/grain/calculator` is a
Server Component that calls the usecase directly (`force-dynamic` + a server
read *is* the data path). There is no API route. Needs
`GET /api/t/:slug/grain/calculator` returning the payload the client island
already receives — the page maps it deliberately, so mirror that mapping rather
than the usecase's 30-field row.

Client: one formatted report. `CalculatorClient.tsx` is 1,175 lines of web
layout; the native version is a fraction of that.

## Phase 2 — Exchange

First real write path beyond the journal. All endpoints exist.

`GET/POST /api/t/:slug/exchange/listings` · `/listings/[listingId]` ·
`/inquiries` · `/my-listings`

Messaging (#114, PARITY Gap 7) — nine operations, all tenant-scoped in the
URL, ids only in the PATH, cursors and `limit` (1–100) the only query:
`GET /threads` (`limit`, `cursor`) · `GET /threads/[threadId]` (`limit`,
`before`) · `POST /listings/[listingId]/thread` (open or find; 201/200) ·
`POST /threads/[threadId]/messages` (the one that honours
`Idempotency-Key`) · `POST /threads/[threadId]/read` (no body) · `POST
/threads/[threadId]/close` · `POST` and `DELETE /threads/[threadId]/block`
· `DELETE /messages/[messageId]` (retract). None is cached; every write
ships unfired.

**Measured 2026-09-21, because this line was wrong:** the unprefixed
`/api/exchange/listings` returns **404**. The routes are tenant-scoped in the
URL — but the DATA is not: `ExchangeListing` is a GLOBAL table with no
`tenantId` and no RLS, deliberately, because cross-tenant readability is the
product. The slug is for auth and context only, and `isOwn` is the sole marker
separating your rows. `ExchangeInquiry` is the opposite: RLS-protected and
private. The two must not share a UI that treats them alike.

- Listings list + detail
- ~~Create inquiry (write)~~ — REMOVED 2026-10-01 by the owner: messaging
  replaced it on a listing, so the app offers one way to contact the other
  farm. Inquiries already sent still list under «Моите заявки» (read-only).
- Messaging: the inbox as Борса's fourth section, a conversation with
  scrollback and a composer, close, block and unblock, retract, and
  «message the other party» on a listing. Decisions in PARITY.md, Gap 7.
- My listings / my interests

Cross-tenant GLOBAL tables — no tenant scoping on these routes, unlike
everything else in the app. Read `exchange.prisma`'s header before touching it.

## Phase 3 — Locations

Biggest lift, best native payoff — GPS and field use are what a phone is for.

`GET /api/t/:slug/locations` · `/locations/[id]` · `/locations/[id]/parcels` ·
`/parcels/[parcelId]`

- Location list → detail
- Parcels as `MapPolygon` overlays (MapKit)
- Parcel detail
- Read-cache matters most here: this is the screen that gets opened in a field
  with no signal.

**Locations is READ-ONLY, deliberately** (decision, 2026-09-22). Parcel
geometry is the input to subsidy and lease paperwork, and an edit made on a
phone in a field — with a fingertip, on a schematic whose squares are drawn 5×
larger than life and are not the real shape — is not an edit anyone should be
able to make by accident. The map exaggerates on purpose so it can be read in
sun; that same exaggeration makes it the wrong instrument for defining a
boundary. Recorded here as a choice so a later session does not read the
missing buttons as unfinished work and add them.

Explicitly **out** for now: cadastre import, lease register, parcel merge,
clusters, basemap tile download. Those are desk workflows.

**Updated 2026-12-03 (#712, owner): two writes, and still no boundary drawn
by hand.** The boundary import from a FILE shipped in #85 (a block's ☰
«Импорт на граници»), and since #712 it is also «Карта»'s top-right button.
That window can make a block: «Нов блок», named from the file, is
`POST /locations {name}` and then the import into it — the phone's FIRST
write that creates a block, and the only way a farm with no blocks gets one
from the phone. Both are offered only to a person who may write, never to a
mechanisator. What the decision above protects is unchanged: no boundary is
drawn, moved or edited on the phone. The geometry comes from a file made at
a desk, and the server reconciles it (PARITY.md, «Импорт на граници» from
«Карта»).

**2026-12-03 (#711, owner):** a block's map searches by cadastral number:
every block of the farm, cache first, and any parcel in Bulgaria through
agri-saas #3307. It is a READ. A national result is drawn and labelled,
never added to a block, so cadastre import stays out. PARITY.md, Blocks.

## Phase 5 — Tasks and cost input (2026-09-22)

Задачи took Админ's tab slot (owner): five slots exist before iOS
collapses the rest into "More", and Админ was spending the most valuable
one on a placeholder that said "use the web app". Shipped: task list,
task detail, status change, and cost entry on the calculator.

**2026-12-03 (#714, owner):** «Задачи» left the phone's bar for the menu,
and «Начало» (the dashboard, «Табло» on the web) is pinned first and opens
the app. The web keeps its bar; a save from the phone keeps the web's ids.
PARITY.md, «Начало» and the bar.

**2026-12-03 (#724, owner):** every chart in the app is read with a finger,
held by a ratchet; «Начало» gains the temperature curve, a news tape, a
destination for every block and the latest three МЗХ documents. PARITY.md,
«Начало»'s blocks.

**2026-12-03 (#715, owner):** «Начало»'s blocks. The news strip, «Разходи»
(this campaign's costs) and «Ново от МЗХ» are new; «В страната» and «Моите
задачи» are on; every phone is moved onto the set once. PARITY.md, «Начало»'s
blocks.

**2026-10-07 (#138):** a FIELD_OPERATION task's detail shows its parcel
lines and lets whoever may mark them do so — online, or queued with the
version seen and replayed under the optimistic lock. PARITY.md, Gap 8; the
known-unverified entry above.

### The contract is a FILE, and this repo can fetch it

    https://raw.githubusercontent.com/RodnaPamet/agri-saas/main/src/generated/openapi.json

Committed on `main`, regenerated on every contract change, with a pre-commit
hook that fails the commit if it drifts from the source modules. It is the
contract. Read it before modelling a route.

**This was not known here until 2026-09-25**, and the cost of not knowing it
is written all over this file. Every shape below was measured against a live
tenant or relayed by hand, and four of them were wrong:

| | |
|---|---|
| `ALFALFA` reported as a server defect | it was this repo's own fixture — production has five TitleCase crop values and has never sent SCREAMING_SNAKE |
| the insurance `message` field | declared, never reached the server; the feature had not worked since #53 |
| a 409 guard on an already-asked lead | the client throws `.conflict`, never `.http(409)`, so the arm could not fire |
| the idempotency list | wrong in both directions (#71) |

A relayed DTO is a copy of that file with one more chance to be mistyped, and
the peer session said so itself when it sent the link: *"I am a worse channel
than the file."* Fetch it. Then, where it is silent, say so out loud rather
than filling the gap in — the parcel-history weed catalogue is in no enum and
on no endpoint, so `WeedCatalogue` is a display table with a
render-the-binomial fallback rather than a list this client pretends to know.

### Where the spec CANNOT check us — 23 of 82 operations

The spec is the contract, and it has holes. An **empty** success schema and a
**wrong** one are indistinguishable to a client, and only one of them can be
caught by reading — so the list matters more than the count. Enumerated
server-side 2026-09-25:

| family | operations with no documented 2xx shape |
|---|---|
| Grain (13) | `GET calculator` · `GET`+`POST contracts` · `GET`, `GET {id}`, `POST`, `PATCH`, `DELETE costs` · `GET`, `GET {id}`, `POST`, `PATCH`, `DELETE yield-records` |
| Tasks (9) | `GET tasks` · `GET tasks/{id}` · `GET`+`POST tasks/{id}/comments` · `POST tasks` · `POST assign` · `POST status` · `PATCH tasks/{id}` · `DELETE tasks/{id}` |
| Journal (1) | `GET /journal` |

Everything else is fully described. The gap is three whole FAMILIES rather than
scattered operations, which says these predate the `op()` helper that made a
success schema mandatory — legacy, not oversight.

**So "measured, not contracted" still applies to exactly these.** `CostEntry`'s
seven fields cannot be checked against anything, and grain is the family that
matters most: it is the calculator's input and the only surface here handling
money. Treat every model over these routes the way this repo treated all of
them before today.

The other 59 can now be checked mechanically, and doing so found two live
latent defects in one pass — `WorkItemSummary.key`/`.severity` (#74) and
`Location.kind`/`.createdAt`. Both were fields the client declared
non-optional that the contract does not require.

### Three ways a string field goes missing, and they are NOT the same

The cross-check above only works if all three are read as signals. Getting
this wrong is what made the second defect look like an under-declared schema:

| in the spec | means | example |
|---|---|---|
| `["string","null"]` | can be PRESENT AND NULL | `FarmTaskListItem.severity` |
| plain `string`, not in `required` | can be ABSENT ENTIRELY | `LocationListItem.kind` |
| plain `string`, in `required` | can still be PRESENT AND BLANK | `ParcelHistoryOperation.doseUnit` |

The third is invisible to any schema, because a server that collapses a
nullable relation with `?? ''` at the response boundary produces `""` and
`type: string` is true of it. It is known to occur in more than one place in
this API. So a required string is not the same as a string with a value, and a
field that is displayed needs the blank folded in with the absent.

`A11y.sentence` already filters empties, so the VoiceOver path was never
exposed to any of this. Visual concatenation was, in both directions: an absent
dose unit left a trailing space, an absent location kind left a leading «·».

Two things the spec settled that nothing here had right:

* **`Idempotency-Key` is documented on six writes**, not four — journal create
  and edit, farm-task, field-operation, task status, and the new exchange
  message send, which carries an explicit `replayed: true`. And its *absence*
  is documented where absence bites: `POST /locations/:id/parcels` says "a
  replayed create draws a SECOND parcel".
* **Grain is not mentioned either way.** The note below says the server has
  since added exactly-once to both grain creates; the spec's grain routes say
  nothing about the header, and `APIClient.postReturningData` says they ignore
  it entirely. Absence of prose is weak evidence — the hook guards schema
  shape, not description completeness — so the client's caution stays and the
  question is with the peer.

### Response shapes are PER-ROUTE. There is no house style.

Everything below was measured on this tenant, not inferred:

| route | shape |
|---|---|
| `tasks` list | 11 keys — a projection, no `tenantId`, no `priority` |
| `tasks/:id` | 33 keys — relations, `_count`, `sla` |
| `tasks/:id/status`, real change | 25 keys — bare row |
| `tasks/:id/status`, REPLAY | 32 keys — relations |
| `grain/costs` envelope | `{rows, totalCount, truncated}` |
| `journal` envelope | `{rows, nextCursor}` |

Six variants. The write's two are the dangerous pair: the fatter one is
served on the REPLAY path, which only runs when the connection is bad.
Nothing decodes that response — the caller reloads instead.

**Read the ROUTE, not the model. Then read it again for the ELEMENT.**
The tasks list projection was found by running it and watching a screen
say "неочакван формат", hours after that rule had been written into
`PagedResponse` and applied to the envelope but not to the element inside
it. A lesson learned in one position does not transfer itself.

### Decimals are strings on some endpoints and numbers on others

    grain/costs        amount          → 1        NUMBER  (maps via toDto)
    exchange/listings  quantityTonnes  → "12.5"   STRING  (no DTO)

One database type, two wire types, decided per route by whether it maps
through a DTO. `WireDecimal` accepts both — not defensive vagueness, the
actual contract. Ask per endpoint; a rule derived from one is wrong on
the next.

### Money is always at the currency's scale

`1.00` arrives as `1` and the farm's net worth rendered as `12 691,8 EUR`
where the books say `12 691,80`. Both ends of this: the server drops the
trailing zero and `Num.text`'s `0...2` precision dropped it again. Money
formats at exactly 2; areas and tonnages keep `0...2`.

### A warm cache is not evidence

`imputedLandCharge.totalAmount` is nullable in production and was
modelled non-optional, so the whole calculator payload failed to decode.
`CachedResource` fell back to a 21-hour-old copy exactly as designed, and
the screen said "последно обновено преди 21 часа" — which reads as a
network problem. The calculator had been showing "няма какво да се
изчисли" against a farm with a €12,691 wheat position, and a fresh
install would have shown an error.

**The cache is correct and it is a bad oracle.** When a screen is stale,
find out WHY before believing what it shows.

### Writes: the rule is per-usecase, not global

**CORRECTED 2026-09-25, measured server-side against the route files.**
The list below was wrong in both directions, and it had been quoted from
this document into commit messages and into conversation all day.

Honouring `Idempotency-Key`: journal (plus `[id]` and `[id]/files`),
farm-tasks, `locations/[id]/operations` — the field operations — and
grain's two creates, `grain/costs` and `grain/yield-records`.

NOT honouring it: **inventory**, insurance, and `grain/contracts` — the
third grain create, which is why "grain" is never the right unit for this
answer.

**Inventory, corrected 2026-12-24 (#905)**, read in the route files: its
writes that move stock honour the header, `inventory/receipts` (a delivery;
the same key with another body is 409 `IDEMPOTENCY_KEY_REUSED`) and
`inventory/lots` with its `adjust` and `receive`. The phone sends one on the
two it uses, the delivery and `adjust` (a count).

**Exchange moved after this list was written.** `POST
/exchange/threads/[id]/messages` honours the header and returns an explicit
`replayed: true`, so the line above is no longer true of exchange as a whole.
The rest of exchange still does not.

**The messaging client (#114) sends one, and where it is minted matters.**
`MessageSendKeys` mints it on the FIRST tap of Send for a (conversation,
exact trimmed text), reuses it for every retry of that text, mints a new one
when the text changes, and drops it on any 201 — `replayed: true` included,
which the screen treats as delivered. It is passed to `ExchangeAPI
.sendMessage` explicitly; `APIClient.post`'s default would mint a fresh key
per attempt and defeat the replay. The server matches a replay on (sending
farm, key) alone, so the key is never derived from the text. Unfired, like
every messaging write.

Two errors, and the inventory one is the dangerous direction. Inventory
was listed as safe to retry and is not: a POST that times out and is sent
again writes a second item. Nothing in this client auto-retries one — the
outbox carries field operations only — so there is no live defect, but
the belief was one refactor away from becoming one.

Grain was listed as unsafe and its two creates now are safe. Re-confirmed in
source on 2026-09-25 — route reads the header, passes it to
`createCostEntry`, the usecase pre-checks `findByClientMutationId` with a
P2002 race backstop, `clientMutationId` carries a unique index — after the
generated spec turned out to say nothing about grain while being emphatic
about six other writes. The first server-side answer had come from a `grep -l
"Idempotency-Key"`, which matches a file that merely mentions the header,
including in a comment saying it is ignored; right conclusion, instrument that
could not support it.

The client's caution has now been lifted, deliberately. **The owner decided on
2026-09-25: a key per draft, re-minted whenever the draft's content changes**,
and `NewCostView` sends one.

The hazard being avoided was reuse, not the header. Send the same key after
the operator corrects the amount and the server returns the ORIGINAL row — the
edit is silently dropped and the books keep the wrong figure. Mint it fresh
every time instead and the farm's two identical diesel purchases in one day
collapse to one row. So the key is a nonce held for one sheet presentation
plus a hash of the draft's canonical encoding: a retry of the SAME figures is
deduped, a corrected figure lands as a new row, and a second sheet with
identical content still writes. Derivation and the full reasoning live in
`Agrent/API/CostIdempotencyKey.swift`, including why the value is UUID-shaped
— the server's accepted shape for that header is recorded nowhere, and every
key this app has ever sent successfully was a UUID.

There is still NO retry and no retry button: the owner chose the key without
one. A key makes a replay safe; it does not make one exist.

`ROADMAP.md` was corrected in #71 and the comment on `CostsAPI.create` was
not, so the document and the code beside the call disagreed for four days.
The comment is what a person reads while changing that function. Corrected
2026-09-25.

That failure — document corrected, comment beside the call missed — has now
happened twice (#71, then #73). So the key change swept every claim with it
rather than only the two files it touched: `CostsAPI.create`, `NewCostView`,
`CalculatorView`, `OperationModels`, `ParcelOperationSheet`, `APIClient`,
`CostEntryTests`, `OutboxTests` and this section. The `ParcelOperationSheet` one was the
dangerous direction: it read as a standing licence for the outbox to replay
that write *and no other*, resting on a claim about the cost row that had
stopped being true. `README.md`'s overclaim predates all of this and is
untouched.

`FarmRiskAPI.createLead` sends a FRESH UUID per call (`ItemCatalogue.create`
did too, until #237 removed the product create in favour of a typed name). Against a route that ignores the header that is merely
inert; against one that honoured it, a new key per attempt would defeat
the mechanism entirely, because the key IS the identity of the attempt.
A header that looks like protection and is not is worse than no header,
and these two should either carry a stable key or stop pretending.

The client never auto-retries a grain cost, and reports a TIMEOUT as
*unknown* rather than as failure — telling an operator it failed invites
the one action that makes it worse.

`setTaskStatus` is the opposite: a replay returns 200 because the server
compares STATE. The `Idempotency-Key` is not the mechanism there — a
brand-new key behaves identically — and the resolution text is part of
the compared state, so a retry that re-trims it stops being a replay.

**The parcel-line mark (#138) reads NO key, and the outbox replays it
anyway** — the second write it carries. `PATCH /field-operations/{taskId}/
parcels/{lineId}` is protected by its optimistic lock instead: the mark goes
out with `If-Match: <the version the operator saw>`, live and on every
replay; a replay of the operator's own lost success comes back 200
`alreadyApplied` (no second stock deduction, no second ДНЕВНИК row), and a
replay over anybody else's change comes back 409, which the outbox parks as a
CONFLICT for the operator — never refused, never sent over it. The app sends
no key on it (`APIClient.patchRaw`): one the route ignores would read as
protection. The `If-Match` is the bare integer; agri-saas#1255 (2026-10-02)
made the server read a strong tag the same way and refuse weak or malformed
ones with a 400, where before it silently dropped the precondition.

### Every status change is ONE-WAY

`OPEN` is entry-only; nothing returns to it. No UI may imply otherwise,
and a test plan that assumes a change can be undone is wrong before it
starts.

## Phase 4 — Admin (subset)

`GET /api/t/:slug/admin/members` · `/members/[membershipId]` ·
`/members/[membershipId]/deactivate` · `/admin/farm-profile` ·
`POST /api/t/:slug/admin/invites`

**`/admin/invites` is NOT under `/members`**, and this list said it was. An
invite is its own resource at the admin root. A phone screen built against the
shape written here would have 404'd on the one action the screen exists for,
and "invite" is the whole "someone needs access and I'm not at my desk" case.

- Members: list, invite, deactivate — on their own page since 2026-10-01
  (owner): Админ is an index of «Стопанство» → «Долна лента» → «Потребители».
- Farm profile: the БАБХ identity block — EDITABLE since 2026-10-01, ported
  from the agreed web/server plan (agri-saas#1141, #1145; the full-replace
  trap was agri-saas#1176, fixed by #1181). Saves are guarded by the
  optimistic lock (`If-Match`, agri-saas#1184): a concurrent edit is a
  conflict with a reload, no longer last-write-wins. ЕИК is read-only and
  never in the PUT body since 2026-10-07 (agri-saas#1352, P3.9: the key alone
  is a 400 `FARM_PROFILE_EIK_NOT_EDITABLE`; staff verification writes it).
  ~~Open: show a verification state beside it~~ — done 2026-10-07 from
  `FarmProfile.eikVerification` (agri-saas#1355): «Непроверен», «В процес на
  проверка», «Проверен», and a neutral DISPUTED line pointing to the Agrent
  team. See PARITY.md, "Farm profile".

**Membership has THREE statuses, not two:** `ACTIVE`, `INVITED`,
`DEACTIVATED`. A UI that models this as a boolean cannot render a pending
invite — it shows as either a member who is not one, or as nothing at all.
Both are wrong on the screen whose job is to answer "who can get in".

**READER role gets a 403 on these routes**, so the refusal needs a real screen
rather than a generic error. An operator who cannot administer the farm should
be told that, not shown "Грешка от сървъра (403)".

Nothing else from the admin panel.

## Sequencing note

Phase 1's server work is Linux-side and can run in parallel with Phase 0's
client work — different repos, different machines, no collision.
