# App Review information

Paste into App Store Connect → the version → App Review Information.

## Sign-in information

The app signs in only with **Sign in with Apple** or **Google**. There is no email-and-password form in the iPhone app.

Fill in ONE of these before submitting (owner's step):
- **Recommended:** a dedicated **Google** account for review, with no 2-step verification, that is a member of a demo farm with sample data. Put its email and password in "User name" and "Password".
- **Not** the reviewer's own Apple ID with nothing else: a new account is refused until it spends an access key (`403 ACCESS_KEY_REQUIRED`, `Auth/AccessKey.swift`), so the reviewer would stop at the key screen. If you choose this route anyway, put an unused access key in the notes. The reviewer then creates an empty farm, with no data and nothing to report or block.

What the demo account needs (social flags, a second account to report and block): [`privacy-and-review.md`](privacy-and-review.md) → "Demo account".

## Notes (English, paste as is)

Agrent is a farm-management app for farmers in Bulgaria. Its interface is in Bulgarian only.

HOW TO SIGN IN
Use the Google account above (or Sign in with Apple, see Sign-in information). The demo farm has blocks, parcels, crop-protection records, tasks and costs.

WHAT TO LOOK AT
• Дом (Home), the screen the app opens on: weather where you are, rainfall for 30 days, prices of the farm's crops.
• Карта (Map): the farm's blocks and parcels; the map-mode button cycles to the Ministry of Agriculture's orthophoto map.
• Дневник (Journal): crop-protection records; «Нов запис» records a treatment and produces the legally required diary as a PDF.
• Борса (Exchange) on the bottom bar; Задачи (Tasks) and Календари (Calendars) in the menu (top left); Агрент (the assistant, the round button at the bottom right).

LOCATION
The app asks for location "While Using". It is used to (1) show the user's position on the farm map and the parcel they are standing in, which is never sent anywhere, and (2) show the weather and rainfall on Дом (Home). For (2) the position is rounded to about 5 km (at most two decimal places) before it is sent to Apple Weather (WeatherKit) and Open-Meteo. Without permission, the weather is for the centre of the farm's blocks.

USER-GENERATED CONTENT
Channels («Канали», menu), personal messages («Съобщения») and the exchange («Борса») show content from other users. On any other person's post, message or listing, «Сигнализирай» (Report) files a notice to our moderation queue, which a person reviews within 24 hours. «Блокирай потребителя» (Block user) hides that person's posts and stops them contacting you. Blocked people are listed in Профил → «Блокирани потребители», where you can unblock them. Reports a person has sent, and whether we acted, are in Профил → «Моите сигнали». A person can delete their own channel post or reply from its menu. Moderators can remove a post, a listing, an exchange message or a farm's public page, and can suspend or close an account. Every user accepts the terms of service, which do not tolerate objectionable content or abuse, before using the app. Contact: https://app.agrent.bg/dsa-contact

ACCOUNT DELETION
Menu (top left) → «Админ» → the account row at the top (Профил) → «Изтриване на профила» → «Изтрий профила». The account is frozen at once and deleted after a 30-day grace period, during which the user can restore it. The deletion screen also tells people who used Sign in with Apple how to remove Agrent from their Apple account.

PAYMENTS
None. The app has no in-app purchases and no paid features, and shows no links to pay outside the app.

AI ASSISTANT
«Агрент» answers questions about the farm's own records and can prepare a journal entry. The user reviews every prepared entry in the normal form and saves it themselves; the assistant never writes on its own.
The AI features use Anthropic (USA). Before the first one (the assistant, «Подсказка по снимка» photo hint, reading an invoice, the field briefing on Дом), the app asks once: it names the provider and says what is sent. It offers two switches, both off: AI features, and the assistant seeing the farm's data, which works only with the first. Then «Запазване» (Save) or «Не сега» (Not now). Until the user turns on the first switch and saves, the AI features are off and the rest of the app works. «Анализ на риска» and the field briefing are built from the farm's own data, so they also wait for the second switch; until it is on, each says why and offers to turn it on. Профил → «Функции с изкуствен интелект» has the same two switches, so either can be turned off at any time. The privacy policy names the provider.

SHARING
A farm's public page and an exchange listing have a share button: Viber, WhatsApp, copy the link, or the system share sheet. The app only hands a link to the app the user chooses; it sends nothing itself. `viber` is in LSApplicationQueriesSchemes only to show the Viber option when Viber is installed.

THIRD-PARTY DATA
Weather: Apple Weather (attribution shown). Rainfall: Open-Meteo. Prices: Bulgarian Ministry of Agriculture (МЗХ / САПИ) and the European Commission. Orthophoto map: МЗХ's public INSPIRE service.

## Contact information (owner's step)
First name, last name, phone and email of the person App Review should contact.
