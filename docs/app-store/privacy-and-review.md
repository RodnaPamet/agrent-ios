# App Privacy answers and App Review readiness

P11.6 (agrent-ios #350, agri-saas #1202), written 2026-12-21 from the code:
this repo at `262bcaf` plus `PrivacyInfo.xcprivacy` as changed in the same PR,
and agri-saas `master` the same day. Every answer below cites the code that
justifies it. Where the code doesn't settle a question, the answer is listed
under **Open questions** with the evidence, and the tables below show the
recommended answer.

Companion files: [`review-notes.md`](review-notes.md) (the App Review
Information page), [`listing-bg.md`](listing-bg.md) / [`listing-en.md`](listing-en.md)
(the store listing).

---

## Open questions for the owner

The owner ruled on Q1–Q5 and Q7 on 2026-12-21, and on Q6 and Q8 on 2026-12-22 (relayed by the P11 coordinator, agri-saas #1202). Only Q9 is still open; the owner checks it on the Age Rating page.

**Build to submit: the final build, to be named.** It must carry #871 (AI consent), #872 (no Microsoft sign-in), #873 (share kit), #874, the «Дом» social blocks, the hub-trial removal and sender names in direct messages. Builds 290 and 291 are not submitted (owner, 2026-12-22). Before it is picked, `review-notes.md`, the listing and the screenshots are checked against what it contains.

| # | Question | Evidence | Recommendation |
|---|---|---|---|
| Q9 | **Age rating: is there a control to set 18+?** | The service is 18+ (OD33, 2026-12-21; `AgeConfirmation`). The age-rating questionnaire below calculates a rating from the answers, and the answers alone may come out lower than 18+. | In App Store Connect → Age Rating, **set the rating to 18+** with the "higher age rating" option, if the page offers one. If it doesn't, keep the calculated rating and let the in-app declaration enforce 18+. Check this on the page. |
| Q10 | **Landowners' phone numbers and addresses** (2026-12-26). | «Собственици» in «Аренда» is a page of our website that Агрент can now open inside the app. It takes a landowner's address and phone number, both optional. Apple counts "data collected via web traffic" and asks for the specific type when a field asks for that type. | **Declared: Phone Number and Physical Address**, linked, not tracking, App Functionality. Declaring more is the safe direction, as the owner ruled for location (2026-11-26) and finances (2026-12-21). |
| Q11 | **Permission to show other people's data** (Guideline 5.2.2, 2026-12-26). | App Review may ask for proof that we may show ZarnoBorsa's prices, the Ministry's orthophoto map and the news publishers' headlines and summaries. | **Have ZarnoBorsa's and the Ministry's in writing before submitting.** Without the Ministry's, turn `agro.orthophoto` off for **everyone** and take the map out of the listing and the notes. Off for the review account alone would hide from App Review something users have (2.3.1). |

### Decided (owner, 2026-12-21 and 2026-12-22)

| # | Ruling | Effect |
|---|---|---|
| Q1 | **Third-party AI: ask once, before the first AI use.** | agri-saas is building the server contract: a per-person consent record, a field on `/api/auth/me`, a POST that records consent, and a coded `403 AI_CONSENT_REQUIRED` on every AI route. The iOS screen (#852) names the provider, says what is sent, and offers Agree / Not now. AI stays off until the person agrees, and the rest of the app works without it. Profile («Профил») gets a control to withdraw consent. **Built**: the server in agri-saas #3728, the app in #871. **Since 2026-12-22 (owner): two switches**, «Функции с ИИ» and «Асистентът да вижда данните на стопанството», both off until turned on, each shown with what it allows and changeable in Профил; text version 2026-12-22, so everyone is asked again. Server agri-saas #3789, app #894. |
| Q2 | **Billing is not configured in production.** `STRIPE_SECRET_KEY` is absent (measured), so every farm resolves to ENTERPRISE. | No paid plans and no 3.1.3(b) risk. `review-notes.md` "no paid features" stands. |
| Q3 | **Declare Financial Info → Other Financial Info:** linked, not tracking, App Functionality. | Farm costs, stored supplier invoices and insured sums. Added to `PrivacyInfo.xcprivacy` and `PrivacyManifestTests`. |
| Q4 | ~~Don't declare the push token as a Device ID.~~ **Changed by the owner, 2026-12-28: Device ID is declared** (the alert address, and the internet address of a signed-in device). | In the manifest and in the table below. |
| Q5 | ~~Messages, Борса and personal alike, stay Other User Content.~~ **Changed by the owner, 2026-12-28: messages between people are declared as Emails or Text Messages.** Apple's own text asks for it: «You offer in-app private messaging between users that are not SMS text messages. Declare emails or text messages on your label.» | In the manifest and in the table below. |
| Q11 | **Supplier offers are advertising** (owner, 2026-12-28): suppliers pay for them or will. | Third-Party Advertising is a purpose of Other User Content, because a question to Агрент can choose the offer under its answer. The age rating answers Advertising with Yes. Tracking stays No. |
| Q6 | **Support URL: `https://app.agrent.bg/dsa-contact`** (2026-12-22). `/support` redirects to the login page; `/dsa-contact` answers 200 without signing in and shows the contact address. | The owner enters it in App Store Connect. `listing-bg.md` already gives it. The address it shows is a personal mailbox; a role address (support@ / privacy@) is worth considering before launch. |
| Q8 | **Reports are handled within 24 hours** (2026-12-22). The owner moderates alone, from the web moderation queue. | `review-notes.md` → USER-GENERATED CONTENT says so. |
| Q7 | **`social.person-blocks`, `social.channels`, `social.direct-messages` and `social.public-profile` are on for everyone in production** (measured). | Blocking is available wherever user content is shown. On Q8: the owner moderates alone, and the review notes may give "within 24 hours" as the target. |

The evidence for each ruling, as written before the rulings:

| # | Question | Evidence | Recommendation |
|---|---|---|---|
| Q1 | **Third-party AI: does the app need an explicit consent before data goes to the AI provider?** | Guideline **5.1.2(i)** (Nov 2025) requires the app to say when personal data is shared with third-party AI and to get explicit permission first. Production does not run its own model. `deploy/env.prod.example` says the default Ollama endpoint "this VM does not run", so completions go to an external API (`AI_BACKEND=claude` / `ANTHROPIC_API_KEY`, or an OpenAI-compatible `AI_BASE_URL`). Four features send farm data or photos to it: «Агрент» (`AssistantAPI`), «Подсказка по снимка» (`PhotoHintAPI`, photo stripped of metadata first), the invoice reader (`InvoiceScan`) and the risk analysis. The iOS app has no disclosure or consent screen for this. The live `/privacy` page names Sentry and Open-Meteo but says nothing about AI processing. | **Add a one-time consent before the first AI use, and name the provider in `/privacy`.** This is the most likely rejection on this list. Filed as #852. |
| Q2 | **Is SaaS billing live in production?** (`STRIPE_SECRET_KEY` set) | agri-saas CLAUDE.md "Billing & entitlements": in SaaS mode, plans FREE/TRIAL/PRO/ENTERPRISE limit features, and a past-due farm loses some. iOS shows those refusals as plain statements with no link (`UserMessage.swift` `planLimitReached`, `PAST_DUE_RESTRICTED`), which **3.1.1** allows. But if paid plans unlock features that the iOS app then uses, **3.1.3(b) Multiplatform Services** expects the same items to be offered as in-app purchases too. | If billing is **off**: no change. `review-notes.md` already says "no paid features". If billing is **on**: say so before submitting. The review notes would then need to explain that the plan is a business subscription the farm buys on the web, and that is a rejection risk. |
| Q3 | **Declare Financial Info → Other Financial Info?** | The app sends farm costs (`CreateCostEntry`, `/grain/costs/batch`), supplier invoices it reads and **stores** (`InvoiceScan`: "the stored invoice's id on every line"), and the insured sum for insurance requests (`InsuranceRequestForm`). For a sole-trader farmer, the farm's finances are the person's own. Apple: "Other Financial Info: such as salary, income, assets, debts, or any other financial information." | **Declare it:** linked, not tracking, App Functionality. It is the safe direction, as the owner ruled for location on 2026-11-26. The manifest does NOT have it yet. If the owner agrees, add `NSPrivacyCollectedDataTypeOtherFinancialInfo` to `PrivacyInfo.xcprivacy` and to `PrivacyManifestTests` in the same PR as the App Store Connect change. |
| Q4 | **Declare Identifiers → Device ID for the push token?** | `PushAPI.Registration` sends the APNs device token to `push-subscriptions`, where it is stored in `PushSubscription` with the `userId`. Apple's definition ("the device's advertising identifier, or other device-level ID") does not name push tokens, and practice varies. | **Don't declare it.** An APNs token is issued per app and per device for delivery only, and can't identify the device to anyone else. If the owner prefers the safe direction, add Device ID (linked, App Functionality) to App Store Connect and the manifest together. |
| Q5 | **Personal messages: Other User Content or Emails or Text Messages?** | The owner ruled on 2026-10-20 (#350) that **Борса messages** stay Other User Content. Personal messages (`DirectMessagesAPI`, `/api/social/conversations`) arrived after that ruling. | **Keep the 2026-10-20 ruling for both.** Re-ask only if the owner wants personal messages declared on their own. |
| Q7 | **Safety flags in production.** | Blocking is behind `social.person-blocks` (`SafetyAPI.blockFlag`; the server routes 404 while it's off). Channels, personal messages and the public farm page are behind `social.channels`, `social.direct-messages` and `social.public-profile`. Reporting is never gated. Guideline **1.2** asks for blocking wherever user content is visible. | **Turn `social.person-blocks` on for everyone at the moment any social flag is on for anyone.** At minimum, turn it on for the review account before submitting. |

Issues filed for the code changes App Review needs: see **Gaps that need
code** at the end.

---

## 1. App Privacy answers (App Store Connect → App Privacy)

### First question

**"Do you or your third-party partners collect data from this app?" → Yes.**

**"Do you or your third-party partners use data for tracking purposes?" → No.**

The code shows no tracking:
- no `AdSupport`, `ASIdentifierManager`, `AppTrackingTransparency` or `identifierForVendor` anywhere in `Agrent/`;
- no `NSUserTrackingUsageDescription` in `project.yml`;
- `NSPrivacyTracking` is false and `NSPrivacyTrackingDomains` is empty;
- the app's only third-party SDK is Sentry (`project.yml` `packages:`), and it sends nothing about the user (see Diagnostics below);
- no ad or analytics SDK. Usage analytics go to the app's own server.

### Data types to declare

Paste these. For every row the answers are **Used for tracking: No**, and **Purpose: App Functionality** unless the row says otherwise.

| Category → Data type | Collected | Linked to user | Purposes | Where in the code |
|---|---|---|---|---|
| Contact Info → **Name** *(new)* | Yes | Yes | App Functionality | The name a person publishes for «Канали» and messages: `ChannelsAPI.setDisplayName` → `PUT /api/social/profile`. Also the name Google sign-in gives the server (`User.name`, stored encrypted). |
| Contact Info → **Email Address** | Yes | Yes | App Functionality | Sign in with Apple `requestedScopes = [.email]` (`AuthClient.swift`). Google sign-in gives the server the account's address. A mechanisator invitation sends the invitee's address (`MechanisatorInviteAPI`). |
| Contact Info → **Phone Number** *(new)* | Yes | Yes | App Functionality | The app never asks for the user's own number. The register of landowners, a page of our website shown inside the app (`FarmWebPage`), has an optional phone for a landowner (Q10). A supplier company's `contactPhone` is typed by the platform operator only. The referral form with a phone is web-only. |
| Contact Info → **Physical Address** *(new)* | Yes | Yes | App Functionality | A landowner's optional address on the same page (Q10), and the farm's registered business address (`FarmProfileText.address`), which the legally required spray diary (БАБХ) carries. |
| User Content → **Emails or Text Messages** *(new)* | Yes | Yes | App Functionality | Personal messages (`DirectMessagesAPI`) and the conversations about a Борса listing (owner, 2026-12-28, Q5). |
| User Content → **Photos or Videos** | Yes | Yes | App Functionality | Account picture (`AccountPicture`), farm logo (`FarmLogo`), photo on a map marker (`FarmMarkersAPI`), photo on a channel post (`ChannelsAPI.postMedia`), scanned documents (`DocumentsAPI`), invoices (`InvoiceScan`). Three things send a photo that the server **does not keep**: «Подсказка по снимка» (`PhotoHintAPI`), recognising a photo attached in the conversation with Агрент (`FileKindAPI`, #927), and reading a delivery note (`DeliveryNoteAPI`, #931). A photo is drawn again from its pixels first, so the place it was taken stays on the phone (`AttachedFile.photo`). |
| User Content → **Audio Data** | Yes | Yes | App Functionality | Voice notes on channel posts (`Channels/VoiceNote.swift`, `ChannelsAPI.postMedia`), sent only when the person posts one. Since 2026-12-25 also **dictation to Агрент** (`Assistant/Voice/VoiceAPI.transcribe`, #943): a recording of up to a minute, which our server sends to Google Speech-to-Text in the EU and does not keep (agri-saas `usecases/voice-transcription.ts`, "Nothing is kept"). Behind the `assistant.voice` flag, the farm's own switch and the person's own agreement. Agrent's spoken answers are read by the phone's own voice (`AnswerSpeaker`) and send nothing. |
| User Content → **Other User Content** | Yes | Yes | App Functionality, **Product Personalization** (channels suggested from the farm's crops and region, what the assistant remembers) and **Third-Party Advertising** (Q11) | Farm records (journal, treatments, tasks, costs, parcels, crop seasons, drawn landscape features, map markers), the farm profile, the public farm page (`FarmBrandAPI`), channel posts and replies, Борса listings, reports filed (`SafetyAPI.report`), conversations with the assistant and what it remembers (`AssistantMemoryAPI`), PDFs, tables and boundary files the person attaches (`AttachedFile`, `TablesAPI`), stock (`Inventory/`), insurance and supplier enquiries (`CreateLead`, `PromotionsAPI.sendLead`). |
| User Content → Gameplay Content / Customer Support | **No** | — | — | No games, and no support form in the app. |
| Identifiers → **User ID** | Yes | Yes | App Functionality | The account id in the session and on every record. |
| Identifiers → **Device ID** *(new)* | Yes | Yes | App Functionality | The APNs token (`PushAPI.register`), kept with the account, and the internet address of each signed-in device, which the server keeps for «Моите устройства» (owner, 2026-12-28, Q4). Sentry runs with `sendDefaultPii = false`. |
| Location → **Precise Location** | Yes | **No** | App Functionality | The weather on «Дом» and on its own page. `WeatherPlace.rounded` cuts the position to a 0.05° grid (about 5 km, at most two decimals) **on the phone**, then sends it to Apple Weather and Open-Meteo directly, with no account attached. Strictly this is *Coarse* (fewer than three decimals), but the owner chose to declare it as Precise on 2026-11-26 ("declaring more than is sent is the safe direction"). The weather opened from a block's map is for the middle of the map, rounded the same way (`WeatherPoint.mapCentre`), because right after «Моето местоположение» that is where the person is. The orthophoto map asks our server for the part of the map on the screen, as any map does. The precise position is never sent as such: the map dot, the parcel you're standing in and the treatment place tick are all worked out on the device, and `PrivacyManifestTests.testTheDeviceLocationNeverLeavesThePhone` holds the readers to the map files. |
| Location → Coarse Location | No | — | — | Covered by the Precise answer above. Don't declare both. |
| Usage Data → **Product Interaction** | Yes | Yes | **Analytics** | `UsageEvents` → `POST /api/t/{slug}/usage-events`. Event names come from a closed list, with no record ids and no typed text. The server stores them as `UsageEvent` with `userId` (agri-saas `telemetry.prisma`) and keeps them 90 days. Sent only while the server's `usage.events` flag is on. |
| Usage Data → Advertising Data / Other Usage Data | No | — | — | — |
| Diagnostics → **Crash Data** | Yes | **No** | App Functionality | Sentry (`CrashReporting.swift`). Only builds that carry the DSN send it (TestFlight and App Store builds). |
| Diagnostics → **Performance Data** | Yes | **No** | App Functionality | Sentry: app hangs of 2 seconds or more, app start, a 2% sample of slow screens. |
| Diagnostics → **Other Diagnostic Data** | Yes | **No** | App Functionality | Sentry's MetricKit reports, device model and iOS version. No user, IP address, device name, screenshot, view hierarchy, request URL or tap breadcrumb (`CrashReporting.scrub`, pinned by `PrivacyManifestTests`). |
| Financial Info → **Other Financial Info** *(new)* | Yes | Yes | App Functionality | Farm costs (`CreateCostEntry`, `/grain/costs/batch`), supplier invoices read and stored (`InvoiceScan`), and the insured sum on an insurance request (`InsuranceRequestForm`). Owner, 2026-12-21 (Q3). |
| Financial Info → Payment Info / Credit Info | No | — | — | No payments in the app. |
| Purchases → Purchase History | No | — | — | No in-app purchases. A Борса listing is an offer between farmers, not a purchase made in the app. |
| Health & Fitness, Sensitive Info, Contacts, Browsing History | No | — | — | No HealthKit and no Contacts framework. Referrals share a link through the system share sheet, and the app never reads the address book. |
| Search History | No | — | — | Channel and Борса searches go to the server for one request and are not stored (agri-saas `api/social/channel-search` writes nothing). |
| Other Data | No | — | — | — |

Notes on borderline items:

- **Machines.** For a GPS tracker on a machine (`MachinesAPI.NewTracker`), the user sends the tracker's IMEI and a label. The positions come to the server from the tracker vendor, not from this app. Apple's label covers data the app collects, so tracker positions are not declared. The privacy notice already covers them (`RAW_POSITION_RETENTION_DAYS`).
- **The land's coordinates.** The weather for a chosen землище or block sends that place's coordinates to Apple Weather and Open-Meteo; a parcel's rainfall and weather history send the parcel's to Open-Meteo. It is where the farm's land is, not where the person is, so it isn't Location. The privacy policy names the parcel and the blocks' centre; the chosen place is still to be added there (agri-saas).
- **Our website inside the app** (`Web/FarmWebPage`, #924). Rent, contracts, silos and some other pages open our own site, signed in as the person. What is typed there is the same kind of farm record, declared under Other User Content, except a landowner's phone and address, which have their own rows (Q10).
- **Viber referrals.** The app builds a link and hands it to the share sheet. Nothing about who it was sent to comes back.
- **Google Drive copy** («Копие в Google Drive», `GoogleDriveConnect`). The server stores the Google access keys, encrypted. That's an integration credential, not a data type.

### Manifest (`Agrent/Resources/PrivacyInfo.xcprivacy`)

Checked 2026-12-21, and again on 2026-12-26 against everything merged since (two new types, Phone Number and Physical Address, Q10; no new required-reason API):

| Check | Result |
|---|---|
| File exists, in the app target | Yes (`Agrent/Resources/`, under `sources: - path: Agrent`) |
| `NSPrivacyTracking` | `false` ✔ |
| `NSPrivacyTrackingDomains` | empty ✔ |
| Collected data types match the table above | **Name was missing.** Added in #854, and `PrivacyManifestTests` now expects it with a positive control on `ChannelsAPI.setDisplayName`. **Other Financial Info** added on 2026-12-21 (Q3), with a positive control on `InvoiceScan`. The other entries match. |
| Required reason: UserDefaults | Declared `CA92.1` ✔. The app uses `@AppStorage` and `UserDefaults.standard` (21 files), standard suite only, with no app group. |
| Required reason: File timestamp | Declared `C617.1` ✔. `ResponseCache` and `OrthoTileCache` read `.contentModificationDateKey` of their own files under Caches (`OrthoTileCache` was missing from the comment; it is now listed). |
| Required reason: System boot time | Not used. No `systemUptime` or `mach_absolute_time` in `Agrent/`. `ContinuousClock` in `RateLimit` is a Swift standard-library clock, not one of the listed APIs. Sentry ships its own manifest for its own use. |
| Required reason: Disk space | Not used. `.fileSizeKey` is a file's size, not free space on the volume. |
| Required reason: Active keyboards | Not used. |
| Third-party SDK manifests | Sentry 9.32.0 ships `PrivacyInfo.xcprivacy` inside its xcframework. Xcode merges it into the privacy report. |

**App Store Connect needs four additions:** **Contact Info → Name**, **Contact Info → Phone Number**, **Contact Info → Physical Address** and **Financial Info → Other Financial Info**, each linked, not tracking, App Functionality. Do it before submitting for review. TestFlight doesn't check the labels.

---

## 2. App Review readiness

### Guideline 1.2: user-generated content

| Requirement | iOS feature | Status |
|---|---|---|
| Report offensive content | «Сигнализирай» (`Safety/ReportSheet`, `POST /api/social/reports`, never behind a flag). On a channel post (the post's menu in `ChannelsView` and `ChannelThreadView`), a personal message (`DirectConversationView`), a Борса message (`Exchange/ConversationView`) and a Борса listing (`ListingDetailView` toolbar). | ✔ on posts, messages, listings and **the public farm page** (`PublicFarmView` toolbar → «Сигнализирай страницата», a `PROFILE` notice named by the farm's handle; #853). The server keeps a copy of the published page with the notice, and a moderator can take the page down (agri-saas `trust-safety.ts`, `moderation.ts`). |
| Block abusive users | «Блокирай потребителя» on a channel post, in a personal conversation and in a Борса conversation. «Блокирани потребители» in Профил to unblock. The server hides a blocked person's posts in the feed and refuses contact (`person-blocks.ts`, `channels.ts`). | ✔. `social.person-blocks` is on for everyone in production (Q7, measured 2026-12-21). |
| Filter objectionable material | No automatic filter (Q8). What exists: a moderation queue a person works through (web), removing a post, a listing, an exchange message or a farm's page, slow mode in a channel, suspending or closing an account, and blocking. A personal message can't be removed; the remedy there is the account. **There is no channel ban:** the app can show one (`banned` in `ChannelsAPI`), but nothing on the server sets it until agri-saas #3785, which comes after launch. Don't claim it. | Explain this in the review notes (text below). If App Review insists on an automatic filter, that's a server change, not this app. |
| Published contact information | `https://app.agrent.bg/dsa-contact` (public, shows the address). | ✔ once it is the Support URL (Q6), and in the app: Профил → «Контакт» (`PolicyLinks`, #853). |
| Terms the user agrees to | `TermsAcceptanceView` (`/api/auth/terms`, the user must accept). | ✔. Check that `/terms` says objectionable content and abusive users aren't tolerated. App Review looks for that sentence. |

Paste into the review notes (added to `review-notes.md` in this PR):

> USER-GENERATED CONTENT
> Channels («Канали», menu), personal messages («Съобщения») and the exchange («Борса») show content from other users. On another person's post, message or listing, «Сигнализирай» (Report) files a notice that a person reviews within 24 hours. «Блокирай потребителя» (Block user) hides that person's posts and stops them contacting you; Профил → «Блокирани потребители» unblocks. Профил → «Моите сигнали» shows your reports and whether we acted. You can delete your own post from its menu. Moderators can remove a post, a listing, an exchange message or a farm's public page, and can suspend or close an account. Every user accepts the terms of service, which do not tolerate objectionable content or abuse, before using the app. Contact: https://app.agrent.bg/dsa-contact

("Within 24 hours" is the target. The owner moderates alone (Q8, 2026-12-21).)

### Guideline 5.1.1(v): account deletion

✔ **The path exists:** Меню (top left) → «Админ» → the account row (Профил) → «Изтрий профила». `ProfileView` → `DeleteAccountView` → `AuthClient` → `AccountDeletionAPI`. It's available for every role, mechanisators included («Админ» is in every menu, `AppMenu.swift`), and on the no-farm screens through Профил in the corner (`FarmGate.OutsideAFarm`). The account is frozen at once, can be restored for 30 days, and is then deleted (`DELETION_GRACE_DAYS`). App Review accepts a grace period when the app says so, and `DeleteAccountView` does. `review-notes.md` already documents it.

**Sign in with Apple, on deletion: the server ends the link (agri-saas #3881).** After the person confirms the deletion, the app shows Apple's sheet once more and sends the one-use authorization code with the request; the server exchanges it and calls Apple's `/auth/revoke`. If the person closes the sheet, or Apple fails, the account is deleted all the same and the app says how to remove Agrent by hand: «Настройки» → their name → «Вход с Apple» → Agrent (`AccountDeletionText.appleByHand`), the route Apple's TN3194 gives. **Before submitting, check that production is set up for it:** the server says so in `GET /api/account/deletion` (`canEndInApp`). Without Apple's key there, the app shows no second sheet and only the instructions.

### Guideline 4.8: Sign in with Apple

✔ Sign in with Apple is offered next to Google (`AppleSignIn.swift`, `AuthClient`). It asks for the email scope only, so the user can hide the address with Apple's private relay (`User.isPrivateRelay` on the server). The button uses the system style and is labelled in Bulgarian (`developmentLanguage: bg`, agrent-ios #201). «Вход с Microsoft» was removed from the app (owner, 2026-12-21), because production's Entra app admits a single directory (agri-saas #2140).

### Guideline 3.1.1: payments

✔ No in-app purchase, no StoreKit, and no link or button to pay outside the app. The only payment wording is the server's refusal text, shown with no destination (agri-saas CLAUDE.md "Billing", #1490). External links lead to government services: the Registry Agency portal (`ParcelOwners.registerPortal`, a paid state service, not app content) and ЕПОРД (`EpordWebView`). Neither sells anything from the app. Billing is not configured in production (`STRIPE_SECRET_KEY` absent, Q2), so there are no paid plans.

### Guideline 5.1.2(i): third-party AI

✔ **Met** (Q1, #852): agri-saas #3728 is in production (2ed96a86, 2026-12-21), the app's side is #871 (first in TestFlight build 290.1), and the final build carries it.

- **Asked once, before the first AI use, with two switches (owner, 2026-12-22; text version 2026-12-22, so everyone is asked again).** The question names the provider (Anthropic, in the USA) and says what is sent. It says the provider may not train on the data and that consent can be withdrawn in Профил, and it links the privacy policy.
  - Switch one turns on the AI features with what the person sends them.
  - Switch two lets the assistant also send the farm's records, the conversation so far and the notes it remembered. It can be turned on only while switch one is on.
  - Both start off. «Запазване» is disabled until switch one is on; «Не сега» sends nothing.
  - With switch two off, the server keeps the farm's data out of the assistant's requests.
  - Two features are built from the farm's own data, so they wait for switch two: «Анализ на риска» (the parcel's crop, area, readings, yields and recent work) and the field briefing on «Дом» (built by the server from the farm's crops, areas and satellite readings). With switch two off, each explains why it is empty and offers to turn the switch on.
- **Where it is asked:**
  - The assistant, «Анализ на риска» and a past conversation show the question in place of the feature.
  - «Подсказка по снимка» does the same.
  - The invoice reader asks before the scanner opens.
  - A file attached to the conversation is behind the assistant's own question.
  - On «Дом», the field briefing block offers «Включване» instead of the briefing: the first question while switch one is off, switch two while only that one is.
- **The text is version 2026-12-26.** It now also names an attached file, delivery notes and the stock (#944), so everyone is asked again.
- **Dictation is a separate question, about a different company.** Before the first recording the app names Google, says the recording is processed in the European Union and that Agrent keeps neither it nor the farm's names sent with it (`VoiceText`, version 2026-12-24). It is taken back in Профил → «Диктуване с глас». The server refuses a recording without it.
- **The server is the gate.** Every AI route answers `403 AI_CONSENT_REQUIRED` until the person agrees. An older build with no screen sends nothing, and this build shows the question when it meets that answer.
- **Withdrawal.** Профил → «Функции с изкуствен интелект» shows the same two switches, each changeable at any time. Turning switch one off withdraws both, and the server never refuses that. Switch two can be turned off alone.

### Guideline 5.1.1(i): privacy policy

- Privacy Policy URL: **`https://app.agrent.bg/privacy`** (public, 200 on 2026-12-21).
- In the app: linked from `DeleteAccountView` and the supplier enquiry sheet, and the terms screen links to the terms. Профил now lists «Политика за поверителност», «Общи условия» and «Контакт» (`PolicyLinks`, #853).
- What the policy must cover for this label: it already covers Sentry, Open-Meteo, Apple Weather, «Покани земеделец» requests, tracker positions, usage events and Google Drive. It does not name Viber or WhatsApp and does not need to: the app hands them only text and a link. The AI processing paragraph (agri-saas #3728) is live and names Anthropic (United States), checked 2026-12-22 (Q1). It also covers attached files, delivery notes and dictation (Google, in the EU), checked 2026-12-26.

### Age rating questionnaire

App Store Connect → the app → App Information → Age Rating. The answers, from the code:

| Question | Answer | Why |
|---|---|---|
| Parental Controls | No | — |
| Age Assurance | No | There is an 18+ **declaration** (`AgeConfirmation`, OD33), not verification. |
| Unrestricted Web Access | No | The in-app web views open fixed pages: the farm's public page (`InAppBrowser`), ЕПОРД (`EpordWebView`) and our own site's farm pages (`FarmWebPage`), which stay on Agrent's address and never show the subscription (`FarmWebAddress.step`). Other links open in Safari. |
| User-Generated Content | **Yes** | Channels, Борса listings, the public farm page. |
| Messaging and Chat | **Yes** | Personal and Борса messages, channel replies. |
| Advertising | **Yes** | Supplier offers («Промоции», and one offer marked «Промоция» under an answer of Агрент) are paid for by suppliers, or will be (owner, 2026-12-28, Q11). There is no ad network. |
| Profanity or Crude Humor | None | — |
| Horror/Fear Themes | None | — |
| Alcohol, Tobacco, or Drug Use or References | None | Plant-protection products are agrochemicals, not drugs. Answer **Infrequent** only if Apple's help text counts them. |
| Medical or Treatment Information | None | — |
| Health or Wellness Topics | No | — |
| Sexual Content or Nudity / Graphic Sexual Content | None | — |
| Cartoon, Realistic or Graphic Violence; Guns or Other Weapons | None | — |
| Simulated Gambling; Contests; Gambling; Loot Boxes | None / No | The lunar calendar («Лунен календар») is folklore, not gambling. |
| Made for Kids | No | — |

Then set the rating to **18+** (Q9).

### URLs

| Field | Value |
|---|---|
| Privacy Policy URL | `https://app.agrent.bg/privacy` |
| Support URL | `https://app.agrent.bg/dsa-contact` (Q6; `/support` requires sign-in) |
| Marketing URL (optional) | `https://app.agrent.bg` |
| Terms (if asked, or as a custom EULA) | `https://app.agrent.bg/terms` |

### Demo account for App Review (owner's step, not done here)

The owner creates it. Nothing here writes to production. A reviewer who signs
in with their own Apple ID **cannot get in**: a new account with no access key
or farm invitation is refused everywhere (`403 ACCESS_KEY_REQUIRED`,
`Auth/AccessKey.swift`). `review-notes.md` offered that route as option B and
now says so.

What to create:

1. **A Google account just for review** (no 2-step verification). Apple can't use a passkey or an SMS code. Sign it in once on the web, accept the terms, and declare 18+.
2. **A demo farm** with synthetic data: a few blocks and parcels, crop-protection records, tasks, costs, some stock. The account is its **OWNER** (so «Админ» and account deletion are visible). Don't turn on the farm's second factor (`FarmSecondFactor`) for it.
3. **Flags on for that account:** `social.channels`, `social.direct-messages`, `social.person-blocks`, `social.public-profile`, `usage.events` as production has it, and the AI features you want reviewed (`ai.photo-hint`, `assistant.voice` …). Both of those are on for the owner only (2026-12-26). What is off for the review account must not be promised in the listing, and the notes say that dictation is turned on farm by farm. Reporting needs no flag.
4. **Something to report and block:** a second synthetic account that has posted in a channel the demo account belongs to, has sent it a personal message and has a Борса listing. Otherwise the reviewer can't find «Сигнализирай» or «Блокирай».
5. A published name for the demo account (Профил), so its posts show a name.
6. Put the Google address and password in App Review Information → Sign-in. Don't put them in this public repo.

Account deletion: the reviewer may delete the demo account. Restore it within
the 30 days (`DELETE /api/account/deletion` from the deletion-pending screen),
or keep a second one ready.

---

## Gaps that need code (filed as issues)

| Issue | Guideline | What |
|---|---|---|
| #852 | 5.1.2(i) | Disclose the third-party AI provider and get explicit consent before the assistant, photo hint, invoice reader or risk analysis send data to it. The privacy notice needs a matching paragraph (agri-saas). | **Built**: agri-saas #3728 and #871.
| #853 | 1.2, 5.1.1(i) | «Сигнализирай» on the public farm page (`PROFILE` notice), and links to the privacy policy and the contact page in Профил. | **Built** in #857.

Not code, but needed before submitting: Q6, Q8, Q9 and the demo account.
