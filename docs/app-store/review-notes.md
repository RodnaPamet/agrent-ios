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
Use the Google account above (or Sign in with Apple, see Sign-in information). The demo farm has blocks, parcels, crop-protection records, tasks and costs.

WHAT TO LOOK AT
• Дом (Home), the screen the app opens on: weather where you are, rainfall for 30 days, prices of the farm's crops.
• Карта (Map): the farm's blocks and parcels; the map-mode button cycles to the Ministry of Agriculture's orthophoto map.
• Дневник (Journal): crop-protection records; «Нов запис» records a treatment and produces the legally required diary as a PDF.
• Борса (Exchange) on the bottom bar; Задачи (Tasks) and Календари (Calendars) in the menu (top left); Агрент (the assistant, the round button at the bottom right).

LOCATION
Asked "While Using", for (1) the user's position on the farm map, never sent anywhere, and (2) the weather and rainfall on Дом. For (2) the position is rounded to about 5 km before it is sent to Apple Weather (WeatherKit) and Open-Meteo. Without permission, the weather is for the centre of the farm's blocks.

USER-GENERATED CONTENT
Channels («Канали», menu), personal messages («Съобщения») and the exchange («Борса») show content from other users. On any other person's post, message or listing, «Сигнализирай» (Report) files a notice to our moderation queue, which a person reviews within 24 hours. «Блокирай потребителя» (Block user) hides that person's posts and stops them contacting you. Blocked people are listed in Профил → «Блокирани потребители», where you can unblock them. Reports a person has sent, and whether we acted, are in Профил → «Моите сигнали». A person can delete their own channel post or reply from its menu. Moderators can remove a post, a listing, an exchange message or a farm's public page, and can suspend or close an account. Every user accepts the terms of service, which do not tolerate objectionable content or abuse, before using the app. Contact: https://app.agrent.bg/dsa-contact

ACCOUNT DELETION
Menu (top left) → «Админ» → the account row (Профил) → «Изтриване на профила» → «Изтрий профила». The account is frozen at once and deleted after 30 days, during which the user can restore it. The deletion screen also tells people who used Sign in with Apple how to remove Agrent from their Apple account.

PAYMENTS
None. The app has no in-app purchases and no paid features, and shows no links to pay outside the app.

AI ASSISTANT
«Агрент» answers questions about the farm's own records and can prepare a journal entry, which the user reviews and saves; it never writes on its own.
AI features use Anthropic (USA). Before the first one, the app asks once, names the provider and says what is sent. It offers two switches, both off: AI features, and the assistant seeing the farm's data. Until the first is on, AI is off and the rest of the app works. Both can be changed in Профил → «Функции с изкуствен интелект». The privacy policy names the provider.

SHARING
A farm's public page and an exchange listing can be shared through Viber, WhatsApp, a copied link or the system share sheet. The app only hands over a link.

THIRD-PARTY DATA
Weather: Apple Weather (attribution shown). Rainfall: Open-Meteo. Prices: Bulgarian Ministry of Agriculture and the European Commission. Orthophoto map: the Ministry's public INSPIRE service.

<!-- /notes -->

## Contact information (owner's step)
First name, last name, phone and email of the person App Review should contact.
