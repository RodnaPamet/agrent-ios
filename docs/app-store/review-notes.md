# App Review information

Paste into App Store Connect → the version → App Review Information.

## Sign-in information

The app signs in only with **Sign in with Apple** or **Google**. There is no email-and-password form in the iPhone app.

Fill in ONE of these before submitting (owner's step):
- **Recommended:** a dedicated **Google** account for review, with no 2-step verification, that is a member of a demo farm with sample data. Put its email and password in "User name" and "Password".
- **Not** the reviewer's own Apple ID with nothing else: a new account is refused until it spends an access key (`403 ACCESS_KEY_REQUIRED`, `Auth/AccessKey.swift`), so the reviewer would stop at the key screen. If you choose this route anyway, put an unused access key in the notes. The reviewer then creates an empty farm, with no data and nothing to report or block.

What the demo account needs (social flags, a second account to report and block): [`privacy-and-review.md`](privacy-and-review.md) → "Demo account".

## Notes (English, paste as is)

The field takes 4000 bytes, and a Cyrillic letter is two. A test keeps this section under that (`SafetyTests`).

<!-- notes -->

Agrent is a farm-management app for farmers in Bulgaria. Its interface is in Bulgarian only.

HOW TO SIGN IN
Use the Google account above. A new account (your own Apple ID) stops at an access-key screen. The demo farm has blocks, parcels, crop-protection records, tasks and costs.

WHAT TO LOOK AT
• Дом (Home), the screen the app opens on: news, weather, prices of the farm's crops. «Времето» opens the weather page: rain by hour and by day.
• Карта (Map): under «Блокове» open a block; its map-mode button cycles to the Ministry of Agriculture's orthophoto map.
• Дневник (Journal): crop-protection records; «Нов запис» records a treatment and produces the legally required diary as a PDF.
• Борса (Exchange), Задачи (Tasks), Склад (Stock) and Календари (Calendars): bottom bar or menu (top left). Агрент, the assistant: the round button at the bottom right.
Агрент can also open some pages of our own website in the app (rent, contracts, silos).

LOCATION
Asked "While Using", for (1) the user's position on the farm map, never sent anywhere, and (2) the weather, for which it is rounded to about 5 km before it goes to Apple Weather and Open-Meteo. Without permission, the weather is for the farm's blocks.

MICROPHONE
For voice notes in channels, and for speaking a question to the assistant. Dictation is being turned on farm by farm; where it is off the assistant has no microphone. Before the first dictation the app asks separately and names Google, which turns speech into text in the EU. We keep no dictation; a voice note stays with its post.

USER-GENERATED CONTENT
Channels («Канали», menu), personal messages («Съобщения») and the exchange («Борса») show content from other users. On another person's post, message or listing, «Сигнализирай» (Report) files a notice that a person reviews within 24 hours. «Блокирай потребителя» (Block user) hides that person's posts and stops them contacting you; Профил → «Блокирани потребители» unblocks. Профил → «Моите сигнали» shows your reports and whether we acted. You can delete your own post from its menu. Moderators can remove a post, a listing, an exchange message or a farm's public page, and can suspend or close an account. Every user accepts the terms of service, which do not tolerate objectionable content or abuse, before using the app. Contact: https://app.agrent.bg/dsa-contact

ACCOUNT DELETION
Menu (top left) → «Админ» → the account row (Профил) → «Изтрий профила». The account is frozen at once and deleted after 30 days; until then the user can restore it. The screen also says how to remove Agrent from an Apple account.

PAYMENTS
None: no in-app purchases, no paid features, no links to pay elsewhere.

AI ASSISTANT
«Агрент» answers questions about the farm, opens screens and fills in forms (a journal entry, a task, a cost), also from an attached photo or file. The user checks and saves each one.
AI features use Anthropic (USA). Before the first one, the app asks once, names the provider and says what is sent, with two switches, both off: AI features, and the assistant seeing the farm's data. The rest of the app works without AI. The switches are in Профил → «Функции с изкуствен интелект». The privacy policy names both providers.

SHARING
A farm's public page or a listing can be shared by Viber, WhatsApp, a copied link or the share sheet. Only text and a link are handed over.

THIRD-PARTY DATA
Weather: Apple Weather (attribution shown), Open-Meteo. Prices: ZarnoBorsa, the Bulgarian Ministry of Agriculture, the European Commission, the World Bank. News: headlines linked to their publishers. Orthophoto map: the Ministry's public INSPIRE service.

<!-- /notes -->

## Contact information (owner's step)
First name, last name, phone and email of the person App Review should contact.
