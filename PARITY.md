# Parity with the web app

What each iOS screen does **not** yet do that its web counterpart does.

Written 2026-09-22 by reading both codebases. It answers the owner's
"make sure all current pages function as in the web app" with a checklist
instead of an impression.

## Scope — what "all pages" means

The web app has **70** tenant-scoped pages. This app is not going to have
70 screens, and the owner narrowed it explicitly: **calculator, exchange,
locations, and the admin panel**. Journal came along because auth needed
something real to render against. `ROADMAP.md` carries the same list.

So "all pages" here means the screens *we* have scoped. Anything outside
that list is not a gap; it is out of scope, and this document does not
enumerate it.

## How to read this

Two different questions get confused, so they are separate columns:

| | meaning |
|---|---|
| **Design applied** | palette, type scale and state treatments are on the screen, verified on device at DEFAULT text size |
| **Design complete** | also survives `DESIGN.md`'s own acceptance test — outdoors, arm's length, Dynamic Type at accessibility3 |
| **Functional parity** | does what the web page does |

**UPDATED 2026-09-22, later the same day.** The AX3 failures are fixed
and gaps 1, 2, 4, 5 and 6 are closed. What remains is gap 3 and Phase 4
admin. Each section below carries its own status; this header no longer
speaks for all of them.

**UPDATED 2026-09-30.** Gap 3 was closed by #30 on 2026-09-22 and this
document was never told; it says so now. Gap 7, exchange messaging, is
new and closed the same day it was opened.

The original line read: *"every screen is applied and none is complete"*.
That was true when written and is kept because the reason it was written
still holds — a screen's polished appearance at default text size is not
the acceptance test, and treating it as one is how the AX3 failures
survived a design pass.

A note on provenance, because it affects how much this document is worth:
`DESIGN.md` was authored by me, so auditing against it is not an
independent check. The device findings below are the peer's, made on
hardware I cannot see.

Every claim here was read out of source. Nothing below was observed
running, which is exactly the limit this document has and the device does
not.

---

## «Тема» (owner, 2026-10-29)

- **Light or dark, in Админ:** «Тема», with «Автоматично» (the phone's own, the default), «Светла» and «Тъмна». It's applied at the app's root, so every screen and sheet follows it. It's stored on the device, kept across sign-out, and open to every role, so it sits above the part of Админ a reader is refused. «Слънце» stays what the phone's Increase Contrast switches on.

## The app switcher (2026-12-21)

While somebody is signed in, the app's picture in the switcher is the page
colour and the leaf (`AppSwitcherCover`): a window put up when the app goes to the
background and taken off on the return, over sheets too. Never on `inactive`,
so Face ID, a passkey and permission alerts are not covered. The web has no
equivalent.

**Unverified on a phone:** that the switcher shows the cover and not the
screen, that nothing of it remains after a return, and a return in the middle
of the photo picker, the document scanner and a passkey.

## Adding a passkey asks who is adding it (owner, 2026-12-23)

- **What is asked is the server's:** `addProof` on `GET /account/passkeys`. `PASSWORD` opens a password field in the page before anything is sent. `SIGN_IN_AGAIN` (an account without a password, signed in more than ten minutes ago) replaces «Добави passkey» with a sentence: sign out and in again. `NONE`, no field or an unknown word goes straight on, as before.
- **The password** is in the first request's body only. The page empties it on «Продължи», «Отказ» and on leaving; the store passes it through and keeps nothing.
- **Refusals:** `CURRENT_PASSWORD_REQUIRED`, `CURRENT_PASSWORD_INCORRECT` and a 429 keep the field open with their sentence; `RECENT_SIGN_IN_REQUIRED` leads to the sentence above. The server catalogue's words.
- **Order:** the server's flag `auth.passkey-person-check` is turned on after this build is out. Until then a build that sends no password still adds a passkey; after it, an older one says «Passkey не беше добавен. Опитайте отново.».
- **Unverified:** written without Xcode, so not compiled or run by its author: CI is the first build. On a phone: the field's focus, iOS offering the saved password, and the passkey sheet over the page.

## Server contract agri-saas #3818 (2026-12-22)

- **Queued work waits** on `ENTRA_GROUP_REQUIRED` and `AGE_CONFIRMATION_REQUIRED`, which were already in `OutboxStore.sessionStateCodes`: either gate can lift, so neither marks the work refused.
- **Said in Bulgarian:**
  - `ROLE_PERMISSION_WITHHELD`, the web's words. `params.permission` isn't said: its wire name means nothing to a farmer.
  - `TERMINAL_EXPORT_TOO_MANY_PARCELS`, with `max` and `count`.
  - Already present: `WRITE_FORBIDDEN_FOR_ROLE` (the phone's role-naming sentence, not the web's generic one), `TASK_EDIT_NOT_PERMITTED`, `TREATMENT_EDIT_NOT_PERMITTED` / `TREATMENT_DELETE_NOT_PERMITTED`, `CHAT_MEDIA_QUOTA_EXCEEDED` (the code beats the 413's «Файлът е твърде голям.») and `SERVER_BUSY`.
- **A 503 with `Retry-After`** (`SERVER_BUSY`: nothing stored): `IdempotentRetry` waits the server's value instead of 1 s and 3 s, up to 30 s; longer is said.
  - The uploads themselves (photo, voice, document) are not retried automatically. The person sends again, and hears `SERVER_BUSY`'s sentence.
- **The assistant's endings:** `ASSISTANT_FARM_NOT_VERIFIED` is a refusal, in the web's words. `ASSISTANT_BUDGET_IN_USE` and `ASSISTANT_PAUSED` were already there.
- **`mayEdit` / `mayDelete` on `GET /journal/{id}`:** the phone doesn't read that route. The entry's screen uses the list's row, which doesn't carry them, and its «Изтрий» stays on the folded treatment's `mayDelete`.
- **Push registration** that fails for no signal or a 5xx is tried again after 30 s and after 2 minutes, in the same session only. The server now drops a phone's row when its old session ends. Изход cancels a waiting pass.

## Calculator

Web `grain/calculator` (1705 lines) · iOS `Calculator/CalculatorView.swift`

Both clients consume the **same payload** — `src/lib/grain/calculator-payload.ts`
in agri-saas, served to the app by `GET /api/t/:slug/grain/calculator`.
That makes parity here measurable exactly: which payload fields does each
side render?

### Divergence — «Всички» or one crop, from a dropdown (owner, 2026-10-24)

**The web** shows the farm's net worth on top, then ONE crop at a time
picked from a strip of crops, plus a margin-per-decare comparison card.

**The phone**, as the owner asked, has a stateful dropdown at the top:
**«Всички»**, then every crop. It's remembered per farm on this phone, and
falls back to «Всички» when the remembered crop is no longer grown. With
one crop the dropdown isn't shown.
- **«Всички»:** the whole-farm block, then every crop listed as before, then
  «Разходи» and «Извън изчислението».
  - The farm block is the net worth (the server's totals per currency), the
    area, and value, cost and margin per дка (`FarmFigures`).
  - Each figure is weighted by the area it is per: value and margin by the
    yield-covered area, cost by the land, as the server divides them (#1606).
  - It is never mixed across currencies: one line per currency.
  - It says which crops it leaves out, once when every figure leaves out the
    same ones.
- **One crop:** its figures (the dropdown names it), then the farm's
  «Разходи», which carry no crop to split them by.
- **Crop names** in the list are gold, not the header grey.

The farm figures per дка are the phone's own arithmetic over the payload's
rows. The server doesn't publish them, so the web has nothing to compare
them against.

### Phone only — the price curve slides back (#1017)

«Тенденции» rests on the chosen period and slides back over four more. Before
the first price of the source that leads stand the older sources' prices, paler
and named; the website draws the one source.

### Phone only — the weather's curves slide back a week (#1015)

The hourly temperature, rain, wind and pressure slide a week into the past and
ten days (wind and pressure 48 hours) ahead, and return to now five seconds after
they are let go. The website's weather is by the day.

### Matched — crop and growth stage first (agri-saas #4123)

«Култура», and under it «Фенофаза» with the crop's own stages («Братене (BBCH
21–29)») or one's own words, at the top of a new entry on both. The list comes
with the farm's crops. The web chooses the crop there only; the phone keeps the
crop on the map step too, where a list that did not load is read again. The
assistant asks for both, with answers to tap.

### Matched — the hours for insecticides in a ЕПОРД notice (agri-saas #4120)

Said in the preview when part of the time is between 10:00 and sunset. The
spraying hours themselves, and the question what the farm's sprayer does, are on
the website only: the app has no spraying hours.

### Matched — expected subsidies are income (agri-saas #4088)

They are in the net worth, the income and the margin per decare, of a crop and
of the farm, and the farm's total says how much they are and that they are not
paid yet. With no yield entered the income is the subsidies alone, and says so;
the margin waits for the yield.

### Differs — the calculator's words for a decare (agri-saas #4082)

«Очакван приход / дка» (was «Стойност / дка») and «Марж / дка» carry their
currency. A crop's expected yield is entered on its own row here, as on the
website (#4085); one for a single planting only in «Планиране» there. A crop with no
yield, no grain and no cost shows no «Нетна стойност» rather than «0,00».

### Matched — a margin the cost can't be subtracted from (agri-saas #2259, #2272)

A crop's «Марж / дка» is not shown when its cost can't be subtracted from
its value:
- the cost rate was refused (costs in two currencies, the lease currency
  unrecorded, no parcel with the crop);
- or the costs are all in ONE currency that isn't the price's. The cost rate
  still shows in its own currency.

The farm block's margin leaves such a crop out and names it. A server from
#2272 on sends the reason as `marginRefusalCode`. With an older one the phone
works out the same reason from the cost refusal and the two currencies, so
build 18.1 already hid the two-currency margin. The farm fold on the web
(`farm-per-area.ts`) makes the same checks.

**One divergence in where the reason is said.** The web says it once, on the
margin line, for all six codes. The phone says the value side's reason above
the figures, as before, in a sentence that names the margin too. So its
margin line adds the web's sentence only for the four other codes, and never
says the same thing twice.

### Section titles are gold, on every screen (owner 2026-10-29)

- Every section title («Разходи», «Култури» and the rest, through `SectionHeader` and `Section(titled:)`) is the gold, no longer off-white. The owner chose every screen over Калкулатор alone. Footers stay muted.
- «Слънце» uses the deeper brand gold for them. The accent on a form's ground there measures 4.48, under AA, so they use `--brand-emphasis`, as the avatar's fill does.
- The cost names under «Разходи» are rows, not titles, and stay white. The first pass (#460) put the gold on them by mistake.
- Headings a screen draws itself are gold too (owner 2026-10-31: «no titles should be white / similar color as the text below»). These are the cards on a parcel's «История» («Риск», «Задачи», «Коментари», «РЕКОЛТИ», «ДЕЙНОСТИ», «ПЛЕВЕЛИ»), «Коментари», «Парцели» and the field operation on a task, «Корекции» on a treatment, and the headings of the index explainer. They go through `SectionTitle`, and `ListChromeTests` fails on a header trait written anywhere else.
- Still white, as before: the navigation bar's title, a full-screen page's own title (suspended, deletion pending, second factor, farm wizard, treatment saved), the parcel's name over «История», and row names. Labels above a value («Описание», «Бележки», a fact's name) stay muted, as a field's label does.

### «Нов разход» is EUR only (owner 2026-10-26)

- **No «Валута» field.** Every cost is saved in EUR, and the form says «Валута: EUR» as Борса's «Нова обява» does. The free-text field it replaces stored whatever was typed. On the owner's farm, 3 costs typed as «EURO» and one test cost in BGN made the calculator refuse its totals as "in more than one currency" (read-only, owner's OK, 2026-10-26).
- **Old records are the server's** (owner, 2026-10-26: count them as EUR in the sums, leva at the fixed 1,95583, an unrecorded currency as EUR, with no stored record rewritten). The owner tells agri-saas directly. Until then the calculator's sentences stay, because the stored rows still say «EURO» and «BGN».

### «Нов разход»: «Култура» or «Общи» first (#245, owner 2026-10-09)

«Общи», the farm's overheads, was «Режийни» until the owner renamed it the
same day.

The owner's design: choose crop or overhead first. The crop side becomes
per-decare lines (rent, seed, fuel, ПРЗ, fertilisers) with the farm's last
values as defaults. Overheads are yearly, salaries can be people × salary, and
everything spreads over the WHOLE farm. The web is to work the same way
(agri-saas).

**iOS now — the «Общи» half** (`OverheadSheet`, `OverheadFields`):
- **The lines.** Заплати (a total, or «По хора»: people × yearly salary, with
  the total editable), Кредитни разходи, Амортизация and Друго. Each is sent as
  its own cost with `allocationBasis: HOLDING`, «Цялото стопанство» on the web.
- **Defaults.** Lines are prefilled from the farm's last values (agri-saas
  #1523, `GET /grain/costs/defaults`), with the date each was entered. A line
  with no history stays empty, never zero.
- **Amortisation** is offered from the machine register (`GET /costs/machinery`,
  documented #1506). Its caveats are said: «not computed» is not zero, machines
  without a useful life understate the total, and a truncated register is
  partial.
- **Saving.** The whole sheet as one write (`POST /grain/costs/batch`, agri-saas
  #1604, #260): every line lands or none does, under the sheet's one key. A lost
  answer locks the sheet; a refusal, or a request that never left the phone
  (#265), leaves it editable.

**iOS now — the «Култура» half** (`CropSheet`, `CropFields`, #245):
- **The crop.** Chosen from the calculator's crops with land
  (`occupiedAreaHa`, agri-saas #1606); one with none is not offered, and a farm
  with no crop on its land is told so and pointed at «Общи».
- **The lines.** Рента, Семена, Горива — one rate each; Препарати, Торове and
  Услуги — named rows, as many as wanted («total or manually added rows»). All
  per decare. **Услуги** was not in the owner's list; it kept the place it had
  in the one-line form, so a harvest contract still has a home, and the owner
  confirmed keeping it (2026-10-10).
- **Sent as** `allocationBasis: CROP` with `commodityCanonical`, `amountPerDca`
  as typed, and `amount` = rate × the crop's decares to the cent (agri-saas
  #1583); no land link, no season (the server takes the one containing the
  date). The same batch as «Общи», bounded at 25 lines.
- **Defaults** from the crop's last sheet (`GET /grain/costs/defaults?commodity=`,
  agri-saas #1611), row for row. Leva converted at 1.95583 and said so; a line
  entered as a total keeps its name and is left unfilled; another currency is
  left unfilled and said; `UNKNOWN_COMMODITY` is said beside the crop.
- **Supplier and notes are gone** from the crop side: a per-decare plan figure
  has no supplier, and a row's name is its description.

**Unverified:** no crop or overhead sheet has been saved from the app. The web
has neither sheet yet.

### Gap 1 — refusal text renders in English

`CalculatorModels.swift` decodes `netWorthUnavailableReason` but **not**
`netWorthUnavailableCode` or `netWorthUnavailableParams`. The payload's own
comments say what each is for:

- `netWorthUnavailableReason` — *"English, authored by the usecase — the
  FALLBACK for an unknown code"*
- `netWorthUnavailableCode` — *"Machine-readable reason, translated by the
  consumer when recognised"*

So the app shows the English fallback on a Bulgarian screen, every time net
worth cannot be computed — which is a normal state, not an edge case. The
web translates it (`CalculatorClient.tsx:497-499`) via the shared helper
`explainRefusal(code, params, fallbackEnglish, translate)` in
`src/lib/grain/uncertainty.ts`:

```
if (isKnownRefusalCode(code)) return translate(`refusal.${code}`, params ?? {});
return fallbackEnglish;
```

Four codes are known and already have Bulgarian strings in
`messages/bg.json` under `refusal`:

```
NO_MARKET_PRICE
MIXED_COST_CURRENCY
RENT_CURRENCY_UNRECORDED
COST_PRICE_CURRENCY_MISMATCH
```

**CLOSED 2026-09-22.** `netWorthUnavailableCode` and `…Params` are
decoded, `RefusalText` applies `explainRefusal`'s rule, and the fallback
is kept.

Two things found on the way that the original entry did not anticipate:

1. **Three of the four strings INTERPOLATE.** This app had written its
   own four sentences under a comment claiming they came from the web.
   They had not, and they lost `{commodity}` and both currency codes —
   so they were not merely differently worded, they were missing
   information. The comment was the worse half: asserting a provenance
   converts a reader's check into a skip. Corrected in place, strings
   replaced verbatim.
2. **`{commodity}` is a canonical SLUG, and the web renders it raw** —
   "Няма налична пазарна цена за **wheat**", a Bulgarian sentence with
   an English slug in it. The app deliberately DIVERGES: the wording is
   the web's, the substitution is not. `{commodity}` goes through
   `CommodityName.canonical`.

---

### Invoices into expenses: «Сканирай фактура» and «Към разходи» (owner, 2026-10-31, #482)

**Owner's rulings:**
- Both «Нов разход» (a camera button) and «Документи» (a document's swipe «Към разходи»).
- "Fill the form, you tap «Запиши»": nothing is stored before the tap.
- One expense per invoice line, each pointing at the invoice.

**How it works:**
- `POST /grain/costs/invoice-scan` (agri-saas, backend 1) reads the scan, or a document by `documentId`, into lines in the batch's own shape. It saves nothing.
- «От фактура» shows them for checking. Each line is a TOTAL, on one crop (`CROP`, no rate, no place) or «Общи (за цялото стопанство)» (`HOLDING`, as the «Общи» sheet books). The crop sheet's per-дка rates don't fit an invoice's totals.
- Lev is already euros at 1,95583, the original in the line's note. At most 25 lines, and a warning says how many there were.
- **Warnings come as a code and numbers** (`INVOICE_LINES_TRUNCATED` found/proposed, `INVOICE_LINES_UNREADABLE`, `INVOICE_LINE_FOREIGN_CURRENCY`, `INVOICE_LINE_AMOUNT_UNREADABLE` count). The server sends no prose there, so the phone words them.
- **The six error codes** are copied word for word from the server catalogue. `INVOICE_NOT_RECOGNISED` (retake the photo) and `INVOICE_NO_USABLE_LINES` (read, nothing to record; type it) stay different sentences.
- A lost answer on «Запиши» is not resent from the review, the cost rule since 2026-09-25.
- A spent AI budget is `AI_BUDGET_EXCEEDED`, coded with its plan, limit and used. Its sentence on the phone is now the server catalogue's own, «Месечният бюджет на стопанството за ИИ е изчерпан…», so the phone and the web say one thing.

### «Разходи»: swipe to delete an expense (owner, 2026-10-31, #481)

- **Same as tasks and treatments.** Swipe gives «Изтрий», then «Сигурни ли сте, че искате да изтриете разхода?», then a 5-second «Отмени» bar (20 s under VoiceOver or Switch Control) before `DELETE /grain/costs/{id}` is sent.
- **Who:** anyone who may write, the route's own rule; the list carries no per-row flag.
- **After it lands,** the calculator reads again, because an expense is a term in every figure above it. A 404 counts as already gone.
- **The web** gets the same from backend 1.

### The assistant, lower right on every screen (owner, 2026-10-31, #483)

Ported in shape from inflect-compliance's assistant: a launcher in the app shell and a sheet over the page. Server and web are agri-saas #2578 (backend 2).

**Owner's rulings:**
- It answers from the farm's data and knows the screen. Asked to do something, it prepares it, and the usual form opens filled for the person to tap «Запиши». Nothing is stored before that.
- The button sits lower right, as on the web.
- Everyone gets it, scoped to their role.

**Phase 1 (answers only):**
- `POST /assistant/stream` takes `{question, pageContext}`, single-turn. `pageContext.route` is the bar tab's web page TEMPLATE with its brackets (`/t/[tenantSlug]/journal`), checked against agri-saas #2591's generated set, so no farm slug and no id ride in it. «Документи» has no web page yet, so it sends no context. Nothing typed is ever sent as context.
- **Events:** `thinking`, `tool_call`, `tool_result`, `answer`, `refusal`, `halt`, `done`. Unknown types are ignored. There is no `error` event, so a stream that just ends is said to be an interruption. `halt` keeps the answer and says it is incomplete.
- **Every refusal is a code:** 404 off (agri-saas #2599; the first draft said 204, also read as off), `ASSISTANT_QUESTION_INVALID` / `ASSISTANT_CONTEXT_INVALID` before the stream, a spent budget as the shared `AI_BUDGET_EXCEEDED` (mid-stream it is the halt `ASSISTANT_SPEND_CEILING`, because the answer so far is real), and `refusal` / `halt` events carrying `code` and the server's localised `message` (agri-saas #2595's ten).
  - The phone shows the server's own `message` when it is Bulgarian; otherwise its copy of the server catalogue's sentence for the code, word for word, since the phone shows no English (owner, 2026-10-13).
  - The phone branches on the code, not the words. A halt keeps the answer above it; a refusal (an egress block included) removes it.
- **The button** shows while `assistant.enabled` is on in `/auth/me`, which is re-read on each return to the foreground. Every bottom bar (`solidBar(hairline: .top)`) reports its height to its stack (`BottomChrome`), so the button sits above the «Отмени» bars. «Нов запис», «Нов разход» and «Ново мероприятие» are in the navigation bar since 2026-11-06. The sheet opens at half height.
- **Phase 2, a prepared entry** (agri-saas #2636): `answer.proposal` is `{kind, draft}`.
  - `treatment` carries the human-readable fields of `POST /journal/treatments`; `activity` those of `/journal/activities`. Never an id, a unit or parcels.
  - Under the answer, «Отвори в «Нов запис»» closes the sheet and opens the usual «Нов запис» filled, for a person who may write. They check it, pick the parcels and the unit, and send it as any record (owner, 2026-10-31). The assistant never posts.
  - **An expense, `kind: "cost"`** (owner, 2026-11-20: «the assistant should also be able to add expenses»). The draft is `POST /grain/costs`' category, amount (a total), day, supplier, note and crop (canonical), never an id or a currency. «Отвори разхода» opens the invoice review («Разход») over the conversation with that one line filled; the person checks it and taps «Запиши», which books it through the ordinary batch in euros, on the named crop if the farm grows it, otherwise over the whole farm. A future day starts as today, and a category this build does not know must be picked before «Запиши».
  - A kind the phone has no form for is text only. A draft date ahead of today becomes today.
- **The answer is ONE `answer` event,** never a token stream: the server scans it for credentials before a byte leaves (`ASSISTANT_EGRESS_BLOCKED`). `tool_call` / `tool_result` are tolerated but not yet sent; the first server (#2599) reads no farm data until its tool loop lands.
- **Promotions come in their own field too** (#508, agri-saas #2665/#2747), `answer.promotions`, built by the server from the reviewed catalogue and never by the model: each is its own block under the advice, «Промоция от <company>» (DSA Art 26, the advertiser's name verbatim), product, details, «до …», and for a ПРЗ the Art 66 safety wording in full, as its own line. The wording is decoded strictly: never defaulted to empty, and a promotion whose wording does not read is dropped, not shown without it. One VoiceOver element starting «Промоция», never merged with the answer. Not a proposal: nothing opens a form from it.
- **Links come in their own field,** `answer.links: [{route, label}]`, checked by the server against its page table. They are never Markdown in the text, and a stray Markdown link is shown as its words. A link to a bar tab closes the sheet and opens that tab. A link to a record (`/locations/{id}`, `/farm-tasks/{id}`, with the real id, which the server sends only for a record the turn read) opens the way a notification's link does. A menu-only page is not offered yet.
- **«Какво помни асистентът» in Профил** (#507, owner 2026-11-01: "a profile, plus the conversation; yes, see and delete; per person, across farms; while the account exists"). Server: agri-saas #2686, `/api/account/assistant-memory` (list, forget one, forget all, correct one).
  - A tap corrects a point in the person's own words, ≤ 280 characters; the server never rewrites a corrected point (rule 6 of the design adopted from ai-memory).
  - A swipe hides the point at once and sends the forget after five seconds of «Отмени», as an expense's «Изтрий» does, but without the question first: one remembered sentence is not a register record. Leaving the screen sends it at once.
  - A forgotten point is deleted for good, and nothing is kept to recognise it, so saying it again may make it remembered again (owner ruling 2026-12-22, agri-saas #3811, merged as 088bf70c; this replaced rule 5's "not learned again"; the web's `account.assistantMemory.*` are unchanged by it). The note under the list says so.
  - «Изтрий всичко» asks first. It is offered with an empty list too: it deletes every row the person has, including earlier versions of a corrected point that the list never shows. The row shows only while `assistant.enabled` is on. The list is read live, never cached on disk.
  - **«Минали разговори»** (#521, agri-saas #2711, web #2715): every past exchange, from every farm, newest first, labelled by the person's own first question («(разговор без въпрос)» when there was none), its day and its number of turns. A swipe forgets one with the same five seconds of «Отмени»; «Изтрий всички разговори» asks first and says the remembered points stay, as «Изтрий всичко запомнено» says the conversations stay. Nothing opens on a tap: the server serves the list, not an exchange's turns.
  - **A tap opens a past conversation** (#525, agri-saas #2722) in the assistant's own sheet: its turns oldest first, and the next question continues it (`conversationId`). The oldest turns may be left out («По-ранните реплики от този разговор не са показани.»); a turn the server could not read says so, and never shows an envelope; an answer whose question was left out stands under «(по-ранен въпрос)».
  - The row in Профил needs `assistant.memory` too: both halves answer 404 while it is off ("one screen, one switch").

### «Промоции»: supplier offers, and «Поискай оферта» (#528, owner 2026-11-02)

The web's `/offers` page («Промоции» there too, the owner's choice of word), in «Меню», for everyone on the farm but a mechanisator, always shown: nothing is published yet, and the empty state says so rather than looking like a failed load. Server: agri-saas #2725 (backend 1).

- **The list** (`GET /offers`, `{offers}`, weak ETag, cached per user and farm): supplier, title, plain text, the supplier's picture, «Валидна до …» (the campaign's last day, inclusive, read as a day in the farm's zone), the kind (the curated five; any other reads «Друго»), «Научете повече» in Safari's view.
- **The picture** is fetched only from app.agrent.bg's own route (`/api/promotions/{id}/image`): any other `mediaUrl` is not fetched, so the person's bearer never leaves the server. The server strips a supplied `mediaUrl` on write.
- **«Поискай оферта»**, for someone who may write (owner kept it so; a Читател sees but doesn't ask): a message (1..2000) and an EXPLICIT consent tick naming the supplier, unticked on every opening, with the privacy notice beside it. Once asked, the card says «Заявката е изпратена». Asked already elsewhere counts as asked; a card no longer running (withdrawn, not yet started, ended) says «Тази оферта не е активна в момента. …» and the list is read again.
- **Outward-facing:** the request reaches a third party, so it is never sent from development, CI or the screenshots; the owner sends the first real one. No usage event (backend 1: the real number is the server's rows).
- No ПРЗ withholding here (owner: that is the assistant's only, for now).

### «Промоции» console in Админ (#529, owner 2026-11-02)

The superuser's catalogue, kept from the phone: on the platform farm only, to its owner or admins (the prices' gate). Server: agri-saas #2727 (spec #2749).

- **Adding:** «От листовка» (camera, Photos or a PDF): the server reads it and proposes offers, the price exactly as printed, and says how many it could not read; each is opened as a DRAFT for the owner to check and save. Or «Нова промоция», the form. Nothing reaches a farm until it is published, a separate act (`PUT`).
- **The form:** supplier (from the list, or a new one by name, matched as the server matches names), title, text, kind, link, valid from/to as DAYS (`YYYY-MM-DD`, `validTo` inclusive: the server makes the farm's day, once), the ПРЗ registration number, and a picture.
- **The ПРЗ number** travels only when the owner changed it: omitted keeps the classification, null clears it, so a title fix can never declassify a pesticide.
- **Taking down:** an offer nobody has asked about can be deleted; one with enquiries can only be taken down («Свали»), since a farm's enquiry is its record of having asked.
- **«Доставчици»:** the suppliers, corrected here; a new one comes with its first promotion; two with one name are refused.
- **«Кой е питал»** (agri-saas #2760), in an offer's editor: each enquiry's farm, person («Изтрит профил» after an erasure), day, state and message in full, selectable to pass to the supplier. Read live, never cached. A null message is a FAULT (the farm's key could not be opened), said as one in warning colour with "do not forward", never shown as blank; an envelope that arrives anyway is the same.
- Every write reaches every farm, so none is made from development, CI or screenshots.

## Exchange

Web `exchange` (683) + `exchange/my-listings` (367) + `exchange/my-interests`
(192) + `exchange/threads` (121) + `exchange/threads/[threadId]` (321) · iOS
`Exchange/ExchangeView.swift` (601) + `ListingDetailView.swift` (209) +
`NewListingView.swift` (269) + `ExchangeInboxView.swift` (141) +
`ConversationView.swift` (417) + `MessagingStores.swift` (576) +
`ExchangeMessaging.swift` (370). Line counts re-read 2026-09-30; the old
header's (1159/394/213 and 254/137) had drifted.

**Structurally ahead of the web, and right.** The web's four sections are
four sections here — Обяви / Моите обяви / Моите заявки / Съобщения — which
is the correct mobile shape, not a shortfall. Four do not fit a phone's
segmented control (measured: they ask for 464pt where an iPhone 17 has
370), so on a phone they are a scrolling row of chips, the parcel map's
precedent; see `ExchangeSectionPicker`.

### Matched — tap an oblast on the map to filter the board (#417, owner 2026-10-24)

The owner asked for the exchange map to be "clickable to filter like the web
one". **The web** (`ExchangeMap.tsx`) toggles an oblast in its region filter on
a click, paints the chosen ones emerald, and narrows the listings to them.

**iOS:**
- **Tapping an oblast toggles it,** and several can be on at once. The tap is
  hit-tested against the bundled geometry, using the drawing's own transform
  run backwards.
- **Chosen oblasti are drawn in green.** The server answers
  `GET /exchange/listings?region=BG-15,…`, the spec's CSV of ISO codes, sorted
  so the same choice is the same request.
- **The filter carries to the list.** Above both, «Област: Плевен» /
  «Области: …» says so, with «Изчисти». It also counts for «Изчисти
  филтрите».
- **An empty result keeps the map,** so the oblast that was tapped on can be
  tapped off.
- **The map's accessibility elements carry the same toggle as an action.**
  VoiceOver, Switch Control and Voice Control («Плевен») can filter, and the
  selected trait says which oblasti are on. An oblast chosen with nothing left
  in it still has an element, so it can be turned off.
- **Not ported:** the web's zoom, its aggregated price chips, and its
  cheapest-offer ring.

### Gap 2 — no search, no filter, no pagination — CLOSED 2026-09-22

Search on submit, tonnage bands, and "Покажи още". Three decisions worth
recording because none is obvious from the endpoint:

- **Only the UNFILTERED first page is cached.** `CachedResource` keys on
  the path, so every search term would mint its own entry — and an
  operator offline in a field would be shown whatever they last searched
  for, presented as the board.
- **Search fires on SUBMIT, not per keystroke.** A round trip per
  character on a connection this app assumes is bad, and every keystroke
  is also a line in the unified log.
- **A filtered no-result says "Няма съвпадения", not "Няма активни
  обяви".** The second is a claim about the market rather than about the
  search, and it would send an operator away from a board that has
  offers on it.

Two defects found while doing it: the price rendered `51.13 EUR` on a
Bulgarian screen — the raw wire string, printed under a comment arguing
that reformatting needs `Double` and would round. The premise was right
and the conclusion was not: `Decimal` is exact. And `quantityTonnes`
parsed with `Decimal(string:)` and no locale, which reads "12.5" as 125
where `.` groups.

### Gap 3 — cannot create a listing — CLOSED 2026-09-22, recorded 2026-09-30

Built, wired, and **ships unfired**: `NewListingView` behind «Нова обява»
on Моите обяви, posting through `ExchangeAPI.createListing` (#30, bccf95b).
This entry went on saying STILL OPEN for eight days because #30 landed
after this document was written and nothing in that PR touched it — the
laundering `ROADMAP.md` warns about, in the other direction: a closed gap
reading as open is also a document that stopped being checked.

What it said while open, kept because it is why the write took the shape
it did: the web posts to `/exchange/listings`, and the app had
`createInquiry` only.

**Deliberately not built on a guess.** A listing is published to every
tenant in the platform, so the write needs its schema read rather than
inferred — field names, which are required, the `side`/`kind` enums, and
whether the decimals go out as numbers or strings. That last one is not
inferable: the exchange READS are strings because those routes have no
DTO, and `grain/costs` sends numbers because it has one.

When it is built it ships **unfired**, like the inquiry did. The owner
authorising one cost row on his own books does not extend to posting an
offer other farms can see.

### Note — every messaging write is unexercised from development

The app no longer SENDS inquiries (removed 2026-10-01, see Gap 7); it still
lists the ones already sent under «Моите заявки». `POST /exchange/inquiries`
was never fired from development while it existed.

The same decision covers every messaging write (Gap 7), each of which the
OTHER farm sees:

- **open a thread** — a row in the listing owner's inbox at once, unread
  and empty, before a word is written; there is no way to delete it;
- **send** — a message, plus a bell row and an email to exactly the people
  who can open the conversation (agri-saas #1323; it was every owner and
  admin of the other farm);
- **close** — either party; **block** and **unblock** — the listing owner
  only, and a block covers every listing between the two farms (still
  farm-to-farm after #1323; person-level is agri-saas #1314);
- **retract** — a tombstone the other side sees where the message was;
- **read** — fired by OPENING a conversation, not by a button, and it
  moves the reader's OWN pointer to the server's now (per person since
  #1323; it used to move every member's). So
  even viewing a real conversation from development is a production write,
  and none has been opened. Under the UI test seam every one of these is
  answered 501, which is the backstop, not the rule.

### Divergence — «Съобщения» on Борса's bar, three sections in the row (owner, 2026-10-24)

The web has «Съобщения» as a fourth section beside «Обяви / Моите обяви /
Моите заявки». The owner moved it to Борса's bar, in the place «Ферми» had.
- **Pushed as its own screen** (`ExchangeInboxScreen`, `AppRoute.exchangeInbox`),
  with the unread count beside the icon. A badge over the icon's corner was
  clipped by the bar's capsule.
- **VoiceOver:** the count is the button's value, so Voice Control's
  «Съобщения» keeps matching as it changes.
- **Three sections fit a phone** as segments now. Four needed chips.
- **The inbox polls only while on screen,** as it did as a section, and an
  empty inbox's «Към обявите» goes back to the board.

### Your own listing: opened from «Моите обяви», withdrawn or fulfilled, edited (owner, 2026-10-31, #478)

The owner showed «Моите обяви» with rows that opened nothing, and asked for them to open, with an edit pencil.
- **A row opens the listing's screen,** the same one a board row opens, built from the row (`ExchangeListing(own:)`). «Моите обяви» reads again when you come back.
- **«Изпълнена» and «Оттегли»** are on your own listing, each behind a question. They use the existing `PATCH /exchange/listings/{id}` `{action}`. They are offered where the server allows: both on an active listing, only «Оттегли» on an expired one, nothing on a withdrawn or fulfilled one. The fulfil question says that waiting buyers are declined and told, because the server does that.
- **The pencil** (agri-saas #2543) opens «Нова обява»'s form as «Редактиране», filled from the listing's stored values (`edit`). Every field is editable (owner's choice), and «Запази» replaces them all with `PUT`. Cleared fields are sent as `null`, and `updatedAt` is echoed, so a concurrent save is refused as `LISTING_MODIFIED` rather than overwritten.
  - On an expired listing, a later «Валидна до» or none makes it active again, and the form says so.
  - An untouched expiry goes back as the server's own instant, and only a changed one must be in the future (agri-saas #2543 at 33874116e). A price changed on the listing's last day is not refused over a date nobody moved.
  - The pencil shows only when the server sends `edit`, on an active or expired listing, for a person who may write. The web gets the same edit from backend 1.
- **The exchange's refusals have names** (agri-saas #2541): `LISTING_TERMINAL`, `LISTING_NOT_OWNED`, `LISTING_MODIFIED`, `LISTING_REGION_UNKNOWN`, `LISTING_NOT_ACTIVE`, `LISTING_EXPIRED`, `LISTING_IS_YOUR_OWN`, `INQUIRY_NOT_PENDING` and `LISTING_EXPIRES_AT_IN_PAST`, each a Bulgarian sentence in `UserMessage`, worded as the server's own catalogue words them. Also `LISTING_FULFIL_REQUIRES_ACTIVE` and `INQUIRY_ACCEPT_REQUIRES_ACTIVE_LISTING`, entered ahead of agri-saas #2564, which splits `LISTING_NOT_ACTIVE` into three.
- **Not fired:** the first real withdraw, fulfil or edit is the owner's. A11yShots photographs the question and the form, and leaves both without sending.

### Gap 7 — no messaging — CLOSED 2026-09-30

Web `exchange/threads` (121) + `exchange/threads/[threadId]` (321) · iOS
`ExchangeInboxView.swift`, `ConversationView.swift`, `MessagingStores.swift`,
`ExchangeMessaging.swift`, `ExchangeMessagingModels.swift`, and the nine
operations in `ExchangeAPI.swift` (agrent-ios#114).

**FULL PARITY, by the owner's ruling (#114):** the inbox as Борса's fourth
section, the conversation with scrollback, reply, «message the other party»
from a listing, close, block (the listing owner only) and unblock, and
retract your own message — the ninth operation, `DELETE
/exchange/messages/{id}`, which the issue's list of eight missed and the
web offers as «Премахни».

**The one-shot inquiry is GONE from the app — a deliberate divergence
(owner, 2026-10-01).** It first stood beside messaging, as on the web,
which renders both on someone else's listing. The owner then ruled it
redundant: a conversation does what an inquiry did and goes on, so the
listing offers one way to contact the other farm, «Съобщение до …».
Inquiries already sent are still listed under «Моите заявки», read-only.
They are read live and never cached; «Моите обяви» is kept on the phone
without the inquiries on it, and says so with no signal.
The web keeps both; this app does not.

Read out of agri-saas at 11b00118 — the spec, `exchange-messaging.ts`,
`ThreadsClient.tsx`, `ThreadClient.tsx` — not observed running. No real
conversation has been opened (see the note above).

**Conversations are private to PEOPLE, not the farm — adopted 2026-10-06
(agri-saas #1323, the owner's rulings on #1298).** Read out of agri-saas
at 7af43f9: `ExchangeMessage`, `ExchangeThread`, `ExchangeThreadSummary`
and the nine paths in `openapi.json`, cross-checked in
`exchange-messaging.ts`. What changed for this app:

- **Three speakers.** `ExchangeMessage` gained `senderUserId` and
  `fromMyFarm`. `mine` is me, the PERSON (it meant "my farm");
  `fromMyFarm` and not `mine` is a colleague — e.g. the seller admin
  answering for the listing's creator; neither is the other side
  (`MessageSpeaker`). A colleague's bubble has its own caption, «Колега от
  стопанството», and its own style: mine is solid gold, a colleague's a gold
  tint with a gold edge — both trailing, my farm's side — and the other
  side's a neutral tint, leading. All three pairs measured in
  `PaletteTokenTests`. VoiceOver says the speaker first. Both new fields
  are decoded tolerantly: absent means a server from before #1323, where a
  colleague's message already arrived as `mine`.
- **«Вие» is the person.** Every messaging string was re-read. Where the
  server checks the person — the audience, retract
  (`MESSAGE_NOT_SENDER`), the read pointer — the text says «Вас». Where it
  still checks the farm — your own listing (`THREAD_OWN_LISTING`), the
  block — it says the farm. The inbox's role chips became «Наша обява» /
  «Наше запитване» (were «Вашата обява» / «Вие питате»): an admin on a
  colleague's listing does not own it, and a buyer-side admin on a
  colleague's thread is not the one asking.
- **The block is unchanged on the server** (farm-to-farm, every listing of
  the blocking farm, every person at the blocked one) until #1314. The app
  says that scope as what happens and never as «блокирахте това
  стопанство», which would read as "this person" and turn false when #1314
  lands.
- **Unread is per person.** `mine`, `unreadCount` and `hasUnread` moved
  without changing type. The badge logic holds unchanged; what it means
  changed: a colleague reading a thread no longer clears my badge, and a
  colleague's reply now raises it — so a reply from a colleague arriving
  on screen marks read like the other side's (`Arrival.fromSomeoneElse`).
- **Several threads per buyer farm.** A thread is per (listing, inquirer
  PERSON), so a listing owner may see several rows on one listing, and a
  buyer-side admin a colleague's beside their own. The summary carries the
  listing and nothing about the other person — deliberately on the seller
  side (the inquiry contact-reveal gate) — so the app cannot say WHO. It
  says what is true: «Един от N разговора по тази обява» on each such row.
  Never merged.
- **404, not 403,** for anyone outside the audience, a colleague
  included. A 404 on a conversation is its own state, «Разговорът не е
  достъпен», with both possibilities («между други хора от стопанството или
  вече да не съществува») — not the error state and its retry. It clears
  what was shown, stops polling, drops the thread from the badge and is
  announced to VoiceOver; a write's 404 asks the conversation once to
  confirm.

**Server follow-ups (none invented client-side):**

- ~~**A sender name on `ExchangeMessage`.**~~ **Shipped** as `senderName`
  (agri-saas #1399, live 2026-10-08; agrent-ios#187) — for EVERY sender, the
  other side included (owner's decision, agri-saas #1348), present-and-null.
  The caption names the person when there is a name, and falls back to
  «Колега от стопанството» / «Отсрещната страна» when there is none.
- **Something to tell sibling inbox rows apart.** `ExchangeThreadSummary`
  has nothing per inquirer. An opaque, stable per-listing ordinal (or the
  thread's `createdAt`, so a client can number «разговор 1, 2» stably)
  would separate them without revealing the buyer; the last message's
  preview would also do it.
- **The person-level block, #1314** — the block strings will need
  re-reading when it lands.

**Owner decisions (2026-09-29, asked directly):**

- **An unread badge on Борса** — the number of conversations with
  something unread, refreshed at launch, on every return to the app and
  whenever the inbox loads — plus the count in the «Съобщения» label and
  «Ново» on each row. The web has only the row badge and the bell. When
  Борса is off the bar, the app menu's row carries the count.
- **Mark read on the first load AND again whenever a poll brings a message
  from the other farm while the conversation is on screen.** The web marks
  once per page mount, so a reply read on screen leaves «Ново» behind.
  Failures are swallowed — the seam answers 501, and a failed mark is
  nothing a farmer can act on.
- **Confirmation before retract** (irreversible) **and before block** (it
  covers every listing between the two farms, which the web neither
  confirms nor says). Close stays one tap: the next message reopens it.
  Unblock is not confirmed; it undoes itself.

**Decisions taken in the work:**

- **Nothing is cached on disk.** The web keeps `/exchange/threads` out of
  its persistent cache on purpose — another farm's words must not outlive a
  lost phone — and `ResponseCache` survives sign-out and is keyed on a
  hard-coded tenant. Inbox and conversation are network-only, held in
  memory; offline is an honest «Няма интернет връзка.», not yesterday's
  copy. This is the one exchange read that does not follow the house's
  cache-first rule, and a test holds it.
  Until #134 that was only true of `ResponseCache`: URLSession's default
  disk cache could still store a thread's 200 in `Cache.db`. It is now off
  app-wide (`NoURLCache`), which is what makes "nothing on disk" true.
- **Polling at the web's cadence** — 5 s for an open conversation, 30 s for
  the inbox — but ONLY while the screen is on screen and the app active;
  locked or backgrounded, nothing polls. A 429 waits the server's
  `Retry-After` instead of the interval, never less than the interval.
- **Wording is side-neutral wherever the side is unknown.** The payloads
  carry no listing side, and «Вие продавате» / «Блокирай купувача» are
  false on every BUY listing. So the inbox says «Наша обява» / «Наше
  запитване» (farm-level since #1323, see above), the action is «Блокирай» / «Отблокирай», and the blocked notices
  name neither buyer nor seller. On the listing the side IS known:
  «Съобщение до продавача» on a SELL listing, «Съобщение до купувача» on a
  BUY one. The button is not tied to the listing being active — it is the
  way back to a conversation on a listing that has closed.
- **The web's localisation defects are not copied:** the commodity through
  `CommodityName` (the web prints the slug), the region in Bulgarian
  (`BulgarianRegion.name(english:)` — the inbox row has no code, so the
  English is resolved through the bundled geometry), «т» (the web prints a
  Latin «t»), times through `BgDate` in the phone's zone (the web: en-GB,
  in UTC, two to three hours early), and a Bulgarian error state.
- **4000, not 8000.** The spec says `maxLength: 8000`; the usecase refuses
  anything over 4000 UTF-16 units after sanitising and trimming. The
  composer counts the server's way — «👍🏽» is four — and shows a counter
  only near the limit.
- **`body` is plain text**, rendered verbatim: never markdown, never HTML.
  A tombstone keeps its place and reads «Съобщението е премахнато».
- **Sending:** one `Idempotency-Key` per (conversation, exact text), kept
  across retries and dropped on any 201 — the web sends none, and its Send
  button accepts a second click while the first is in flight. The draft
  stays until the 201; there is no optimistic bubble; the conversation is
  refetched after. A timeout says the outcome is unknown and that sending
  again is safe, rather than «not sent». A 429 pauses the FARM's message
  budget (60 a minute, every colleague) and the composer says until when;
  nothing is ever sent automatically. `reopened` clears the closed notice.
- **Merging, not replacing.** A poll merges the newest page into what is
  loaded, by id, so scrollback survives it — the web loses messages from
  the middle of a long conversation after loading older ones. One failed
  poll does not replace the conversation with an error, as the web's does.
- **The interim read race rule:** `POST …/read` takes no body and moves the
  pointer to the server's now, so it can mark a message nobody saw. Until
  the server accepts `{upTo}`, a mark whose `readAt` is after the newest
  message shown is followed by one refetch.
- **Write affordances are hidden from roles that cannot write** (READER,
  AUDITOR; a MECHANISATOR has no Борса at all) — the composer, the actions,
  «Премахни» and the listing's button. The server's 403 is still rendered:
  `role` is the oldest membership's, and custom roles make it unreliable.
- **Retract says what failed** when it fails; the web shows its SEND
  failure. A message retracted from scrollback becomes a tombstone where it
  is, where the web leaves it readable until the screen is reopened.
- **A blocked inquirer cannot press Send.** The web lets them, and the
  server refuses with `THREAD_BLOCKED` after spending the farm's budget.
- **Scrolls to the newest message** on open and when one arrives — the
  first animation in this app, so Reduce Motion turns it into a jump. The
  web does no scroll management.

**Not built, deliberately:** the bell and the email (the notification
list is its own screen, and it does not exist on iOS); inbox paging past
the server's first hundred (the web ignores `nextCursor` too); a draft or
send key that survives leaving the conversation.

---

## Locations

Web `locations` (225) + `locations/[locationId]` (1342, with
`apiPost`/`apiPatch`/`apiDelete`) · iOS `Locations/LocationsView.swift` (59)
+ `ParcelMapView.swift` + `SatelliteParcelMap.swift` (two modes, one map view)

### «Карта» (was «Блокове»), fields only (owner, 2026-10-16, renamed 2026-11-19)

The owner's words for a Location, one per `LocationKind` (agri-saas #1966):
«блок» for a group of parcels (FIELD), «силоз» for a grain bin, «склад» for
a warehouse. The web retired «Локация» and «Обект» for the entity in
agri-saas #1985.

- **Renamed «Карта» (owner, 2026-11-19):** the tab and the page's title
  only, on the phone and on the web, because the screen is the farm on a
  map. «блок» stays the word for the thing itself — the dashboard's section,
  the journal's «Блок» / «Блокове» facts, pickers and refusals are unchanged.
  The tab's `rawValue` (`/locations`) is a saved bar order shared with the
  web, so it does not move.
- **The tab:** asked directly, the owner chose «Блокове», fields only, as on
  the web, where silos and warehouses have a page of their own. The list
  asks for `kind=FIELD`. So do the journal's block filter, the farm record
  and the risk picker, which share the path and were field contexts already.
- **Fixed on the way:** each row printed the server's `kind` as sent, so
  every row read «FIELD». The line now shows only the parcel count.
- **Wording:** pickers, empty states and the two refusals of the phone's own
  that said «локация» (`INVALID_LOCATION`, `PARCEL_LOCATION_MISMATCH`) now
  say «блок». Silos and warehouses don't appear on the phone as places;
  what is IN the warehouse does, since #905 («Склад», below).

### Gap 4 — read-only — CLOSED 2026-09-22 as a DECISION

Recorded in `ROADMAP.md` rather than built. The geometry feeds subsidy
and lease paperwork, and neither map is an instrument for defining a
boundary — the simplified one draws a field as its bounding box, which
is deliberately not its border.

The gap was never "the app cannot edit"; it was that nobody had said so.

**Updated 2026-09-24.** Still ahead, and by more: three map modes where
the web has one. The schematic survives as the third, and the simplified
rectangles have no web counterpart either. Traffic runs the other way
too — the target button that walks the parcels is the web's «Намери моето
поле», adopted here.

### «Импорт на граници» from «Карта», and «Нов блок» (owner, 2026-12-03, #712)

- **The button:** top right on «Карта» (the list of blocks), the bar's
  rightmost item (`ScreenAction`, square.and.arrow.down), named «Импорт на
  граници», the phone's existing name for the flow. Not on a block's map,
  whose bar already holds «Времето» and the map mode and shortens long block
  names. Shown once the list of blocks is known, and only to a person who
  may write; never to a mechanisator, whatever their tier says
  (`SpatialImportAccess`; `mayWrite` fails open while the farm has not
  said, as every create action does). A farm with no blocks is told on its
  empty state where the button is.
- **The block map's ☰ item stays** and imports into that block, as before.
  It is now offered by the same rule. Before, a reader was offered it and met
  the server's 403 after choosing a file.
- **The window:** the file first (.zip shapefile, .kml/.kmz, .geojson/.json;
  the same checks, upload, poll and result screens), then «Блок», where the
  parcels go:
  - the farm's one block is chosen already;
  - with several blocks none is chosen, and «Импортирай» waits. The server
    matches fields only inside the chosen block, so the wrong one duplicates
    fields and marks that block's own «извън последния импорт»
    (`SpatialImportDestination`);
  - «Нов блок», chosen already when the farm has none, has a name filled in
    from the file's name: extension and a zipped «.shp» dropped, underscores
    made spaces, at most 255 characters. The farmer can edit it, and the next
    file never overwrites a name they typed; a field they cleared is filled
    again (`SpatialImportDestination.name(afterPicking:…)`). A name the farm
    already uses is pointed out but not refused (the server allows it).
  - The name field has its own title, «Име на блока», and wraps, as a task's
    «Заглавие» does, so its prompt and a long name are never cut at the
    largest text sizes (#164). A block's name is one line: Return closes the
    keyboard, and a line break or a doubled space is sent as one space.
- **«Нов блок» is two writes, in order** (`SpatialImportRun`): `POST
  /locations {name}` once, then the import into the new block, polled under
  its id. A block made before a failed upload is kept and named («Изберете го
  при следващия импорт»), and the list behind shows it. No idempotency key:
  `createLocation` reads none, and the server allows two blocks of one name.
  - A block that was certainly NOT made stops before the upload and gives the
    window back, the file still chosen, with the reason under «Блок»: a
    refusal (any 4xx), or a request that never left the phone (#265's
    `WriteOutcome.neverSent`, such as no signal).
  - Every other failure may have made the block: a timeout, a dropped
    connection, a failed TLS handshake, a 5xx (a 502 or 504 can come after
    the row was written), a 201 the app could not read. The window ends
    there and says so («Блокът «…» може вече да е създаден.»). The list
    behind re-reads at once, and again when the window closes, in case the
    first read met the same bad connection. The next window then chooses
    that block (a farm's only one) or points out its name. A second block is still
    possible if that re-read fails too, or if iOS ever reports a never-sent
    code after the request left.
- **Refusals in Bulgarian:** the plan's block limit, with no upgrade, under
  3.1.1: «…не позволява повече блокове. Изберете съществуващ блок.» when the
  farm has blocks, and «…Силозите и складовете също се броят.» when it has
  none, since the plan counts every location. A role that may not write
  reads «С роля «…» в това стопанство не можете да създавате блокове.» Both
  are worded for this window. Everything else goes through `UserMessage`.
- **agri-saas #3309's file codes**, written before they shipped:
  `SPATIAL_FILE_UNREADABLE`, `SPATIAL_NO_POLYGONS`,
  `SPATIAL_COORDINATES_OUT_OF_RANGE`, `SPATIAL_KMZ_NO_KML`,
  `SPATIAL_SHAPEFILE_INCOMPLETE`. Each says what to do with the file. They
  are said on the poll (`SpatialJobFailure.fileProblem`) and, if the upload
  route refuses one first, on the upload (`UserMessage.interpolated`). Until
  #3309 is live these failures still arrive with no code and read as a
  server error.
- **The web** imports only from a block's page («Управление на парцели» →
  «Импортирай парцели»), and makes blocks with «Нов блок» on its «Карта».
  The phone joins the two in one window.
- **Unverified:** no block has been made and no file imported from the phone
  against production. Tests drive the run with recorded closures, and
  A11yShots opens the window without submitting it. The owner makes the
  first real one. The params #3309 sends with its codes are unknown, so no
  sentence reads any. A KML or GeoJSON within a few hundred bytes of the
  10 MB cap passes the phone's check and is cut off by the server's
  middleware (#3309).

### Divergence — a spray refused with a 426 is kept for the updated app (#169, owner 2026-10-07)

**The web.** `ParcelDetailSheet` saves through `useOfflineSync.submit`,
which throws on every 4xx except 408 and 429 (`isTerminalClientError`). On a
426 the sheet shows the error and keeps nothing. In practice the web never
meets one: it ships with the server and sends no `x-agrent-client-version`,
and the gate serves an absent header as compatible.

**iOS, deliberately different.** The app declares its contract on every
request (`x-agrent-client-version: 3` since 2026-10-09; 2 since #185, after
agri-saas #1390 went live; 1 before it; ROADMAP, «Decisions locked» 7). So
once the server's floor passes that number, the spray sheet's save meets a
426. The sheet then offers «Запази за по-късно», as it does with no signal,
under the line «Записът остава на устройството и се изпраща след обновяване
на приложението.» The record is queued under the same `Idempotency-Key` and
the same owner (parked while anyone else is signed in, #142). It waits while
`OutboxStore.isClientTooOld` holds, which is the rest of this process: no
request goes out, and the banner shows its «…остаряла…» line in place of
«Изпрати» (#168). The updated app's first flush sends it. A farmer who
recorded a spray in a field does not have to retype it after updating.

Unchanged: a parcel line's tap on a 426 still queues nothing, as on the web
(#168); the 429 pause and the key behave as before.

**Unverified**: no 426 has been met, because the server's floor is 1 too,
and the sheet's 426 line has never rendered (ROADMAP, the #112 entry).

### The spray sheet takes the product as typed text (#237, owner 2026-10-09)

**The problem.** 22 of the farm's 24 catalogue products were the seeded
«Generic …» archetypes. agri-saas accepts one on a plan, then refuses the
line's DONE (#1078), deliberately: completion is when the row becomes
evidence. So a job planned with a sample product could never be completed.

**Now, on the web and here alike.** The owner asked for all sample products
removed and the product as free text only. The web dropped its dropdowns, and
the sheet here dropped its picker and «Нов продукт» form.
- **The name.** It travels as `productName` / `fertilizerName`. The server
  finds the farm's product of that name, case-insensitively, or creates it. A
  record made with no signal still queues and is resolved when it is sent.
- **Registration.** A new name on the spray path asks what it is,
  «Препарат за РЗ» or «Тор» (`newProductCategory`, agri-saas #1499), since a
  fertiliser can be sprayed. Only a new PESTICIDE needs its ПРЗ № and
  quarantine period, so they are asked for then, and only then.
- **Matching.** It is the server's unique index, `lower(name)`, with no
  diacritic folding.
- **Refused before sending.** A non-fertiliser on the fertiliser path, or a
  sample's name, is refused before the request (`TypedProduct`). A fertiliser
  on the spray path is NOT refused: liquid nitrogen goes through a sprayer,
  and the server's rule is one-sided (`FERTILIZER_EXPECTED` only).
- **Suggestions.** The farm's own products that contain the typed text are
  offered, so a near-copy is not created by a typo.

**Unverified**: no operation has been sent with a typed name. The first is
the owner's (agri-saas's typed-name contract, merged after this was built).

---

## Journal

Web `journal` (1785, `apiPost`/`apiPatch`) + `journal/[id]` (904,
`apiDelete`) · iOS `Journal/JournalListView.swift` (126) +
`NewEntryView.swift` (76; replaced by `Treatment/TreatmentEntryFlow.swift`, #293)

### Gap 5 — there is no entry detail — CLOSED 2026-09-22

`JournalListView` has a `.sheet` for composing and **no `NavigationLink`**.
The list is terminal: an entry cannot be opened, so it cannot be read in
full, corrected, or deleted. The web has a 904-line detail page.

This is the largest functional gap in the app. The journal is the legally
filed record — the ДНЕВНИК PDF is generated from exactly these rows — and
an operator standing in a field cannot check what was recorded.

### Divergence — «Дневник (PDF)» on the page, not on an entry (#246, owner 2026-10-09)

**The web** offers «Дневник (PDF)» on a journal entry that records a field
operation (`journal/[id]`, where `entry.fieldOperation.locationId` is computed
server-side) and on a location's page. Both use «От» / «До» (1 January to
today by default) and `POST /locations/{id}/farm-record` `{ from, to }`, which
returns the PDF's bytes.

**iOS** offers it on the Дневник page itself, as the owner asked, and since
2026-10-25 (#436) it is «ДНЕВНИК НА СТОПАНСТВОТО», no longer the БАБХ
register for a block:
- **What:** the owner's own paper template (agri-saas #2316,
  `POST /reports/campaign-diary?campaign=YYYY-YYYY`): the whole farm, every
  recorded activity, one landscape table, one row per activity with its total
  area in ха. The owner chose it to REPLACE the БАБХ period download, so the
  phone no longer asks `POST /locations/{id}/farm-record`. The БАБХ register
  stays per treatment (below).
- **Which:** a campaign, 1 October to 30 September, picked from a menu: the
  current one first, then the four before it. The phone works campaigns out
  itself (`FarmRecordAPI.Campaign`, by Bulgaria's day). The server derives the
  same window, so there is no Season row to keep in step. There is no block
  and there are no dates.
- **Waiting:** it travels on `APIClient`'s document session, which waits 90 s
  rather than 15 s. A campaign's rows are uncapped by design, so a long one
  takes a while.
- **Checked:** a 200 that is not `%PDF` is refused.
- **A campaign with nothing in it** gets no document. The server answers 404 `REGISTER_EMPTY_FOR_PERIOD`, and the sheet says «Няма записи за тази кампания.» as a plain note, not an error, until the campaign changes.
- **Opening:** the PDF opens in Quick Look, which shares it or saves it to
  Files.
- **Storage:** it is written under complete file protection to a temporary
  folder of its own, which is removed when the sheet closes and on sign-out.

**Beside it, «Дневник (Excel)»** (agri-saas #4141, owner 2027-01-01): the year's
sprayings as Regulation (EU) 2023/564 asks for them. A year, how many records, what is
missing from which, and the file through the share sheet. The web has the same on its
diary page. A spraying's «Начален час» (agri-saas #4146, owner 2027-01-02) is in the one
entry form and in «Коригирай», optional, on both products' entry forms; it goes to this
file, and the БАБХ diary has no column for it. One spraying's own rows are «Изтегли Excel» beside its
«Изтегли PDF»: behind the entry's ⋯ on the phone, on the row on the web.

**The web** still offers the per-location БАБХ download described above. The owner's replacement is for both products; the web's half is backend's.

**And on a treatment's own entry (#320, owner 2026-10-14).** A folded
treatment row (agri-saas #1799) carries its `treatmentGroupId`, which is the
location-free handle the paragraph above lacked. Its entry screen shows what
was done, read from the row, and offers «Изтегли PDF» for that treatment
alone (`GET /journal/treatments/{id}/farm-record`, agri-saas #1822). This is
the same document as the screen right after a save, and the same storage and
Quick Look, removed when Quick Look closes. Entries that are not treatments
print only in the farm's diary.

**Unverified:** no ДНЕВНИК has been downloaded from this app. Under the
UI-test seam the POST is a 501, so the first real one is the owner's.

### Matched — «Нов запис» with no signal waits in the outbox (#324, owner 2026-10-14)

**The web** submits the treatment through its outbox (`useOfflineSync().submit`,
agri-saas #1841, on the owner's ruling "queue the treatment"). The outbox id
is minted before the first attempt and is the `Idempotency-Key`, so it is the
handle. A queued treatment is an optimistic row with no document until it is
delivered.

**iOS** tries the save live. When that fails in a way a later send can fix
(no signal, 5xx, 408, 429), it keeps the entry in the outbox under the key
it went out under, which is the handle. It does the same on a 426, which
waits for the updated app, as a queued spray does. The owner chose this on
2026-10-14, asked directly. The facts:

- **What it is:** a third kind of queued row (`PendingOperation.treatment`).
  It replays `POST /journal/treatments` to the farm it was made on. A 201
  holding fewer parcels than were sent is not a delivery: the row stays,
  and the same key writes the rest (agri-saas #1765).
- **Step three:** says «Мероприятието чака изпращане.» with no «Изтегли PDF»,
  since the server has no pages for a handle it has not seen.
- **The journal:** shows the farm's kept treatments in a section above the
  entries, under any filter. A delivered one leaves the queue, the list is
  read again, and the server's row with its document takes its place. One
  the reload already holds under the same handle is not shown twice.
- **One divergence in the save's path:** the phone does not queue while an
  earlier save under a different key is unsettled and the server can't be
  asked about it. Sending the changed entry could record the treatment twice
  (`TreatmentAttempt`), so the error stays on screen as before.
- **Cached reads, where the two differ (owner 2026-10-15, both asked
  directly):** both clients now open the form with no signal. They differ
  in how old the lists may be.
  - **The phone** (`ResponseCache`) keeps step two's crops and parcels
    (`/parcels/by-crop`) and the form's product and unit lists with no age
    limit. An entry stays until the 8 MB budget, an iOS purge or sign-out.
    **Kept that way on the owner's choice**, as every other cached screen
    is. So a phone opens the form after days without signal.
    - **Warmed, not only kept (#384, 2026-10-21):** the owner found offline
      that only crops opened earlier with signal had parcels. `OfflinePrefetch`
      now reads the crop list and every crop's parcels at launch and on each
      return to the foreground, beside the product and unit lists it already
      warmed. It reads one crop at a time, and an unchanged crop costs a 304
      (#329). Not for an operator, whose path lockdown refuses the route.
    - **«Проверка» with no signal (#384):** it opened as an empty page with
      only a back arrow, because the read-back sat in separate state that the
      pushed page could read before it was set. Online, a later network answer
      redrew the page and hid the bug. The read-back now travels in the
      navigation path. A11yShots `testTreatmentCheckWithNoSignal` walks to it
      with signal, then again on a launch where every request fails.
    - **«Нов запис» whatever the list is doing (#384):** it used to wait for
      the journal's entries, so with no signal and nothing cached it wasn't
      offered at all, though the form queues offline.
  - **The web** persists the same four reads since agri-saas #1890 (#1845),
    geometry included. It drops its whole bucket after 24 hours, the owner
    having declined a longer window. After a day without signal it opens
    the form empty.
  - **ETags:** since #1890 the three reads that lacked one (`/items`,
    `/units`, `/parcels/by-crop`) answer with one, so the web's
    revalidation is a 304. The phone sends no `If-None-Match` (`APIClient`;
    there has been no HTTP cache since #134). Every online read is the full
    body, which for `/parcels/by-crop` is up to 5000 parcel geometries.
    Filed as #329.
  - **What a farmer is told:** neither client says how old the lists are.
    The phone has said nothing since #70.
  - **A parcel deleted meanwhile** comes back `REFERENCE_NOT_IN_TENANT` on
    replay. The row is then kept as refused, with the server's sentence.
- **A treatment an administrator abandoned (#326, agri-saas #1860/#1869):**
  a row that keeps coming back short is resent under its handle, which is
  how a passing cause gets finished. When the cause doesn't pass, an ADMIN
  can abandon the treatment on the web. The server then answers that handle
  410 `TREATMENT_ABANDONED`, instead of writing the whole treatment again
  under it. The phone refuses the row with a Bulgarian sentence saying an
  administrator stopped it and that a new entry is the way to record the
  work. Since agri-saas #1870 (#1892, live 2026-10-15) the web's outbox
  resends a short treatment too, under the same key, and silently, as the
  phone does (owner ruling, asked explicitly there). So both clients meet
  the 410 the same way.
- **A treatment the server can't finish (#326, owner 2026-10-15, asked
  directly):** the phone says so, and an ADMIN ends it from the phone.
  - A queued row notes each short answer.
  - The journal row says «Записани 2 от 3 парцела.», then «Останалите се
    изпращат отново.» or, once a resend holds no more parcels than the last,
    «Останалите не могат да бъдат записани.».
  - The entry's screen asks the server (`GET /journal/treatments/{handle}`)
    and, for an incomplete treatment, offers «Прекрати мероприятието» to
    whoever the farm's `canAdmin` allows. The confirmation names the
    ДНЕВНИК entries that go with it.
  - Everyone else is told only an administrator can.
  - The abandon also drops the phone's own copy, so nothing resends it.
  - **«Довърши мероприятието»** (owner, 2026-10-25, asked interactively). It sits beside «Прекрати», for whoever may correct the treatment (`mayCorrect`), and isn't shown while this phone is still resending its own copy. It reads `GET …/definition` and sends it again to `POST …/journal/treatments` under the treatment's own handle. The server then finishes a treatment that isn't complete (agri-saas #2318): blocks already written are recognised and left alone, and only the lines still pending are marked.
  - **The journal row** says «Записани 2 от 3 парцела. Останалите не са записани.» for any treatment the server holds in part (`pendingCount > 0`, agri-saas #2318), whoever recorded it. Before that, only this phone's own short saves said so. `parcelCount` counts only finished lines.
  - **Until #428 (2026-10-24) the entry's screen never asked.** The section read
    from a `.task` on a `Group` that held no view before the answer, so the
    read never ran and no build showed the warning or the button. That was
    found on the fixture seam, not on a device. The screen now reads it, and
    `EmptyGroupTaskTests` fails on that shape anywhere in the app.
  - **The web:** has no button for the abandon as of 2026-10-15; the route
    is API-only. Its outbox now resends a short treatment (#1870), but says
    nothing about it: a web farmer sees the server's row with fewer parcels
    and no note.

**Unverified:** no treatment has been queued on a device. The check is
airplane mode → «Нов запис» → save → close the app → signal back → open
it: one entry in the journal, with its PDF.

### Matched — «Продължи» reads the treatment back before «Добави» (#362, owner 2026-10-20; the web since agri-saas #2174)

The owner compared the journal with PRZ (app.prz.center, manual v2.1.0)
and chose to bring the **form** closer to PRZ's. In PRZ, «Продължи» opens a
check screen with the amount of product and the end of the quarantine
period, then «Добави», or «Редактирай данните» to go back.

**iOS** puts that check between the parcels and the save:
- **Step two** says «Продължи» instead of «Запази».
- **Step three, «Проверка»**, lists:
  - kind, day, product, pest, dose and technique;
  - crop, blocks, parcels and treated area;
  - the **amount needed**: the dose × the area, in the dose's own unit, with a thousand мл or г shown as л or кг;
  - on a spraying, the **quarantine period** and the **earliest harvest day**.
- **No amount:** with no area, or a dose that isn't per area, there is no amount. The screen says why, rather than guessing.
- **«Добави»** is the same save as before: same key, same outbox. «Редактирай данните» goes back to step one with everything kept.
- **The target button on step two's map** (#398, owner 2026-10-22): each press frames the next parcel with an outline, and VoiceOver says which. It's the same control as on Блокове (`ParcelTargetButton`), and «Нова задача»'s «Парцели» map has it too.
- **«Виж на картата» on a recorded treatment** (#399, owner 2026-10-22), on its journal entry and on the saved screen: the treated parcels on a map, all highlighted, with the target button, and listed by block below. A row frames its parcel. The parcels come from the treatment's tasks (`taskIds`, then each `/field-operations/{taskId}`), cache first. The saved screen already holds them and makes no read.
- **Above «Добави»:** «Проверете данните.», word for word as the website's step 3 (#2174). Until 2026-10-24 it went on «След записване вписването в ДНЕВНИКА не може да се редактира.». The owner then made recorded treatments correctable (#392) and had that sentence dropped from both surfaces in the same release. The web's half is backend 1's. There's no confirmation tick, the owner's choice for both surfaces.
- **Not shown: remaining stock.** A ДНЕВНИК treatment deducts none (agri-saas #1740), and the owner didn't choose it.

**The web** has had the same step since agri-saas #2174, live at f8a1e65 on 2026-10-22. It shows the same sentence, and neither surface has a tick, as the owner chose. Two differences remain, both deliberate: the web titles the step «Нов запис — проверка» to match its sibling steps (the phone's navigation bar gives that context), and only the phone shows the amount of product needed.

### «Коригирай» on a recorded treatment (#392, owner 2026-10-24)

The owner reversed "recorded treatments stay final" (2026-10-22) on
2026-10-24, with backend 1 (agri-saas #2279) and then here, asked
interactively.

**iOS**: «Коригирай» on a treatment's journal entry, below «Виж на картата»:
- **Who:** the treatment's creator and the farm's administrators, as the server rules it (creator or admin, one author). Decided from the row's own `mayCorrect` (agri-saas #2292), and never from `mayDelete`. The two agree today, but agri-saas #2280 may narrow the withdrawal again, and a fallback would then hide «Коригирай» from creators who may still correct. Only an explicit `false` hides it; an absent field is a page cached before it existed. It is never decided by probing `GET …/definition`, which 403s for anyone who may not correct.
- **Step one** is the treatment as recorded, read from `GET …/definition`, in «Ново мероприятие»'s order. Since agri-saas #2293 everything it recorded is correctable:
  - the date, pest, Фенофаза/BBCH, quarantine period (with the earliest harvest worked out again) and technique;
  - **the product**, typed and matched against the farm's catalogue with its suggestions, as on «Ново мероприятие». A correction sends it by id, so only a product the farm has can be chosen. A new name says «… не е в каталога на стопанството». The kind isn't corrected, so a fertilising takes a fertiliser;
  - **the dose**, its amount and unit, which «Проверка» reads back as one line;
  - **the parcels** (agri-saas #2304): a ticked list per block, as on «Ново мероприятие»'s parcel step. A recorded parcel can be unticked, and the block's other parcels can be ticked to add them. Only the treatment's own blocks are listed, read from the definition's `lines[].locationId`, because the ДНЕВНИК prints one table per block and a parcel of another block would be a treatment never recorded (`TREATMENT_CORRECTION_NEW_BLOCK` can't come from the phone). Unticking every parcel is said («Остава поне един парцел…») and points to «Изтрий»;
  - **each ticked parcel's treated area**, in decares, where empty is the whole parcel and so is the parcel's own size typed back. A larger area than the parcel is said before the save.
- **Kept as recorded:** the kind, and the water rate, which the phone never recorded and leaves out of the body. Before #2293 the product, dose and parcels were shown locked; before #2304 the set was.
- **No parcel step:** the parcels are on step one.
- **Step two, «Проверка»**, lists only the changes, each as «Беше: …» and «Става: …», above «Проверете данните.» and «Запази».
- **What goes out:** `PUT …/definition` under `If-Match: <group version>`, carrying ONLY the changed fields. A cleared field goes out as an explicit `null`; an untouched one is left out, which the server reads as unchanged. So a stored technique outside the seven isn't rewritten. «Напред» stays dimmed until something changes («Няма промени за запазване.»).
- **Someone else corrected it first** (409 `STALE_DATA`): said, «Запази» is disabled, and «Зареди отново» loads the current values, dropping this correction's changes as the sentence says.
- **After the save:** the entry shows the corrected values at once, and the journal reads again.
- A field a spraying requires (the pest, the period) may not be emptied if it was filled. One an older record never captured may stay empty.

**«Корекции»** on the entry, under its facts (agri-saas #2292, `GET …/corrections`). It is what the owner asked for on 2026-10-22:
- one line per correction, newest first: «Коригирано на 24 октомври 2026 г. в 21:40 от …», with no «от …» when the server can't name anyone (it never sends an id);
- each changed field with «Беше: …», read from the correction's `previous` definition. A treated area lists every parcel's area as it was. The dose and water rate are said with their unit, «Беше: 0,15 л/дка», from the symbols the definition carries since agri-saas #2298. A correction filed before then stored no symbol, and is only named («Променено»), since a rate without its unit could be any unit. A field this build has no name for is left out;
- readable by anyone who can see the treatment, an inspector included (a read gate, where the prefill is a write gate);
- nothing shown while it loads, if it can't be read, or when nobody has corrected the treatment. Read again after «Запази».

**The web:** the route has been on the server since agri-saas #2287. The website's editor is backend 1's, and drops its «Проверка» sentence in the same release.

**Фенофаза/BBCH** (#363, agri-saas #2083, live 2026-10-20) is optional on
every spraying, after the dose, as in PRZ. It's free text up to 64
characters, because the register takes a BBCH code or a stage name. It's
stored on every line, read back on the entry and on «Проверка», and never
sent blank. It **prints** (agri-saas #2089, live 2026-10-20) in column 2,
«Фенофаза/BBCH», of the scouting table, not in Приложение 1's chemical
table, which has no such column. It goes on a row derived from the
treatment, as the owner ruled (agri-saas #1740 Q2):
- one row per spraying that recorded a stage;
- the date marked with an asterisk, and a caption saying such rows are derived from the treatments and aren't a separate inspection;
- «Болест», «Неприятел» and the four measurement columns left blank.

The form's note says that.

**«Изтрий» asks first** (owner, 2026-10-26): the swipe's «Изтрий» opens «Сигурни ли сте, че искате да изтриете записа?», with the record and its extent under it. Only that alert's «Изтрий» removes the row, and the five seconds of «Отмени» still follow (the owner chose to keep both). Задачи has the same (#454): «Изтрий» → «Сигурни ли сте, че искате да изтриете задачата?» → five seconds of «Отмени», offered where the row's `mayDelete` (agri-saas #2396) isn't `false`. It folds the route's three refusals: a reader, not the creator nor an admin, a treatment's block task. A task's delete is a hard one, its comments with it.

**The entry's actions are in its bar** (owner, 2026-10-26): «Коригирай» (a pencil) and «Изтегли PDF» (the document icon) sit at the top right of «Запис», as a task's «Редактирай» and the journal's «Дневник (PDF)» do. They used to be full-width buttons under the facts. «Виж на картата» stays a button on the page. A PDF that couldn't be made is said on the page, where the button was. The line about which pages it holds is the button's VoiceOver hint now.

**Other work on the journal row** (agri-saas #2339, owner 2026-10-25): pruning, cultivation, sowing and harvest are lines on parcels like a treatment, and share the journal row. The phone keeps a treatment's own controls off them: the treatment's «Коригирай», «Изтегли PDF» and the unfinished section. Only a row whose `kind` is a spraying, a fertilising or a sowing gets those, or one with no kind, which is from before the field. The treatment correction route refuses a bare activity (`NOT_A_TREATMENT`). «Изтрий» is offered on them, on the same `mayDelete`: the treatment withdrawal removes a bare activity too (backend 1's test, 2026-10-25). **Recording it on the phone (#439, owner 2026-10-25):**
- «Нов запис»'s «Вид» is a menu of «Пръскане», «Торене», «Резитба», «Обработка на почвата» and «Прибиране на реколтата», with the server's labels (`ACTIVITY_LABELS_BG`) word for word.
- Other work asks only for its one day (no range, owner), then the same parcel step and «Проверка», with the area as «Площ».
- A harvest also asks for one total in kg, never split by parcel (owner).
- It is posted to `POST …/journal/activities` under the same key, landing and replay rules as a treatment, and waits in the outbox the same way without signal.
- The saved screen offers no ДНЕВНИК PDF: other work prints in the farm's diary (#436).
- **«Коригирай» on other work** (agri-saas #2373/#2375, owner 2026-10-25): the same button on the entry, on the row's `mayCorrect`, the route picked by `kind` (`PUT …/journal/activities/{handle}/definition`; the treatments' refuses a bare handle, and this one a treatment's, `NOT_AN_ACTIVITY`). It corrects the day, a harvest's total and the parcels, and nothing else: not the kind (another record), not a title (the entry's is composed by the server, so it would change nothing shown; backend 1, 2026-10-26). **Its parcels** (agri-saas #2386, #447): the recorded blocks' parcels ticked as on a treatment, plus «Добави парцели от друг блок», because an activity may take a parcel from a block it never covered (owner, 2026-10-26: no БАБХ table per block to keep). The whole set goes out as `parcelIds`. A parcel's area is corrected even when it stays. An untouched stored area goes back to the digit, because the server compares exactly (#449, the same on a treatment). A whole parcel goes as its exact area (#435). Every parcel unticked points to «Изтрий» (`ACTIVITY_CORRECTION_WOULD_EMPTY`). A recorded total may be corrected, never emptied, though the server takes `null` to clear it: a harvest is recorded with its total (owner). Its corrections are read from its own trail (`GET …/journal/activities/{handle}/corrections`; the treatments' refuses a bare handle), with an activity's definition as `previous`, so «Корекции» says what the day and the total were. The kind is checked as well as the flag because the server said `mayCorrect: true` on these rows before the route existed.
- **A harvest's total on its entry** (agri-saas #2389, #446): the row carries `harvestKg`, the one total, and the entry shows it as «Прибрано» beside the parcels. After a correction it shows the corrected figure at once. Before this it showed nowhere a reader could see, because the definition read is write-gated.
- **«Сеитба»** (agri-saas #2368, owner 2026-10-25) is a treatment kind, not bare work: a seed variety at a rate, posted to `POST /journal/treatments` with `kind: SEED`. Its product match takes only seed items, and a new name creates a seed. A spraying no longer takes a seed (the server refuses one). It has no pest, period, BBCH or technique. It is in neither БАБХ table, so it has no «Изтегли PDF» (the route answers `NOT_IN_BABH_REGISTER`) and prints only in the farm's diary. It is correctable like a treatment: the row's two gates are `isApplication` (correction, finishing: spraying, fertilising, sowing) and `isInBabhRegister` (the ДНЕВНИК page: spraying, fertilising).

**Treated area per parcel** (#363, agri-saas #2086, live 2026-10-20): step
two lists each chosen parcel's area under «Третирана площ, дка». An empty
field means the whole parcel. Each parcel goes out as
`parcels: [{parcelId, treatedAreaHa}]` beside `parcelIds`.
- **A whole parcel is its area, as a number** (owner, 2026-10-25, asked interactively; #435). An empty field, or the parcel's own size typed back, goes out as the parcel's own exact area, so the register keeps the number and an old ДНЕВНИК row doesn't change if the parcel is re-measured later. Only a parcel with no recorded area is left out, as the whole parcel. Until then the phone sent a whole parcel as "whole" (null) while the web kept numbers. «Коригирай» does the same (#433).
- **The bound:** a figure within the register's tolerance of the parcel's own area counts as the whole parcel, since the field shows that area rounded, and goes out as the exact area, never the rounded figure. A larger one is refused on the phone before the server's inclusive bound would refuse it. Widening that bound for rounding, and what to do with the rows stored as null before, is agri-saas #2308.
- **The total:** the check, the saved screen and the outbox row show what was treated.
- **The save key:** the areas are part of the draft, so a changed area mints a new key, as the replay rule needs (agri-saas #1765).

**Retired:** pest, dose and quarantine-period suggestions from the БАБХ
register (owner, 2026-10-21). Asked where they would sit, since step one
asks for the product before step two picks the crop, the owner chose to drop
them. Nothing was built for them on the phone. The free-text pest, dose and
quarantine fields stay the only source, with the quarantine still prefilled
from the product. Seed treatment: not now.
- **The server keeps the register's loader, which nothing reads** (owner to
  backend 1, 2026-10-21: "keep the loader, drop the suggestions"). agri-saas
  #2110 stays: an operator upload of the national register, with no read
  route and no consumer. That is deliberate, not unfinished, so don't build
  a read against it. agri-saas #2077 is closed as not planned.
- **Also declined:** filling a product's quarantine period and registration
  number from the register (backend 1 asked the owner, who dropped the idea).

Offered and **not** chosen: PRZ's per-field layout by farming year, a crop
record per block, and other activities with yield and cloning.

### Matched — a swipe removes the whole treatment, with «Отмени» and no way back after it (#395, owner 2026-10-22; #411, owner 2026-10-24; agri-saas #2184)

The owner asked for the website's swipe-to-delete, on the phone too, and
ruled what it removes: the **whole treatment**, every parcel and block,
never one parcel's row. The ДНЕВНИК it prints leaves it out as well, as if it
had never been recorded. The treatment's creator and the farm's
administrators may do it. backend 1 confirmed this with the owner directly
before building the routes.

**iOS:**
- **«Изтрий»** sits behind a left swipe on a Дневник row that stands for a treatment. It isn't a full swipe: removing a record takes the tap. VoiceOver lists it among the row's actions.
- **It's offered** where the row's `mayDelete` says the server would allow it. The server computes that from the same predicate its route asserts with: the creator or an administrator, and a single author across the treatment's tasks. That last part refuses administrators too, so no creator field could express it. A cached row from before the field offers it to anyone who may write, and the server's refusal is shown.
- **The row leaves the list at once.** A bar at the bottom of the list says what went and how much of the register that was, «Изтрито: Препарат, 3 парцела в 2 блока», since one row can stand for a dozen parcels (the web's toast names the count too, agri-saas #2192). It offers «Отмени» for five seconds, as on the web, and twenty under VoiceOver or Switch Control. Nothing is sent until the window closes, so «Отмени» needs no signal and leaves no audit event. A second swipe sends the first at once, so «Отмени» only ever stands for the treatment the bar names.
- **Then** `DELETE /journal/treatments/{handle}` goes out. The phone's own copy in the outbox goes with it, because the server releases an unfinished treatment's key and a resend would record it again. A refusal brings the row back with the server's sentence. A 404 counts as done.
- **No «Кошче»** (owner, 2026-10-24: "what's deleted is deleted", #411). The trash list and its restore are gone from the phone, and the 5-second «Отмени» is the only way back. On the server the owner chose to have the DELETE erase the treatment from the database, keeping only the audit line. That's agri-saas's to build, confirmed with the owner directly.
- **Manual entries too** (owner, 2026-11-02: "add a swipe to delete for manual entries after all", over sample and test entries with no way out). An ordinary manual entry, `parcelCount` 0 (the server's own discriminator), goes by its id, `DELETE /journal/{id}`, which erases it for any writer. Its `mayDelete` is false by definition and is not read. Same question, same five seconds, and the outbox is left alone, since only treatments wait there. A row the list sends without its `treatment` object is offered nothing, as it may be one parcel's entry of a treatment.

**The server** has the routes since agri-saas #2184, live at 683d52a on
2026-10-22. The web's swipe row and Trash view are still to come.

Asked of backend 1 and added to #2184 (6fac369): `mayDelete` on the row,
the summary and `mayRestore` on «Кошче», and a DELETE description that no
longer says ADMIN-only and INCOMPLETE-only. backend 1 also found that the
listing's `occurredOn` had come from a column the treatment write never
sets, so it was null on every row. It now comes from the entry's day, which
is the one the journal list prints.

### Matched — «Подсказка по снимка», an «Предположение на ИИ» from one photo (agri-saas P10.8, OD28, 2026-12-20)

The web's journal-header dialog, natively: a camera button on the Дневник's
bar takes or picks ONE crop photo and shows the server's cautious answer —
what is visible, up to three possible causes, what to check — under the
label «Предположение на ИИ», with the web's disclaimer and «Снимката не се
запазва». Never a dose: the server has no field for one and counts what it
withheld; the phone says so when the count is non-zero.

- Shown only while `/me` resolves `ai.photo-hint` on (default off). The route
  refuses as well.
- The photo is downscaled to 1568 px on the phone and redrawn, so no EXIF
  leaves it; it lives in memory for the one request and is never cached.
- An unknown verdict reads as «cannot tell», an unknown likelihood as
  «възможно» — the cautious reading in both cases.
- Counted with `photo_hint_requested` / `photo_hint_shown`, no content.
- Unverified from development: no real photo has been sent from the app; the
  owner makes the first real request once the flag is on for their farm.

### Gap 6 — the list is capped at 50 with no paging — CLOSED 2026-09-22

Cursor paging with an explicit "Покажи още", and the header count now
reads "Показани N" while more exists — the old copy claimed N was the
tenant's history, which was wrong for any farm past fifty entries.

Pages are de-duplicated by id: a cursor is positional, so an entry
created between two fetches shifts the window and can repeat a row. A
diary showing one entry twice is not cosmetic — it reads as a register
that recorded the same operation twice.

Later pages are NOT cached. Page one is the offline case; caching page
three would give an offline reader a history with holes in it,
presented as continuous.

**It also refined a rule rather than breaking it.** `ROADMAP.md` said
"never a query parameter", which read literally forbids a cursor. The
rule drew the wrong line: CFNetwork logs the whole URL *including the
path*, and the tenant slug is already in every path. A query parameter
is not more exposed than a path segment. The honest rule is "nothing
personal in a URL at all" — an opaque cursor is not, a free-text search
term can be.

---

## Tasks — a field operation's parcel lines

Web `FieldOperationPanel` (on a FIELD_OPERATION task's overview) and the PWA's
`OfflineFieldPanel` · iOS `Tasks/FieldOperationSection.swift` +
`FieldOperationStore.swift`, on the task detail.

### Matched — «Ново мероприятие» names its operator (#371, owner 2026-10-20)

**Before:** the parcel's operation sheet assigned the work to whoever
filled it. Now an **«Изпълнител»** row offers the farm's active members,
from `/users/assignable`, the server's own list. It defaults to the person
filling it, as before.
- **Kept in memory:** the list carries colleagues' emails, so it's read when the sheet opens and never cached.
- **A failed read** leaves the person filling it, says so, and never blocks the record.
- **Someone else** gets the assignment email, notice and push. A self-assignment notifies nobody.

### Divergence — «Нова задача» from a + on «Задачи» (#372, owner 2026-10-20)

**The web's** `NewTaskModal` asks for a title, description, type, severity,
priority, due date, assignee and links. **iOS** asks what a phone needs:
- **The fields:** title (required), description, a due day and the assignee.
  - **Assignee:** from `/users/assignable`, «Без изпълнител» by default as on the web, kept in memory only.
  - **Due day:** sent as UTC midnight of the day, as the web's `ymdToInstant` sends it.
  - **Type and severity:** the web's defaults, `TASK` and `MEDIUM`, sent as the web sends them. No priority (owner, 2026-10-09).
- **In four boxes, the task page's own** (#886, owner 2026-12-22): «Какво» (title, description), «Кога» (due day), «Къде» (how many parcels are chosen, opening the parcels step), «Кой» (assignee). «Редактирай» has the same without «Къде». The task page always shows «Кой», with «Без изпълнител» when nobody is assigned.
- **Opened from:** a **+ at the top right** of «Задачи», the navigation bar's rightmost item (owner, 2026-11-06). It was bottom right until 2026-11-01, then bottom left when the assistant's button took that corner. Offered only to someone who may write in the farm. A parcel's «Задачи» (from Блокове) has its own +, which opens the form with that parcel chosen.
- **After a save:** the list reloads and the new task opens.
- **Not idempotent:** the route honours no key, so a lost answer is said as possibly created, never retried.
- **A second step, «Парцели» (#388, owner 2026-10-21):** «Напред» opens the task's parcels, chosen by block, on a map and in a list, and «Създай» is there. They are optional. A choice in one block stays when another block is opened.
  - **Sent as links**, `POST /tasks/{id}/links` `PARCEL`, one per parcel after the create, as the web's `pendingLinks` does. A 409 (already linked) counts as linked.
  - **Never created twice:** the create and the links are separate requests. A link that fails leaves the task as created; «Опитай пак» sends only the parcels not linked yet, and «Готово, без тях» finishes without them.
  - **Reads:** Блокове's blocks and their parcels, cache first, both warmed by `OfflinePrefetch`.

### Divergence — «Редактирай» on a task, for its creator and administrators (#382, owner 2026-10-21)

**The web's** task page has an edit form (`FarmTaskDetailClient`) with title,
description, priority, type and due date. Since agri-saas #2191 it's offered
on the same rule as the phone's. **iOS** opens the «Нова задача» form on the task:
- **The fields:** title, description, due day and assignee (owner, 2026-10-21). No priority and no type, as in «Нова задача».
- **Who sees it:** the task's creator and the farm's administrators, and only someone who may write there. This is the owner's rule.
  - **The server enforces it** since agri-saas #2182, live at 168ee9a on 2026-10-22 (owner, confirmed directly): `assertCanEditTask` narrows the write gate, and anyone else gets 403 `TASK_EDIT_NOT_PERMITTED`. The phone shows that in the server's words.
  - **Reassignment is not gated by it.** `POST /tasks/{id}/assign` still takes any writer, which #2182 chose knowingly, since "who may edit" was the question asked. The phone reaches the assignee only through «Редактирай», so it's offered on the stricter rule.
  - **When the tier is unknown,** the button shows, as every write does, and the server's answer is read out.
- **What is sent:** only what changed.
  - The fields go by `PATCH /tasks/{id}`. A cleared description or due day is an explicit `null`.
  - The assignee goes by `POST /tasks/{id}/assign`, which records it and tells the assignee. It is sent only if the assignee changed.
  - The due DAY is compared, not the instant, so an untouched day set elsewhere at another hour is not rewritten to midnight.
- **No lock and no key:** the task row has no version and neither route reads a key. Both set a state, so last write wins, as on the web.
- **A description the server couldn't decrypt** opens empty. It isn't sent unless somebody types over it.

### Matched — a tapped notification opens its task (#368)

**The web** opens a push's `url` when it is clicked (`tag: task-{id}`
coalesces repeats). **iOS** reads the same path, which agri-saas #2076 sends
as `link` beside `aps`:
- **A tap** on `/t/{slug}/farm-tasks/{id}` opens that task on «Задачи» — a menu screen on the phone since #714, opened with the task on top (see «Начало» below).
  - If the task is in another of the person's farms, that farm opens first.
  - If the farm is no longer theirs, the app says so instead of opening another farm.
- **Ignored:** any other path, a missing link, or a tap from a session that has since ended. The app then opens as it is.
- **In the foreground**, a notification is shown as a banner, with sound, and kept in the list, as it would be with the app closed.

**Unverified:** nothing has been delivered yet. That needs #317's ask, the
transport (#2076) and the owner's APNs key on the server.

### Gap 8 — parcel lines could not be marked — CLOSED 2026-10-07 (#138)

The web lets an operator mark each prescription line of a spray job
«Готово», «Пропусни» or «Отвори отново», including with no signal. iOS showed
the task and nothing of its lines. Ported, read from the spec and the route
(`PATCH /field-operations/{taskId}/parcels/{lineId}`, `markOperationParcel`)
rather than from the issue:

- **The lines**: parcel, product, dose, area in decares, status — the web's
  wording, verbatim from `messages/bg.json` (`ag.status.operationParcel`,
  `ag.map.fieldOp.*`, «{done} / {total} парцела завършени»). DONE is the web's
  success badge, the rest neutral; `Palette.Chip.success*` is the measured pair.
- **Who may mark**: the route's rule — `canWrite`, or the job's assignee
  without it — as an affordance (`FieldOperationRules.mayMark`, the house
  `CurrentUser.mayWrite`, failing open on an unknown role). Anyone else sees
  the lines and a sentence saying who marks them. The 403
  (`OPERATION_NOT_ASSIGNED_TO_YOU`) is still handled, in the web's
  `markForbidden` words.
- **The lock (#138's requirement)**: each line's `version` is read with it and
  sent as `If-Match`, the BARE integer, on every mark — live and replayed. A
  line the server sent without a version is shown and not markable: an absent
  `If-Match` is a silent last-write-wins on this route. The web's in-app panel
  sends no `If-Match` online; its offline panel does, and so does this.
- **A 409 on a tap** is said in Bulgarian, the job is re-read, and nothing is
  retried or queued: the operator looks at the line as it now is.
- **No signal** (or a 5xx, 408, 429): the mark is QUEUED with the version it
  saw, owned by whoever tapped, and replayed with that `If-Match`, as the PWA
  does. A newer tap on the same line REPLACES the unsent one (the web's #934),
  never bumping the version on the phone.
- **A replay that meets 409** is a CONFLICT, not a refusal: parked, counted
  apart in the outbox banner («N отбелязване чака вашето решение.»), and shown
  on its line with the web's resolver — «Запази моята» re-sends at the
  server's reported version, «Използвай сървъра» discards it. «Запази моята»
  is not offered when the 409 carried no version.
- **Haptics** (#155's two words): `.success` when a «Готово» lands or is kept
  on the phone, `.warning` on a refusal or a conflict. Skip and reopen play
  nothing — the web's `tap` has no iOS word.

Where iOS goes further, deliberately:

- **Undoing a queued mark sends nothing.** «Готово» then «Отвори отново» with
  no signal leaves the server's status as the target, so the queued mark is
  cancelled on the phone. The web sends PENDING over PENDING, which bumps the
  version and files an audit row for nothing.
- **A read asked before a write cannot undo it.** On a slow connection the
  screen's opening read can answer after the mark's re-read; it is disowned.
- **The drain re-reads each row before sending it**, so a mark replaced
  mid-pass is not sent from the pass's old list. The web's `flushOutbox`
  walks its snapshot.

**The map — ported 2026-10-07 (#177), and it marks more than the web's.**
The web draws every parcel of the job's location alike and shades the
finished ones. iOS (`TaskParcelMap`, read-only, under the progress line as on
the web) marks EVERY parcel of the job by its lines as shown — to do, done,
skipped — so a mark waiting on the phone colours its parcel as it changes its
line. The location's other parcels are thin outlines for context, and the
camera frames the job's parcels, not the location. A job parcel with no
outline is counted under the map, not silently missing from it.
`FieldOperationDetail.parcels` is decoded as the parcel shape of
`GET /locations/{id}/parcels`; agri-saas is documenting it as `ParcelGeo`
(backend 1, 2026-10-07).

**Every other task — 2026-10-08 (#177, agri-saas #1410).** A task that is not
a field operation has a «Парцели» section in the same place: its parcels from
`GET /tasks/{taskId}/parcels` on the same map, all marked alike with no
legend, and their names under it, one marked «без очертания» when it has no
outline. There is no backdrop, because the route sends no location. The
section is absent for a task without parcels. Not covered:

- A task linked to a whole LOCATION shows no parcels. The route does not
  expand that link; «its parcels now» or «the ones it had when linked» is
  undecided server-side.
- A parcel name is not a link to its location: the route's parcels carry no
  location id.

**Live since 2026-10-08, 17:31 UTC**: `/api/health` read 48b36050f, #1410's
merge commit. **Unverified:** a real task with parcels on a phone; fixtures
only so far.

**Comments — 2026-10-08 (#225, owner: «for the mechanisator to leave a
comment»).** Every task has «Коментари» at its foot.

- **Reading:** the comments come with the task (`TaskDetail.comments`, oldest
  first), so they're cached with it and shown offline.
- **Writing:** a composer for everyone but a READER. A comment goes as the
  plain text typed, because the route is plain text (`sanitizePlainText`
  strips every tag). #225 first sent rich text, which would have lost its
  line breaks; fixed before any real comment was sent. A refused comment
  keeps its draft.
- **Shown as stored:** the server keeps literal text («a < b» stays so), and
  the app shows it verbatim, as the web does.
- **Retried, safely:** since agri-saas #1441 (live 2026-10-08) the route
  honours `Idempotency-Key`, so a comment that hits no signal or a 5xx is
  tried twice more with the same key (#232), and a lost answer can't post
  it twice.
- **Unverified:** no comment has been sent from this app; the first is the
  owner's.

**The green tick — 2026-10-08 (#226, owner's decisions).** The status menu is
gone. iOS offered every legal move (`WorkItemStatus.allowedNext`), and the web
still does; the app now has one move, a green ✓ that only CLOSES. This is a
deliberate divergence from the web: «В процес», «Блокирана» and «Отказана» are
made on the web. The tick is there for a writer or the task's assignee
(`setTaskStatus`'s own rule), while the task can still be closed.

It opens a form:

1. «Задачата изпълнена ли е успешно?» Да / Не, required. «Не» still closes.
2. «Какви плевели срещнахте?» Asked when the task has parcels, and required
   then. The choices are the server's 13 (agri-saas `weed-options.ts`, with
   the Bulgarian names from `messages/bg.json`), «Друг плевел» as free text,
   and «Няма плевели».
3. An optional comment.

Where the answers go:

- **The closing note** (the resolution `CLOSED` expects) gets every answer,
  a line each.
- **The weeds** are also recorded on each of the task's parcels through
  `POST /tasks/{taskId}/weed-observations`, agri-saas's task-scoped route.
  It lets the assignee record on the task's own parcels (backend 1's PR A,
  owner-confirmed with them directly).
- **Order:** the close goes first. A refused observation leaves the close
  standing and is said under the task. Each observation is retried twice
  more with its own key on no signal or a 5xx (#232, agri-saas #1441).

**Unverified:** no task has been closed from this app. The first close and the
first weed record are the owner's. The weed route (agri-saas #1434) is live
since 2026-10-08, 19:45 UTC: `/api/health` read a11e72163.

**Wording, dates and one urgency field — 2026-10-09 (#236, owner's
decisions).**

- **«Завършена», not «Затворена».** CLOSED reads «Завършена». The tick and
  the form's button say «Завърши», and the form is titled «Завършване». The
  web's `taskEnums.status.CLOSED` still says «Затворена»; the owner asked
  for the web to follow, on agri-saas's side. Until it does, that one word
  differs.
- **No «Приоритет».** Priority overlapped importance («Важност», which the
  web calls «Сериозност»), so the detail screen dropped it and the model no
  longer reads it. The web still shows it, until agri-saas removes it.
- **A date on every row.** «Отворена на <createdAt>», or «Завършена на
  <completedAt>» once the task is complete; the web's detail label is
  «Завършена на». The list projection has no `completedAt`. agri-saas is
  asked to add it, and until then a completed row shows its opened date,
  labelled as such. The due date on the row is now named, «Срок …».

**Not ported:** the «Необходимо: …» and «… вода» amounts (rate × area — the web's `totalLabel`,
which also skips the ml→L promotion for Cyrillic unit symbols); the spray-job
completion card; the reviewer's approve / request-changes on PENDING_REVIEW
(`POST …/review`, admin-only). The job's move to PENDING_REVIEW after the
last line IS shown: the task above re-reads.

**Unverified**: everything above against the real server. No line has been
marked from this app — the first real mark is the owner's (ROADMAP,
known-unverified). Under the UI-test seam every mark is a 501.

---

## Admin — Phase 4, not started

Web `admin/members` + `admin/farm-profile` · iOS `ComingSoonView(title: "Админ")`
(the only remaining stub, and a deliberate one)

Server side is verified present and reachable from the app:

```
GET  /api/t/:slug/admin/members                       list
GET  /api/t/:slug/admin/members?view=invites          pending invites
POST /api/t/:slug/admin/invites                       invite   <- NOT under members
POST /api/t/:slug/admin/members/:id/deactivate
POST /api/t/:slug/admin/members/:id/reactivate
     /api/t/:slug/admin/farm-profile
```

Two things checked to ground rather than assumed, because either would
have blocked the phase:

1. **The admin root has a CSRF guard** — `middleware.ts:245` rejects
   cross-site requests to admin mutations via `Sec-Fetch-Site`. URLSession
   sends that header not at all. The guard's documented allowlist includes
   `null/undefined: Old browser or non-browser client (allowed, since auth
   token is still validated by auth middleware)`, so native passes **by
   design, not by luck**.
2. **These routes use `requirePermission('admin.members')`**, not the
   plain context helper the other screens use. That path is
   `requirePermission → getTenantCtx → getSessionOrThrow → auth()`, and
   `src/auth.ts:863` falls back to `resolveBearerSession()` for native —
   the same chain the journal already proves end to end.

Two shapes the screen has to get right:

- **Membership status has FOUR values** — `INVITED`, `ACTIVE`,
  `DEACTIVATED`, `REMOVED`. This document said three; `REMOVED` was
  missing, and the only place the full set was written outside the
  schema was the web's status-variant map. "Has my invite actually gone
  out?" is the main reason somebody opens this screen, so INVITED
  rendered as any of the others answers it wrongly.
- **There are SIX roles** — `OWNER`, `ADMIN`, `EDITOR`, `READER`,
  `AUDITOR`, `MECHANISATOR`. The live tenant returns two.
  `MECHANISATOR` is the restricted machine-operator persona; a `switch`
  that omits it silently inherits READER's "view everything".
- **Neither had a Bulgarian vocabulary on EITHER client.** The web
  rendered the raw enum, so a Bulgarian admin read "OWNER" and "ACTIVE"
  on an otherwise translated screen — the calculator's "wheat" again, on
  a different screen. Canonical now at `authEnums.*`.
- **A READER-role user gets 403**, and that is a real state — the web app
  has viewer accounts. It needs a screen that says so, not an empty list
  that reads as "no members".

### Farm profile — editable since 2026-10-01, ported from the web/server plan

The profile was read-only on iOS (#28, #111). It is now editable, and that is
a PORT, not a new design: the write path was agreed with the agri-saas backend
and already shipped there — agri-saas#1141 (web editor + usecase) and #1145
(`PUT /admin/farm-profile` documented). The web page
`src/app/t/[tenantSlug]/(app)/admin/farm-profile/page.tsx` is the spec for the
fields, their order, labels, hints and save behaviour; the route's zod schema
is the spec for limits. No separate written iOS plan exists in agri-saas
(confirmed by both backend sessions).

What the client must get right, read from the route and usecase:

- **Merge semantics since agri-saas#1181** (fixing #1176): an ABSENT field
  is left alone and an explicit null (or blank) clears. Before that an absent
  field was nulled. The app still reads, merges the edits and PUTs every
  writable key with explicit nulls — correct under both. The request is
  documented now (`UpdateFarmProfileRequest`, #1178).
- **ЕИК is read-only and never sent** (agri-saas#1352, enforced by P3.9 —
  merged as #1355, e9ec42574; client since 2026-10-07). The PUT refuses a
  body whose `eik` DIFFERS from the stored one — null included, which would
  clear it — with 400 `FARM_PROFILE_EIK_NOT_EDITABLE`; as merged, an
  unchanged echo is a no-op (#1352's plan refused the key outright, and the
  client was built to that stricter reading). The ЕИК is written only by
  Agrent staff verifying the farm's identity claim (P3.4/P3.9). So the body
  carries exactly TWELVE keys (`FarmProfileText.writable` + `sizeHa` +
  `grainProduced`), and absent leaves the stored ЕИК alone under #1181
  (`Object.hasOwn` in `upsertFarmProfile`). The editor shows the ЕИК
  read-only with «ЕИК се променя само след проверка от екипа на Agrent.» —
  iOS wording: agri-saas `messages/bg.json` has none for P3.4/P3.9. The code
  maps to a Bulgarian `UserMessage` in case an older payload trips it. The
  409 reload (`FarmProfileRebase`) takes the stored ЕИК and never carries a
  draft one into the body.
- **Verification state is shown** (agri-saas#1355, client since
  2026-10-07). `FarmProfile.eikVerification` is `NONE | PENDING | VERIFIED |
  DISPUTED`, read-only and derived on the GET from the farm's own claims,
  precedence VERIFIED > PENDING > DISPUTED (`deriveEikVerification`, read
  in the usecase, not taken from the summary). Beside the read-only ЕИК on
  the page and in the editor (`EikStatus`): NONE «Непроверен», PENDING «В
  процес на проверка», VERIFIED «Проверен» with a tick, DISPUTED «Не съвпада
  със съществуващ запис — свържете се с екипа на Agrent.» — iOS wording,
  `bg.json` has none; DISPUTED is `warning`, never `error`, and a test holds
  it free of accusatory words, as the spec demands. Decoded leniently:
  absent, null or an unknown value shows nothing. NONE without a number
  shows nothing; PENDING/DISPUTED show with or without one, since `eik` is
  written only at verification. ~~**Server gap:** the PUT answered
  `project(row)` without the derived status, so its response always said
  `NONE`, and the store kept the status it held before the save —
  agri-saas#1358.~~ **Closed** by agri-saas #1375 (live 2026-10-08): the
  PUT derives the status as the GET does, and the store shows it as sent
  (agrent-ios#172). Checked in the deployed code and the server's own
  test, not by a live save — that would be a production write.
- **`admin.manage` on GET and PUT** — OWNER and ADMIN. The edit action shows
  only over a profile the GET returned.
- **The response can differ from the request** (trim, `sanitizePlainText`,
  grain de-duplication, Decimal(12,3) rounding), so the screen shows what the
  server returned and says what moved.
- **A negative `sizeHa` is a 400** from zod, not a stored null as the summary
  says — the usecase's null branch is unreachable over HTTP.
- **Optimistic lock** (agri-saas#1184, client since 2026-10-01). GET
  returns `version` (0 = no row yet; `If-Match: 0` creates). The save sends
  `If-Match: <version the sheet opened on>` as a bare integer — carried on
  the built body, not read from the store, so a refresh behind the sheet
  cannot lend it a newer version. A 409 `STALE_DATA` (versions nested under
  `error.details`) is never a save and never retried: the sheet says the
  profile was changed by someone else and offers «Презареди», which
  re-reads and re-applies the farmer's edits over the new profile, naming
  any field both people changed (`FarmProfileRebase`). The response's
  version is the next save's `If-Match`. `version` is decoded as optional:
  a server without the lock is saved unguarded, as the route documents for
  an absent header. The former "last write wins" limit is gone.

iOS-only, on purpose: ЕГН masked with a reveal in view and edit (#110); an
unparseable size refused instead of sent as null (the web's null clears it);
a privacy cover in the app switcher on the profile screens.

### Members — their own page since 2026-10-01

Owner's request: Админ is now an index of three rows — «Стопанство» (the
profile), «Долна лента», «Потребители» (with a count). The member list moved
unchanged to its own pushed page.

### Matched — pending invitations, and the ones that never arrived (#365, 2026-10-20)

Членове listed only memberships, so an invitation sent by email to someone
without an account didn't appear until they accepted it. It now opens with
**«Покани»**, from `?view=invites` (agri-saas `PendingInvite`):
- **Each row:** the address, the role and the last day.
- **Not delivered:** **«Поканата не е доставена»**, with the date it was learned, when the server's `inviteDelivery` is set (agri-saas #2084). Every token, known or not, counts.
- **Pending isn't delivered:** `null` means nothing came back. Only invitations sent from 2026-10-20 can be joined to a bounce, and the section's note says so.
- **Network only:** the rows carry addresses, as the members do.

### Профил — every role, since 2026-10-06 (agri-saas#1193 P2.8)

Web `/account` (P2.7: «Вашият акаунт», sections «Профил» and «Сигурност»,
works with zero farms) · iOS `ProfileView`, pushed from the Админ account
card (one `AccountCard`), for every role.

- Shown: the picture or initials, the name, the email — what `/api/auth/me`
  sends — and «Изход», behind a confirmation (`SignOutConfirmation`).
- **Differs from the web on purpose (owner, 2026-10-07):** the app menu has
  no «Профил» or «Изход» rows; the web's user menu keeps both. On iOS the
  menu's «Админ», in a section of its own where they were, is the way to
  both. Админ draws the account row for every role and in every state: above
  «Нямате достъп» for a reader, and as a plain «Профил» row before `/me`
  answers. `UserMessage`'s session-expired text says where Изход is now.
- **The picture (#333, agri-saas #1903/#1951):** «Качване на снимка» /
  «Смяна на снимката» and «Премахване» under the card, the web's words. As
  on the web, a pick uploads at once and removal asks nothing. The web makes
  a 256×256 WebP in its canvas; iOS can't encode WebP, so the phone makes a
  256×256 JPEG the same way: orientation applied, centre cover-crop, pixels
  only. The server takes JPEG or WebP and re-encodes either (owner,
  2026-10-16: no HEIC, so a camera HEIC is converted on the phone). No EXIF
  or GPS leaves the phone. The upload is tens of kilobytes. The card shows
  the JPEG it sent: the serve URL is the same for every upload, so a refetch
  could only show the same picture. A picture changed on the web shows the
  next time the card appears, at most a minute later: the card asks again
  with the server's ETag, and an unchanged picture costs a bodyless 304
  (#345, agri-saas #1958). The server's refusals are said in its
  own Bulgarian; the phone words only its own two failures (a photo the
  library couldn't hand over, a file that isn't a picture).
- Not ported, and why: name editing (`PATCH /api/account/profile`) is route
  code absent from openapi.json, a follow-up once documented. «Сигурност»
  (password change) is for credential accounts; this app signs in through the
  browser. The web's sound/haptics preferences are device-local web settings.

**Unverified (the picture):** no picture has been uploaded or removed from
this app. The first real upload is the owner's, from the phone, once
agri-saas #1951 is live.

### «Цени» — the superuser's daily prices (#258, owner 2026-10-10)

The owner's fallback for the market feeds: a superuser types the day's prices
and they stand for every farm until cleared, after a current ZarnoBorsa
price and before every other feed. Server: agri-saas
#1587 (contract), built in #1618 (live e4f567145, 2026-10-11).

**iOS:**
- **Offered only** on the platform farm, to its owner or an admin: the farm
  row's `isPlatform` (absent means false) and `role`. Every route still
  enforces its own gate and answers 404 elsewhere.
- **The form** reads `GET …/admin/market-prices/overrides`: per commodity, the
  typed price, the feed's, and whether a feed exists at all (`apiFeed: none`
  is said apart from `api: null`). The unit to type in is the row's
  `entryUnit` (EUR/t; diesel EUR/l), never a phone copy.
- **Saving** sends the day, all or nothing (`{date, prices, clientMutationId}`);
  the server takes no unit from the phone. A retry is safe because each price
  upserts on its series and date. Clearing is per commodity, and clearing
  nothing is not an error.
- **Табло and Тенденции** show one price per crop, chosen as the web's
  calculator chooses it (owner, 2026-12-26; `PriceChoice`): ZarnoBorsa's
  Bulgarian EXW while it is at most seven days old, then the typed series
  (`source: "platform"`) across unit groups, then the best feed. `inUse` on the
  form's row says when a typed price waits behind ZarnoBorsa.

**Unverified:** no price has been typed from the app. Nothing can be until
the owner creates the platform farm and `PLATFORM_TENANT_SLUG` names it; the
owner makes the first entry. The web console is agri-saas's.

### «Публичен профил» (#323, owner 2026-10-15)

**The phone and the web each have an editor.** The owner chose to build the
phone's now, behind the flag. The web's is agri-saas #1815, shipped in
#1895 and extended in #1930, #1933 and #1939. Both clients write the same
draft, so a field saved on one shows on the other.

- **Where:** Админ → «Публичен профил», right after «Стопанство». Shown
  only when `social.public-profile` is on for the person. The server
  answers 404 on every P6 route while the flag is off (agri-saas #1888),
  and it's off by default.
- **What:** the page's facts read-only, «Редактирай» for name, tagline,
  «За стопанството», oblast and crops, and the web address. A save sends
  only the changed fields (left out is untouched, `null` clears). The
  address is the server's normalised one; when it's taken, the server's
  suggestions are buttons. A published page can be shared (the web share
  kit's URL, agri-saas #1885), opened and withdrawn. Renaming a published
  address asks first.
- **What the page withholds (agri-saas #1933):** «Показва се публично», a
  switch for each of tagline, «За стопанството», oblast and crops, ON
  meaning visible, as on the web. Each switch saves at once and sends only
  its own flag. The text stays stored, so switching a field back on needs
  no retyping. A hidden fact is marked «Не се показва публично» in «Какво
  показва страницата», and said so to VoiceOver. The name and the address
  have no switch: a published page needs both.
- **The A6 card (P6.7, agri-saas #1910):** a published page offers
  «Карта за печат (A6)». It's the server's PDF (name, address, QR code),
  opened in Quick Look to print or share, and deleted when Quick Look
  closes. The phone draws no QR of its own: the server keeps one encoder,
  so a printed code and an on-screen one can't differ. The server refuses
  the card for a page that isn't published, and the phone says why.
- **Publishing, with the web's consent (owner):** «Публикувай» asks for
  consent to the web's text first: agri-saas #1895, version v2 (v2 is the
  owner's review of v1). The phone holds that text word for word, pinned
  by a hash in the tests. The farm agrees with a switch, and the button
  stays disabled until it's on. The phone then records consent and
  publishes, as two calls in that order, as the web does. If publishing
  is then refused, the consent stands and the page stays private. A farm
  that already agreed to v2 publishes straight away. One that agreed to
  another version is told the text changed and asked again. When the web
  moves to v3, the phone's copy follows: text and version together.
  Taking the page down never asks.
- **Oblast:** one of the 28 Bulgarian names the server uses for regions
  (`BulgarianRegion.names`), the form its tests and farm search use
  («Добрич»). The web's editor takes free text instead (up to 80
  characters), and the directory ignores only case (agri-saas #2069). So
  a farm that types «добрич» on the web is found by the phone's «Добрич»
  filter, but one that types «Добричка» is not. Raised on agri-saas
  #1909 (2026-10-16); the fix is the web's, tracked in agri-saas #2068.
- **Not on the phone:** `indexable` (the search-engine toggle, agri-saas
  #1873) and the web's live preview (agri-saas #1939, which renders the
  real page's markup from unsaved edits). Neither was in the owner's choice.
  On the phone, «Какво показва страницата» lists the facts as they'll
  appear, and a published page opens in the app.
- **Admin data, so not cached:** the draft is read on every open, and with
  no signal the page says it couldn't load.

**Unverified:** nothing has been saved, claimed, consented to, published or
withdrawn from this app, and no card has been printed. The flag is off,
and the first real write is the owner's.

### Ahead of the web — «Ферми», the farm directory (#323, owner 2026-10-15)

**The phone lists the published farms; the web has no directory screen.**
The server's directory is `GET /api/public/farms` (P6.8, agri-saas #1817,
live since 12.31.0). It's anonymous and behind the same flag.

- **Where (owner, 2026-10-24):** in Борса's one search, «Култура, регион или
  ферма». The separate «Ферми» screen behind a bar button is gone. The farms
  the search finds sit in a «Ферми» section above the listings, and under
  the map in the map view. With nothing typed and no oblast chosen there is
  no farm section. It only searches while `social.public-profile` is on.
- **Narrowed by the board's own filters (owner):** the directory's `q`
  matches only a farm's name, so the typed text is read first
  (`BoardFarmSearch`):
  - a crop («пшеница», `wheat`, a unique prefix) goes as `crop=`;
  - an oblast goes as `oblast=`;
  - anything else goes as `q=`.

  The oblasti tapped on the map narrow the farms too. The directory takes
  one, so it's one request per oblast, merged. The «Ферми» screen's own
  oblast and crop menus went with it.
- **A farm opens as its web page (owner):** `/f/{handle}` in Safari's view
  inside the app. The server has no JSON read of one farm's page, so a
  native screen would have had no description.
- **At most 50, no paging:** the server's bound. A full answer says to
  narrow the search.
- **Not cached:** a farm that withdraws leaves the directory at once.

**Unverified:** no published farm has been listed. The flag is off and no
farm can publish yet (consent, above).

### «Публикувай от името на стопанството» on a listing (#336, agri-saas #1922)

**A listing can be published as the farm, as on the web.** The server
stores only the choice. The farm's verified name and address are read live
on every read (`farmHandle`), so a farm that renames its address or takes
its page down changes every attributed listing at once.

- **«Нова обява»:** the switch, with the web's footer word for word, sent as
  `publishAsFarm: true` only when on. It's always enabled, as on the web:
  whether the farm's page is public takes an admin-only read, and the
  server accepts the choice either way.
- **A listing's page:** an attributed listing shows «Страницата на
  стопанството» under the seller, opening `/f/{handle}` in the in-app
  browser, as «Ферми» does.
- **Behind `social.public-profile` on the phone, unlike the web:** `/f/`
  answers only while the flag is on (it's checked server-wide), so outside
  it the switch can't attribute anything and the link wouldn't open. The
  web offers the switch to everyone: agri-saas #1929.

**Unverified:** no listing has been posted from the phone (the owner makes
the first send), and no attributed listing has been seen on the real server.

### Haptics — since 2026-10-06 (agri-saas#1193 P2.8)

Web `src/lib/haptics.ts` (Vibration API; Android browsers only — iOS Safari
has none) · iOS `WriteFeedback` in `Agrent/Design/Haptics.swift`, the one
caller of `.sensoryFeedback`.

- The web fires on ACTION COMPLETION: a field-operation parcel line marked
  (DONE `success`, skip/reopen `tap`, failure `error`), a journal photo
  uploaded (`success` / `error`, `tap` on the shutter), a write queued
  offline (`tap`), and `tap` when a pull-to-refresh triggers. No picker or
  segment ticks, nothing on navigation.
- iOS keeps two words: `.success` for the person's write landing (or, for a
  field operation, kept on the device to send), `.warning` for it refused
  with the screen saying what to do. Five sites: a field operation saved or
  kept, a task status changed, a message sent, the farm profile saved, and
  — since 2026-10-07 (#138) — a parcel line marked: «Готово» `.success`,
  a refusal or a conflict `.warning`, skip and reopen nothing (the web's
  `tap`). The other writes close onto a list showing the new row; each is a
  one-line addition if wanted. `HapticSiteTests` lists the sites exactly.
- Never from the app's own work: polls, refreshes, cache revalidation and
  the outbox drain record nothing. The pull-to-refresh tick comes from the
  system's refresh control, not from this.
- Not ported: the web's «Звук и вибрация» card (`FeedbackPrefsCard`:
  «Звук при успех», «Тактилна обратна връзка») is browser localStorage with
  no API, and the web also gates haptics on
  reduced motion. iOS's System Haptics setting governs instead; an in-app
  switch is a follow-up only if the preference ever reaches the server.

---

## Risk by parcel

### Divergence — one «Застраховай», bottom right; «История» works (#386, owner 2026-10-21)

- **One way to ask:** the screen's «Застраховай», the navigation bar's rightmost item since 2026-11-06 (floating at the bottom before). It opens the enquiry form with no parcel chosen, and the person picks it there. The per-row «Запитай за оферта» / «Запитай отново» is removed. A row still shows «Изпраща се…» while an ask is out, and «Заявено запитване» once one was made.
- **The floating button moved** from bottom-left to bottom-right, where Задачи's + was. The risk page is its only user. **2026-11-01, owner: back to the bottom LEFT, with Задачи's +,** because the assistant's button (#483) holds the bottom right on every screen and the two overlapped.
- **2026-11-06, owner: to the top right,** with every screen's create action (`ScreenAction`).
- **«История» on a row opens the parcel's history.** It did nothing before, because the button read `pushRoute` from outside the stack it pushes onto.

### The enquiry form's words (owner 2026-10-26, the web too)

- **«Застрахователна сума»** is the sum's visible title. It showed only «0 €».
- **«Вноски»** is written above the 1–4 segmented picker, which shows no title of its own.
- **No «Запитването не може да бъде оттеглено.»** The owner dropped the sentence, on the web as well; they confirm that to agri-saas themselves. A repeat ask on the same parcel still says «За този парцел вече има запитване. Това ще изпрати ново.»
- **Where the enquiry goes (owner, 2026-11-20, the web too):** the form's last footer says «Запитването отива първо при Agrent като регистриран застрахователен агент, а оттам при нашия партньор agrozastrahovane.bg, който ще се свърже с Вас.» The server mails only the operator's address, so the hand-over to the partner is Agrent's. The web says the same in `ag.risk.ask.description` and the privacy notice (agri-saas).

### The enquiry form asks by the insurer's own rules (owner 2026-12-27, the web too)

- **Why:** the owner asked for everything agrozastrahovane.bg covers. The form offered five crops, and hail, drought and frost each by itself, which the insurer doesn't sell.
- **What it asks now:** «Култура» (every crop in the insurer's General Conditions of 1 August 2026), «Кога е сята» where both are possible, «Рискове» with hail always in, and «Самоучастие». They show with «Изчисли премия» off as well.
- **The rules are the server's** (`GET /insurance/products`: `groups`, `seasons[].covers`, `always`, `covers`, `deductibles`, `about`). The phone knows none: which risk a crop can have, what goes only together, and the last day to ask all come from there. An answer without them leaves the form as it was.
- **A past day is said and doesn't block.** The enquiry goes to a person, who answers for the next harvest.
- **With no calculation the choice goes in the message,** because the server takes it as fields only inside `quote`.
- **The tariff is provisional, and the form says so.** The insurer publishes none.
- **Unverified on a phone:** no build here opened the new sections. Nothing was sent: a real enquiry emails the operator.
- **State aid for the premium (owner, 2026-12-27, the web too):** under the estimate, what the state gives back at most: the smaller of 70% of the premium without tax and 38,65 € a hectare (Наредба № 2 от 2025 г.). The rule, the crops it covers and its texts come from the server (`stateAid`, `products[].aid`); a crop with no `aid` gets a sentence and no sum, and so does a policy with fire in it (owner, 2026-12-28). The premium of an offer can be typed in, and is never sent. An answer without the rule shows no section. Not seen on a phone.

### «Ортофотокарта» replaces «Схема» (#458, owner 2026-10-27)

- **Why:** «Схема» drew each parcel as a square at its centroid, five times life, so neighbours overlapped. The owner asked for an ортофотокарта instead, as farmers know it from ДФЗ.
- **What it is:** the third map mode draws the МЗХ orthophoto (25 cm, the newest of 2023–2025 for the area) in place of Apple's imagery. Over it are the parcels' true outlines and names, and the Ministry's physical blocks (ФБ) as thin light outlines with their numbers. The footer reads «Ортофото: МЗХ, заснемане <date>». True size can't overlap. MapKit hides a colliding label, a block's number before a parcel's name.
- **Blocks:** in view when zoomed in (≤ 0.12°). Zoomed out, the farm's own blocks, up to a 0.3° holding. Further out, none, and the footer says to zoom in.
- **Offline:** tiles fail to the schematic's plain ground (#6E6A52), and the outlines stay.
- **Through agri-saas only.** The source is HTTP-only, so the server proxies it over HTTPS (`/api/t/{slug}/ortho/{tiles,coverage,blocks}`, proposed 2026-10-27, not yet built), with no ATS exception on the phone.
- **Licence:** МЗХ publishes none. The owner asks МЗХ in writing. TestFlight now, the App Store only once they agree.
- **Behind the server's switch `agro.orthophoto`** (owner, 2026-10-27). It's on for the owner's farm and testers and off for everyone else. Off, the button cycles «Точни очертания» and «Опростена» only, and a saved «Ортофотокарта» opens on the default. Other features can reach the App Store meanwhile, and when МЗХ agrees the switch goes on with no app update. Offline the switches read off (#145), and the map then has its first two modes.
- **A saved «Схема» preference** opens on the default, «Точни очертания».

## «Известия» (#471)

### Matched: the web's bell, on the phone (owner 2026-10-30)

- **Why:** 13 of the server's 16 notification producers write only to the bell and never push (agri-saas #2510): a buyer's inquiry on Борса, low stock, lease and contract dates, disease risk. With no list on the phone they reached an iPhone nowhere. The owner chose both remedies: this list, and pushes for a shortlist backend 1 drafts.
- **«Известия» is in the menu with the unread count**, «Известия (2)» as Борса's row has, and choosable for the bar with a badge. The count refreshes on return to the app.
- **The list** is the server's 50 newest, as the server rendered them in the person's language. The phone composes nothing from `type`. A read of exactly 50 says «Показани са последните 50 известия.», since the cap is silent.
- **Tapping a row** marks it read (`PUT`, empty body) and opens what the app can show from its `linkUrl` (`PushLink`): a task, a Борса conversation (`/t/{slug}/exchange/threads/{id}`, #473), a block's map from an agro warning (`/t/{slug}/locations/{id}`, #475, found in the farm's cached list of blocks), or a listing from a new interest or inquiry (`…/my-interests#listing-{id}` and `my-listings#…`, read live by id, #475). Pushes open the same. `field-operation.ts`'s unprefixed `/farm-tasks/{id}` resolves against the list's own farm, in the list only, never for a push, as a guess there could open another farm's task (agri-saas #2512 is normalising it). Other rows are only marked read: leases, inventory and listings by id have no screen yet.
- **An absolute `https` link** (#488, agri-saas #2512's third shape, written by a farm's own automation rule) opens in Safari's view inside the app, as a farm's public page does, and the row shows Safari's box-and-arrow instead of the chevron, with the VoiceOver hint «Отваря страница извън приложението.». One on `app.agrent.bg` itself is read as its path first, so a rule that wrote a task's whole address opens the task. https only: `http`, `javascript:`, `mailto:`, the app's own scheme and an address carrying a user or password (`https://app.agrent.bg@…`, where the host is not what it reads as) open nothing. Pushes are unchanged: a push's `link` is a path.
- **Not for a MECHANISATOR yet:** `notifications` is outside the operator allowlist, as raised on #2510. Their task pushes reach them.
- **Never cached on disk:** rows name people.

## «Документи» (#468)

### Matched to the owner's design, server pending (owner 2026-10-30)

- **The farm's library**, in the menu by default and choosable for the bar (`/documents`). Not for a MECHANISATOR: it will hold lease contracts naming third parties. READER and AUDITOR view; OWNER, ADMIN and writers upload; OWNER and ADMIN change the settings.
- **Upload at the top** (Files, Photos, scan), plus **a camera button at the top right** that opens VisionKit's scanner straight away. The pages become one PDF on the phone, each scaled to 2000 px as JPEG. Where there's no scanner, the button takes a plain photo. A scan asks for its name, prefilled «Сканиран документ 30 октомври».
- **The preview is Quick Look with its share button.** The bytes sit in a temporary file only while it is open.
- **«Копие в Google Drive»** copies one way into an «Agrent» folder. Turning it on for a farm with no Google account opens Google's consent and returns to `bg.agrent.app://integrations/google`, the native variant of #2495 step 6. Turning it off stops new copies and keeps the connection.
- **«Срок на съхранение»:** 3 months, 6 months, 1 year (default), 2 years, 5 years, «Без срок». A change applies to new uploads only, and each row says «Изтича на …».
- **The warning before an upload** appears when nothing would be kept: Drive off or not connected, and a period other than «Без срок».
- **Tombstones:** «Само в Google Drive» (expired, with a copy), «Изтекъл срок на …» (expired, without one), and «Изтрит документ» / «Изтрит на … от …» (deleted by hand, name cleared).
- **Delete** works as on Задачи: swipe, the question, five seconds of «Отмени».
- **Never cached on disk:** names can name third parties.

Built against agri-saas #2495's agreed shapes. The routes sit on `pendingServerRoutes`, and the PR stays a draft until they're live.

## A mechanisator's one screen (#465)

### Divergence: one screen instead of tabs (owner 2026-10-29)

- **No bar for a MECHANISATOR.** The app opens on «Моите задачи». The farm's map is on top, every block's parcels fitted to the farm, with a gold number on each parcel that has the person's current tasks. Their current tasks are listed under it, then every parcel with its count. Every other role keeps its tabs. The menu keeps Риск and Админ.
- **Assigned to me.** The list is `GET /farm-tasks` with no query, the caller's FARM_TASK and FIELD_OPERATION queue. Finished and cancelled tasks are left out. A parcel's screen still shows all its tasks.
- **The numbers** come from each queue row's `parcelIds` (agri-saas #2476). A queue cached before the field still reads `/tasks/{id}/parcels` per task.
- **A parcel** opens its screen as from Блокове: risk, «Задачи», «Коментари» and history.
- **«Коментари»** (owner: both kinds) is on every parcel's screen, as part of its history: comments on the parcel's tasks and each closed task's closing note, newest first, from `GET /agro/parcels/{parcelId}/comments`. A row opens its task. A closing note names no one, as the server doesn't record who wrote it (2026-10-29).
- **The parcels list** is the way into a parcel without the map, for VoiceOver, Voice Control and Switch Control, and for a field too small to hit at the farm's zoom.

## «Начало» and the bar (#714)

### Divergence — «Начало» first, «Задачи» in the menu, on the phone only (owner, 2026-12-03)

- **The name.** `/dashboard` is «Начало» on the phone: the tab, the menu, «Долна лента», the screen's title, the block picker, the location question («За времето на «Начало»…») and the App Store texts. The path did not change: saved bars on both clients use it. The web keeps «Табло».
  - **Not done here:** the web's privacy text still names the phone's «Табло» (`privacy.collectWeatherPlace` in agri-saas `messages/bg/app.json`). It is legal copy, so it is a server follow-up.
- **The bar.** For everyone but a mechanisator, the phone draws «Начало», then the stored order without `/dashboard` and `/farm-tasks`, filtered as before, up to five (`AppSurface.phoneBar`).
  - Never chosen: Начало, Дневник, Калкулатор, Борса, Карта.
  - An order of only `/dashboard` or `/farm-tasks` draws «Начало» alone, as the web draws fewer than five. An order the phone cannot draw at all still gets the default.
- **«Задачи»** is a menu row under «Стопанство», never on the bar.
- **«Долна лента»** shows «Начало» fixed first, with «Винаги първо»: no minus, no handle, no «Премести». It does not offer «Задачи». «Запази» stays off while nothing but «Начало» is chosen, so the phone still never writes `[]`.
  - **It shows the bar a save would draw**, after every change (`BottomTabsStore.arrangement`). A stored order can hold more screens than the phone's five show: a bar arranged on the web, or a five-tab bar saved on the phone before «Начало» took a place. Those keep their places on a save, so removing a tab brings the next of them up into the phone's bar. The list shows it at once, before «Запази», with a line naming what the web's bar still holds.
  - Example: `[/journal, /grain/calculator, /exchange, /locations, /documents]` shows Начало, Дневник, Калкулатор, Борса, Карта, with Документи «В менюто». Removing Карта brings Документи up in the list, and the save writes `[/journal, /grain/calculator, /exchange, /documents]`. Removing Документи too drops it: the person removed it from a bar they saw.
  - **«Запази» with nothing changed writes nothing** and just closes. For an account that never arranged its bar, the save would otherwise give the web's bar the phone's default.
- **Where the app opens.** On «Начало» at every cold start and every farm switch, also when `/me` answers late: until a tab is chosen, every bar the router adopts lands on «Начало» (`AppRouter`). Back from the background it keeps the last tab.
- **A save from the phone keeps the web's bar** (`BottomTabsStore.savedOrder`). The person's arrangement fills the order. Every stored id the phone did not show goes back at its previous index: `/farm-tasks`, `/dashboard`, ids the phone does not know, and a choice past the phone's five.
  - Example: `[/dashboard, /farm-tasks, /locations, /journal, /exchange]`, Карта and Дневник swapped on the phone → `[/dashboard, /farm-tasks, /journal, /locations, /exchange]`.
  - Never chosen: the web draws its default, so the save merges into that (`BottomTabsStore.webDefault`, a copy of the web's `DEFAULT_BOTTOM_TAB_SUFFIXES`). `/farm-tasks` stays second. The phone's four take the next places, so the web, which shows five, may lose its fifth (Карта, by default).
  - `/dashboard` is never added to a web bar that had none. At most the server's twelve ids.
- **The notifications card** is also at the top of «Начало» until the person answers or closes it. One state with «Задачи»'s card (`PushPermission`): an answer on either hides both.
- **The location question** on «Начало» is unchanged: asked when the screen appears, so a new account meets it on its first screen.
- **Mechanisators:** unchanged. Their one screen, no «Начало», a menu of Риск and Админ.
- **Server:** nothing to deploy. agri-saas `docs/bottom-tab-order.md` does not yet describe the phone's pin or its save (a note for backend 1).
- **The assistant's links** to a screen in the menu are offered and followed, as those to the bar are (`AssistantSheet.followable`): «Задачи» opens as the menu opens it. Either opens at its root, as a link to a page means. Before #714 only bar screens were, and «Задачи» was one.
- **Owner question (open):** an account that never arranged its bar and makes a real first change on the phone. The save merges into the web's default, so the web, which shows five, may lose its fifth (Карта, by default). Is that acceptable, or should the first save keep the web's five and only add the phone's choices after them?

### Matched — a notification lands where it can be seen (#714)

The owner's rule (2026-12-03): open it in the open sheet, or close the open sheet first and then open it. `AppRouter.open`:
- **Nothing over the bar:** on its tab, as before; or its screen opened as the menu opens it, with the route on top (a task opens «Задачи» with the task; the quiet-hours summary opens «Известия»); or, for a mechanisator, on their one screen, as before.
- **Its own screen is up as a sheet** («Задачи» opened from the menu, for a task): on it, as the only screen pushed. Whatever is over it (the assistant, Админ) is closed.
- **Other sheets are up** (Админ, «Машини», «Вдъхновение», the assistant, «Документи», «Канали», a calendar, the weather): closed first, and the route opens once they have gone. A task is never pushed onto another screen's sheet.
  - A sheet may be closed this way when its way out is «Затвори»: nothing is lost there that a tap cannot open again. Each says so to the router while it is up: through its `RoutedStack` at a menu sheet's root, or `closesForRoutes()`. `RoutedStackTests` holds every sheet of the menu, and every sheet with «Затвори», to one or the other.
- **A form, a question or a picker is up** («Нова задача», «Нов запис», a confirmation, the photo picker): never closed, since closing a form loses what was typed. The route waits, and opens as soon as the person leaves it. A form over «Задачи» then shows the task on «Задачи»; a form over Админ closes Админ for it once the form is gone. The router knows such a sheet is up because UIKit counts more presentations than have told it they may be closed (`PresentedSheets`), and looks again every quarter of a second while one is.
  - **Owner question (open):** should a notification close a form and lose what was typed in it, to open at once? Until the owner says, it waits.
- **The assistant's links** go the same way: the router closes the assistant first, and opens the link once it has gone. Before, the assistant closed itself and the link's sheet was presented while it was still closing, a path nothing checked.
- **Checked on a simulator** (A11yShots): a task's link delivered while Админ is up closes Админ and opens «Задачи» with the task; delivered while «Нова задача» is up, it waits until «Отказ» and then opens on «Задачи», with what was typed intact. A DEBUG-only seam hands the link to the app each time it comes back from Home (`UITestSeam.linkOnReturnPrefix`), as a person taps a banner.
- **Known gap, not the router's (#722):** a form inside a sheet the ☰ menu opened loses what was typed when the app goes to the background, with no notification involved. Since #714 that includes «Нова задача». The same form in the router's own menu sheet keeps it, so the loss follows the menu's presentation from its toolbar item.

### Retired — the bottom-bar trial (agri-saas ADR 0003, retired by agri-saas #3745; owner ruling 2026-12-21)

The two-layout trial behind `nav.hub-trial` is over and its phone mirror is gone: the layouts, the four `/hubs/*` surfaces, the switch on Профил and `PUT /api/account/nav-trial` (retired on the server, 404). The bar is the saved `bottomTabOrder` again, as before the trial. `/me` still sends `user.navTrialLayout`, always null, until the server drops it once a build without the mirror has shipped; the phone no longer reads it.

## «Начало»'s blocks (#715)

### Built — two of P10.4's blocks on «Дом» (owner ruling 2026-12-21; agri-saas #3753)

- **One read, a state per block:** `GET /dashboard/home` (`HomeBlocksAPI`) answers «Чакат отговор» and «Активни теми». Each block has its own `state`:
  - a block draws only when it is `ok` and has rows (owner, 2026-12-22): empty, `off` or `unavailable`, it is hidden, title and all. The web says «nothing here» instead;
  - a state this build doesn't know reads as `unavailable`.
- **No prices or today on the farm.** The ruling's other two were dropped, and the server no longer sends them: «Дом» already has «Цени на моите култури» (opening «Тенденции») and «Моите задачи» in its default set, with «Последни записи» in the picker (coordinator, 2026-12-22, after the owner pointed it out; the owner may still want «Днес в стопанството» back). An answer from an older server that still carries them decodes past them.
- **Who is waiting:** each waiting item's optional `from` is `{displayName, farmName}`, the same identity a direct message's sender carries (`DmPersonIdentity`, #878) and never an id.
  - Named as #878 names a sender: «{name}, {farm}», whichever there is, or «Потребител» for neither.
  - Shown on its own line above the message, first in what VoiceOver reads, and as the opened conversation's title.
  - Missing `from` (an older server) or an unreadable one gives today's row with no name line; the row itself is never lost.
  - The web also stops listing people the caller has blocked. That's the server's filter, and the phone shows what it's sent.
- **Never on disk:** the answer holds direct messages, so it is read past `ResponseCache`, as the web keeps it out of its persistent store. If the whole read fails, neither block draws: a flag can switch either off, and «could not load» would advertise a feature the person may not have.
- **Where:** in the default set, «Чакат отговор» right after the news and «Активни теми» after the rainfall. Added once to every saved arrangement (`dashboard.homeBlocks2026`), each beside the blocks the person kept; a later removal is kept.
- **Links:** a waiting conversation opens the DM, the waiting block's title «Съобщения», a thread its post in the channel.
- **Not built:** followed farms (dropped by the ruling).

### Divergence — the newest notification on «Дом» (owner, 2026-12-30)

- **«Известия»** shows the newest notification alone, read or not, drawn and opened by the list's own row (`NotificationButton`): a tap marks it read and follows its link. The title opens «Известия». «Няма известия.» when there are none; the reason when the read fails.
- **One store** (`NotificationsStore`) for the block, the page and the badge. «Дом» asks it to read again; nothing is kept on disk.
- **Where:** in the default set, right after «Разходи» (owner, later the same day; builds 389 and 390 had it after «Чакат отговор»). Added once to every saved arrangement (`dashboard.notices2026`), as P10.4's two were, and moved once in the ones that had it higher (`dashboard.noticesUnderCosts2026`); a later removal or move is kept. The web's «Табло» has no «Разходи», so it is under the prices there.
- **Unverified:** written without Xcode, and not seen on a phone.

### Divergence — blocks the web's «Табло» does not have (owner, 2026-12-03)

- **The set.** «Начало» opens on, in this order: the news strip, «Времето», «Валежи», «Цени на моите култури», «Разходи», «Ново от МЗХ», «В страната», «Моите задачи». «Сателитно обобщение», «Последни записи», the task chart, «Ниски наличности» and «Постижения» are off and offered in the picker.
- **A one-time reset for everyone** (owner's choice over adding the new blocks to what people had): the first launch of this build replaces any saved arrangement with the set, once per phone (`dashboard.nachaloSet2026`). After that the arrangement is the person's own. Sign-out still forgets it, and the next person starts from the set. The two older one-time steps (#671's reset, #635's «В страната») are gone: this one overwrites whatever they did.
- **The picker** (the slider button at top right): «Показани» in their order, each with a handle to drag and a minus, then «Още блокове», each with a plus that adds it at the end. «Премести нагоре» and «Премести надолу» are named actions on each shown block, for Switch Control, Full Keyboard Access and VoiceOver, as on «Долна лента». A change is kept at once.
- **A block the person may not see is skipped**, never drawn empty and not offered in the picker. It stays in the stored order, as the bar keeps a screen a role lost (`DashboardBlock.isPermitted`).
- **The news strip.** One headline of the person's «Новини» feed: their topics, read as «Новини» reads them (`NewsStore`). It shows the newest ten, the next every 6 seconds. A tap opens the article in Safari, as «Новини» does. With Reduce Motion or VoiceOver on it does not turn: the newest headline stays, with «Следваща новина» beside it. VoiceOver reads the strip as «Новини», the headline, the source and the day, and hears the new headline after «Следваща новина». One line; up to four at the accessibility sizes. No feed, or a failed one, hides the strip.
  - **Unverified on a phone:** the turn, and its stop under VoiceOver and Reduce Motion. A unit test holds the rule and a source test holds its wiring to the two settings.
  - **Owner question (open):** Switch Control and Voice Control are not in the rule. Should the strip stand still for them too?
- **«Разходи».** This campaign, 1 October to 30 September, as «Дневник на стопанството» bounds it: the total in EUR, EUR per дка, «Разходи»'s graph by month across the campaign's twelve months, and its graph by type.
  - **Nothing new on the server.** The figures are `GET /grain/costs/summary` cut to the campaign's months, which cut it exactly. The land is «Калкулатор»'s: the «Площ» of «Общо за стопанството», from `GET /grain/calculator`. Both are read through those screens' own stores.
  - **EUR only.** An older cost in another currency is left out of the figures, and the block names its currency («Без разходите в BGN.»).
  - **Without land in the calculator** the block says «Няма засети площи, затова няма сума на дка.» That is likely most farms for now: when last measured, production had no seasons for the calculator to take an area from (`Tests/Fixtures/README.md`).
  - **Who sees it:** whoever «Калкулатор» is offered to, which is every role but a mechanisator (who has no «Начало»). A farm without the GRAIN module reads «Не е включено за това стопанство.» under the title, as «Последни записи» and «Ниски наличности» do for theirs; «Калкулатор» shows the server's refusal as its whole screen instead. A campaign with nothing recorded says so («Няма разходи за кампания 2026–2027.»).
  - **Owner question (open):** per дка of the calculator's land, which most farms do not have yet. Should it fall back to the parcels' area, which the price tiles already read?
- **«Ново от МЗХ».** `GET /mzh/documents?limit=5` (agri-saas #3308, live since 85bea10): the title, or the series' name when МЗХ's link had none; the series and the day it appeared; and the AI summary, when there is one, under «Обобщение от ИИ — проверете в документа». A tap opens the document in Safari: it is МЗХ's page. «Няма нови документи от МЗХ.» when there is none; «Документите от МЗХ не се заредиха.» and the reason when the read fails.
- **«В страната» and «Моите задачи»** are on by default and otherwise unchanged.
- **The web has none of this.** The web's «Табло» (agri-saas `dashboard/DashboardClient.tsx`) is fixed: the market price widget, the created and completed task chart, and the farm strip (the field briefing, recent journal entries, the person's tasks). It has no news strip, «Разходи», «Ново от МЗХ», «В страната», weather or rainfall, and nobody can arrange it. No server work here.
- **Checked on a simulator** (A11yShots `07-dashboard` to `07d-dashboard`, and `AS-1-home`): all eight blocks on synthetic fixtures, top to bottom.

### Every block opens something; charts read with a finger (#724, owner 2026-12-03)

- **Every chart in the app** is read the way Тенденции's price curve is: hold, then slide, and the point under the finger shows its value in a card; VoiceOver steps through the points by swiping up or down (`chartScrub`). `ChartScrubRatchetTests` fails on any `Chart` without it; the one exemption is «Калкулатор»'s bars by type, which carry their amounts already.
- **Temperature:** «Времето» on «Начало» shows the weather sheet's hourly curve (`TemperatureChart`), between «Сега» and the days.
- **News:** a tape running right to left, headline after headline with « * » between them; a tap opens the headline under the finger. With Reduce Motion, VoiceOver or Switch Control on it stands still on the newest headline with «Следваща новина», as before. It is one Core Animation run, not a redraw per frame, and stands still under the UI-test seam (XCUITest waits for an idle app).
- **Where each block leads:** its title is «Title ›», a button; a tap on the block does the same. Разходи → «Калкулатор»; Времето → the weather sheet; Цени → «Тенденции» on the tile's crop; В страната → «Тенденции»; Сателитно обобщение → «Риск»; Последни записи → «Дневник»; the task chart → «Задачи»; a task row → that task. Ниски наличности and Постижения have no screen and stay plain. A screen this person may not open leaves its block plain.
- **Ново от МЗХ:** the latest three, not five.
- **Web:** unchanged; «Табло» there keeps its own behaviour.

## «Намирате се в …»: the phone's place on the farm's maps (#492)

Owner, 2026-11-01: help mechanisators know where they stand on a field. **Phone only.** The position is drawn and compared on the phone and never sent, stored or logged (`DeviceLocation`). So App Privacy and `PrivacyInfo.xcprivacy` have no Location entry, because Apple counts data as collected only once it leaves the device. `PrivacyManifestTests.testTheDeviceLocationNeverLeavesThePhone` keeps the readers to the map files and checks that none of them has a way out.

- **Where:**
  - Блокове (all three modes, Ортофотокарта included);
  - the mechanisator's whole-farm map;
  - the «Нов запис» and «Нова задача» parcel maps and a recorded treatment's map (`TreatmentParcelMap`);
  - a task's parcels (`TaskParcelMap`, the dot only: it cannot pan).
- **Asked from a map, never at launch.** «Моето местоположение» sits above the target button. The first press asks "When In Use". Once allowed, a press centres on the phone, 400 m across. Once refused, a press explains, offers «Настройки» and never asks again. Before an answer, and after a refusal, every map is as it was.
- **«Намирате се в «…»»** at the top of the map while the phone stands in one of the map's parcels: the smaller where two overlap, as a tap resolves it. Only on a fix of 30 m or better, so it never guesses across a boundary. It is a separate element, so VoiceOver reads it although the map is a picture.
- **«Нов запис» ticks the parcel you stand in:** once per crop, only while nothing is chosen, so an untick stands. Said aloud: «Отбелязан е парцелът, в който се намирате: …».
- **The GPS runs only while such a map is on screen,** and the fix is forgotten when the last one closes.
- **Unverified on a device:** the system prompt's wording and the dot in a real field. Owner check on the next build.

## Diagnostics: Sentry (#494)

Owner, 2026-11-01: "Sentry, like the web". It is the app's only third-party code, pinned to the commit of sentry-cocoa 9.32.0. It reports to the same organisation as agri-saas, in its EU region (backend 1 measured `ingest.de.sentry.io`). The web's browser reporting was turned on the same day (agri-saas `NEXT_PUBLIC_SENTRY_DSN`).

- **What:** crashes, freezes of 2 s or more, watchdog terminations, Apple's MetricKit diagnostics, and a 2% sample of slow screens, as the web samples its traces.
- **Nothing personal:** no user, IP, device name, screenshot or view hierarchy. No request breadcrumbs, request spans, failed-request events or file I/O spans, whose addresses name the farm. No tap breadcrumbs: usage is #493's, on our own server. `CrashReporting.scrub` strips user, request and device name from every event, and drops any breadcrumb with an address or a screen title.
- **Declared** as Crash, Performance and Other Diagnostic Data: App Functionality, NOT linked, not tracking. That matches App Store Connect (#350).
- **Off unless the build carries a DSN.** Only TestFlight's archive does, from the `SENTRY_DSN` secret. Development, CI, the tests and A11yShots never report. The dSYM upload step runs after the TestFlight upload, never fails the run, and is skipped until `SENTRY_AUTH_TOKEN`, `SENTRY_ORG` and `SENTRY_PROJECT` are set.
- **Owner steps** (in #494): an iOS project in the web's Sentry organisation, an organisation auth token with `project:releases`, and four `gh secret set` commands run in their own Terminal.
- **Unverified:** a real crash reaching Sentry with readable stacks. That needs the secrets, then one TestFlight build.

### Explanations behind «ⓘ» (owner, 2026-12-26)

- «ⓘ» beside a title (`InfoToggle`) opens what explains the page: a source, a
  legal reference, how a figure is worked out. What the person must act on, an
  error, a warning, a price or a consent stays in sight.
- A parcel's «История» has it on the nitrate zone and the landscape elements.
  An expired zone order and a parcel at the zone's edge stay in sight.
- The zone's legend on the parcel's map is its own short dashed line until it
  is pressed. The website folds its explanations the same way since 2026-12-27
  (agri-saas #4019).
- Every other page the same evening: `InfoHeader` beside a section's title,
  `FoldedNote` where there is none. A text that only repeated its title is gone.
- **In sight on purpose**, though they read like explanations: what an empty
  area field writes in the diary, the duty to announce a spraying in ЕПОРД,
  «не го събирайте с платеното» on the stock, how long conversations are kept,
  the agronomic calendar's approximate dates, a slope's approximate figures,
  and beside «Изтегли за GPS» that the file does not stop the machine
  (agri-saas #4021).

### Калкулатор: «Субсидии», one folded line with the sum (owner, 2026-12-26, agri-saas #3996)

- The server's sums over the land from the parcels' boundaries, per crop. The
  redistributive payment is for the first 300 дка of the farm, shared between
  the crops by area. An estimate: in no net worth, value or margin.
- The website shows the same line since the same evening.

### Калкулатор: a subsidy leaves out parcels under 1 дка (2026-12-27, agri-saas #4014)

The server now says why a payment is for less than the crop's land: `shared`
(the first 300 дка of the farm) or `smallParcelsDca` (parcels under 1 дка). The
phone reads both and adds «Без … дка в парцели под 1 дка.»; an answer kept from
before has neither, and the old rule applies to it. The 2025 protein rate
(131,90 €/ха) comes with the server's figures: no rate is held here.

### Калкулатор «Всички»: each crop folded (owner, 2026-11-06)

Under «Всички» each crop is one line, folded when the page opens: its name in gold, its net value («—» where the server declined to value it, the reason inside) and how sure that is. A tap opens its figures; nothing is remembered between visits. One crop chosen in the dropdown is the whole page and stays open.

## Калкулатор «Разходи» by type (#500)

Owner, 2026-11-01: "expenses needs to be folded and clickable to unfold … a filter on types of expenses … graphs for all expenses and per expense". Each part was asked as a choice.

- **«Общо» folds the types** (owner, 2026-11-01: "folded into the General row with an expander"): the section opens on one line, the count and the sum. A tap shows the types, and a type shows its expenses.
- **Folded, one row per type:** «Торове, 2 записа, 4892,58 EUR», biggest first. A tap unfolds that type's expenses, newest first, and nothing else. Its own month graph was removed the same day: "These graphs are not needed - replace them with the actual rows of expenses". Swipe-to-delete (#481) works inside.
- **One currency, one code:** «EURO», «EUROS», «€» and a blank fold to EUR, by agri-saas `EURO_SPELLINGS` (`CostCurrency`). The owner's «Рента» read «13 343,40 EUR и 40,00 EURO». Nothing is converted: lev stays lev, summed apart. Not `canonicalCostCurrency`, which folds lev too, for a rollup that converts the amount at the peg (backend 1, 2026-11-02). No stored row was ever rewritten. The summary folds the spellings at read time since agri-saas #2710 (2026-11-02), lev kept apart; the phone's fold stays for a summary from before it and is a no-op after.
- **«Общо»** above: the count and the sum, per currency, never added across one.
- **Types, several at once, in a dropdown** (owner, 2026-11-01: the chips "need to be a dropdown"): each type is a tick, and the menu stays open while ticking. The label reads «Всички видове», one or two names, or «3 вида». They narrow the rows, «Общо» and the graphs; «Всички видове» clears.
- **«Разходи по месеци» has a month dropdown** (owner, same day), defaulting to «Всички месеци» with the stacked months. One month shows that month's spending per type, its total beside the dropdown. No note under the graphs: "the text at the bottom is not needed".
- **Graphs:** «Разходи по вид» (one bar per type, its amount at the end, when there is more than one type) and «Разходи по месеци» (one bar per month, split by type). EUR only, and a footer names a left-out currency. A type has one colour in both: the design system's six series colours biggest first, then the muted one as «Останали».
- **Months:** taken from the day the server stored (UTC), drawn at the phone's own midnight. Swift Charts places its month marks in local time, and a UTC-built axis labelled September «авг». Month names come from `BgDate.monthShort` («LLL»), because bg_BG's `.month(.abbreviated)` prints the number.
- **VoiceOver:** each graph is one element read as its figures; a type row reads as its name, count and sum, folded or unfolded.
- **Exact totals (#503):** every count and sum, «Общо» and both graphs come from `GET /grain/costs/summary` (agri-saas #2656), over the whole register: integer cents per (type, currency) and per (type, month, currency), added as integers and divided in `Decimal` only for display. The phone sums nothing from the list any more. The list still gives the rows a type unfolds to, and a type with more than the list's newest 500 says «Показани N от M разхода».
  - Months are the summary's `YYYY-MM`, drawn on the 1st at the phone's midnight. A string has no zone to misread.
  - A row swiped away and waiting out its «Отмени» is taken off the server's figures, so «Общо» agrees with the rows on screen. The list and the summary are shown in pairs (cached, then fresh), so the totals are never one read older than the rows.
  - If the summary cannot be read, the section shows the plain rows, newest first, and says the totals did not load. The rows are where a save is checked, so they never wait on the totals; no total is computed in their place.
- **Web too** (owner): backend 1 builds the same on the web's «Разходи».

## An activity's page of «Дневник на стопанството» (#516)

Owner, 2026-11-01: "This can not be printed" (a cultivation entry), and asked as a choice: "Print button on each entry". An activity's entry screen has «Дневник на стопанството» in its bar: `GET /journal/activities/{treatmentGroupId}/campaign-diary` (agri-saas #2700), the campaign register's renderer scoped to one handle, opened in Quick Look. Never the treatment's `farm-record`: that is Приложение 1, the БАБХ form, which has no row for a cultivation and prints it as a spray with empty columns (agri-saas #2697). The БАБХ pages stay on sprays and fertilising only (`isApplication && isInBabhRegister`). The same day, the server stopped listing the tasks behind a diary record in Задачи (`Task.treatmentGroupId`, all task reads).

## Usage visibility (#493)

Owner, 2026-11-01: "our server, per account". `POST /api/t/{tenantSlug}/usage-events` follows backend 1's frozen contract.

- **What is sent:** `screen_opened`, with a static surface, each time a surface's screen, the mechanisator's home or Профил appears. Also 25 action names, each noted where the write succeeds:
  - treatment, activity, correction, delete;
  - both diary PDFs;
  - cost saved and deleted, invoice scanned;
  - task created, closed and commented;
  - document uploaded and scanned, Drive copy;
  - listing created, edited, fulfilled and withdrawn, inquiry, message;
  - assistant asked and its entry opened;
  - notification opened;
  - `parcel_located`, when «Нов запис» ticks the parcel you stand in (#492).
- **Not sent:** «Меню» opening. SwiftUI's `Menu` has no open callback; the surface the menu opens is counted instead.
- **Nothing personal:** names and surfaces are closed enums, so no id, crop, parcel, position or typed text can reach a body. A test pins the body to `name`, `surface` and `at`. The server takes the user and farm from the session.
- **Never in the way:**
  - recorded only while `/me` resolves `usage.events` on for the person (default off; the owner switches it);
  - kept in memory only;
  - sent at 20 events, every 2 minutes, and on going to the background;
  - any non-2xx drops the batch, and a 403 or 404 stops sending for the session.
- **Whose:** each event keeps its farm and goes to that farm's path. Sign-out empties the queue.
- **Declared** as Product Interaction for Analytics, linked to the user, not tracking (#350). The server keeps it 90 days.

## Blocks (Блокове)

### A parcel's risk on its own screen (owner 2026-10-29)

- **«Риск» first:** Блокове → tap a parcel → its screen starts with «Риск». That's the parcel's reading exactly as Риск shows it (vegetation and moisture with their NDVI/NDMI averages, and when the satellite looked), drawn by the one shared `ParcelRiskReadings`. It stays above the archive's failure, as it's its own read. Not when opened from Риск, which has just shown it.
- **«Задачи» under it (#462):** a card with how many current tasks the parcel has and the newest one, opening its tasks in two tabs: «Текущи» and «Архив» (finished or cancelled; any other status, an unknown one included, is current). A row opens the task, as on Задачи. A capped list says so and isn't counted. A row is deleted as on Задачи (owner, 2026-10-30): swipe «Изтрий», the question, five seconds of «Отмени», through the one shared `taskRemoval`, offered only where the server's `mayDelete` allows.
- **The route:** agri-saas `GET /agro/parcels/{parcelId}/tasks` (owner approved 2026-10-29, built by backend 1): every task that names the parcel, by a PARCEL link or a field operation's line, once each, every status, newest first, the task list's `{rows, truncated}`. The split into the two tabs is the phone's, by status. A link filter on `/tasks` would have missed field operations.

### Ahead of the web — search by number on a block's map (#711, owner 2026-12-03)

The web has none: its «Намери моето поле» only steps through the parcels.

- **Where:** a magnifier in the map's empty top-right corner, in all three modes, «Ортофотокарта» included. Not in the bar: it is full, and a long block name would be cut. The field opens above the map. What was found, and what was not, is listed under the map, first in the list. A row takes the camera to its result.
- **Typing:** one number or many. A new line, a space, «;» and «,» separate them. A whole ЕКАТТЕ.масив.имот, with dots or with commas, is taken out first, so «00000,12,34» from a Bulgarian keypad is one number. Pasted lines stay apart («; »), and only Return searches. Each number counts once, in the order typed. The numbers live in the screen's state, never in AppStorage, which a sign-out keeps.
- **The farm, every block, cache first, so it works offline.** Matched as the assistant matches (agri-saas `assistant/place.ts`): the cadastral number with spaces removed, the «Поле №» and the nickname, each whole. Only when none of them hits does a part of the «Поле №» or of the nickname count, never a part of the cadastral number. Leading zeros count. **Differences from the assistant, on purpose:** a space separates numbers, so a nickname of several words is found by one of its words; a filler word typed alone («имот», «блок») that finds nothing is passed over; «№», quotes and a final full stop are dropped; where the assistant asks which one, the map shows all of them; and a typed WHOLE number (five digits and two parts or more) is matched whole only, never as a part of a «Поле №»: «00000.8360.72» is another parcel than «00000.8360.729», so it goes to the national cadastre instead. The assistant, with no cadastre to ask, takes the part.
- **Any parcel in Bulgaria:** a full number the farm does not have goes to `GET /cadastre/parcels/lookup?ids=` (agri-saas #3307), at most 20 a call, in turns. Online only, never cached, and never for a MECHANISATOR, whom the server refuses: their numbers read «Не е намерен в стопанството: …». A national parcel is drawn and labelled, NOT added to a block. The КАИС import appends rather than merges, so an «Добави към блок» would duplicate the parcel.
- **«Не е намерен» only when the cadastre answered and said so.** No signal, a cadastre that is not set up or does not answer, and the route before it is live (a 404) all read as the cadastre not being reached: «Кадастърът не отговаря в момента.», «Търсенето в кадастъра не е достъпно в момента.» or «Няма интернет връзка, …», then «Не са проверени: …».
- **The farm first.** The farm's results show, and the map jumps, as soon as the farm has answered; the numbers sent to the cadastre read «Търси се в кадастъра: …» until it answers, and its parcels then join the list in the typed order. A later answer never moves the camera off a result. Leaving the map before the cadastre answered asks it again on the way back. (A lookup can take 15 seconds where Wi-Fi has no internet behind it.)
- **Results:** in the order typed, each parcel once. Two numbers for one parcel count once, so the target button cannot be trapped. A parcel the cadastre sends as several features is one result, outlined whole. The button («Следващ резултат», «резултат N от M») steps through them. Clearing or «Затвори» gives it back to the block's parcels. A result is outlined in amber, with its number on it: solid for the farm's own, dashed for the cadastre's. A cadastre result says «от кадастъра», never «извън стопанството»: a farm parcel with no cadastral number stored comes back from the cadastre too. Changing the map mode keeps the camera on the result.
- **Other messages:** «Невалиден номер: … Кадастралният номер има вида ЕКАТТЕ.масив.имот.» only for a number typed wrong: digits and dots, two dots or more («0000.1.1», «00000.1.1.5»). A word, a plain number or a two-part number («00000.13», the shape of a farm's own «Поле №») that the farm does not have reads «Не е намерен в стопанството: …». Also «Без очертание на картата: …», and «Някои блокове не се заредиха, …» when a block could not be read.
- **Partial numbers and a field's имоти (#743, owner 2026-12-07; agri-saas #3424):** a ФБ number keeps its dash and searches МЗХ's blocks by STARTS-WITH; the start of a cadastral number (ЕКАТТЕ first) searches the КАИС index across the country, after the farm's own exact matches; each shows the first 50 and says when there were more. A farm field's screen has «Парцели в блока»: the имоти with at least half their area inside the field, with full numbers. The farm's numbered parcels are whole масиви or more (measured), so they keep their names; the owner chose to leave the two dashed ones (an import's own numbering) as they are.
- **Any ФБ lists its имоти (#747, owner 2026-12-08; agri-saas #3459):** on the orthophoto, a tap where no field of the farm is under the finger opens the physical block under it — the farm's or a neighbour's — with the cadastre имоти inside it (half of each имот's area). Its number label is the way in for VoiceOver, Voice Control and Switch Control. The server tries the ФБ number's settlement and any settlement already indexed under it, because a ФБ is not always filed under the cadastre's settlement. Never for a MECHANISATOR.
- **A block's parcels retry once on a timeout (#747):** with nothing cached, a timed-out read is held back and tried again after 3 s; only a second failure is said. Any other failure is said at once.
- **The flight date follows the camera (#719):** over any part of the farm it is the farm's; after a jump away it is read for the view (last request wins) and the old date is cleared meanwhile; out past a region there is none. What the cadastre's `nusetype` holds is unmeasured, so it is not shown.

### Divergence — a parcel on the map opens its history (#387, owner 2026-10-21)

- **A tap on a parcel** (either map, or a row of the list under it) opens the parcel's history for every role, where it used to open «Ново мероприятие» for those who may record. Overlapping shapes still ask which parcel first.
- **«Ново мероприятие» moved to the history**, as a bottom button for that parcel, shown to someone who may create an operation (`mayCreateOperations`). The route carries the parcel and its block (`ParcelInBlock`), so the button works while the history loads or fails. A history opened from Риск has no such button, as before.

## Тенденции and Табло's price

### Matched, with one divergence — one price, one line, one row (#409, owner 2026-10-23)

The owner asked for "a clear price above the graph" and "max 1 info row
below a graph". The screen used to draw three lines with no number above
them, and listed every quotation in the payload underneath: 24 for wheat,
each with a price, a day and an amber age. Some of those names were in the
EC feed's English.

**Which price, as on the web.** `PriceChoice` mirrors agri-saas
`src/lib/market/price-choice.ts`, which the calculator uses too (owner,
2026-12-26):
1. ZarnoBorsa's Bulgarian EXW, while it is at most seven days old.
2. Agrent's typed price, until it is cleared.
3. The best Bulgarian feed per tonne: a current price before an old one, then
   ZarnoBorsa, МЗХ, EC. EC's national average before its delivery points.

For diesel, urea and a crop with no Bulgarian price, `Array.lead(asOf:)` then
takes one (region, currency, unit) group: Bulgaria, then the EU average, then
whichever reported last. A group of only our own listings is a last resort.

Табло quotes the same series, so the two screens show one number.

**The screen:**
- The commodity, then the range, then a card.
- The card shows the price large («208,62 евро на тон») and its change over
  the chosen period («▲ 1,8 % за 1 година»), as an arrow and words, never a
  colour.
- Under it, one line, and one row: «Средна за България · 27 юли», amber with
  «преди 88 дни» past three weeks.
- The other quotations aren't on the screen, which is the owner's choice, as
  on the web.

**Never the feed's English** (`SeriesSource`):
- EC stages are recognised loosely, the way the web's `isNationalAverage` is,
  because EC has renamed them once already.
- Delivery points become Bulgarian city names, and «Departure from farm…»
  becomes «франко стопанство».
- Anything unrecognised is left out rather than shown.
- Табло's line under the price used to print the region code and the English
  stage. It now uses the same name, and its «1 от N серии — вижте Тенденции за
  всички» is gone, since Тенденции no longer lists them.

**Divergence:** the web's tile shows the week-over-week change. The phone
shows the change over the range on screen, which is the owner's choice
(2026-10-23), so the number agrees with the line being looked at.

## Design status — the AX3 failures are FIXED

Owned by the peer, on hardware. Recorded here so the two halves of the
owner's request sit in one place.

`DESIGN.md` ends: *"Take a phone outside, in sun, and read the journal at
arm's length with Dynamic Type at accessibility3. Everything above is
downstream of that."* Run for the first time on 2026-09-22, on the journal — the most-worked
screen — it **failed**. All five are fixed; the list is kept because the
failures are more instructive than the fixes:

- navigation title truncates (`Земеделски…`)
- the entry-type chip wraps to three lines; the chip shape assumes short
  text and `Внасяне на препарат` at AX3 is not short
- the date breaks mid-word (`септемвр / и`) — a broken word, not a wrap
- chip and date share an `HStack` that does not reflow, so they wrap
  independently and fight
- roughly two entries fit on screen

`DESIGN.md` §5 (accessibility) was essentially unstarted — 2
`.accessibilityLabel`, 2 `.accessibilityElement`, 1 `.accessibilityHint`,
zero `colorSchemeContrast`. Done: every row speaks from its VALUES rather
than its rendered text (a `·` separator was being read as "middle dot"),
and `colorSchemeContrast` is honoured where colour carries meaning.

**Narrowed 2026-09-24.** The schematic exposes one element per parcel
with a compass bearing and still does — it is the third map mode. The two
SATELLITE modes have no accessibility tree at all, because `MKMapView`
builds none, so to VoiceOver they are one unlabelled rectangle. The
target button announces the field it moves to, which is a button
speaking rather than a map that can be explored.

So a blind operator has a map that works, and has to know to cycle to it.
Per-parcel elements over MapKit is owed work.

**No `reduceMotion`**, deliberately: the app has zero animations, so
reading the environment to gate nothing would be an accessibility feature
in name only.

**Superseded 2026-09-30, for one screen.** The conversation (Gap 7)
scrolls to a new message with an animation — the app's first — and reads
`accessibilityReduceMotion`: with it on, the list jumps instead.

---

## Access keys (agri-saas #3463, owner 2026-12-08)

- A new account nobody has let in is held by the server (403 `ACCESS_KEY_REQUIRED`; Apple's answer says `accessPending`). The phone shows «Ключ за достъп» before anything else, the terms screen's shape: a key field, «Продължи», «Изход». After a key the session refreshes and goes on — to the terms if they are owed. The hold is kept with the pair across relaunches, like the terms'.
- Only a МЕХАНИЗАТОР gets in without a key, however they joined; every other role brings one (owner ruling). Accounts that existed before keys are let in.
- Админ → «Ключове за достъп» on the platform farm, for its owner and admins, as on the web: make 1–100 with a note, share one or every free one, who used each and when, revoke an unused one (asks first).

## Minimum age 18, by declaration (agri-saas OD33, owner 2026-12-21)

- No date of birth. «Потвърждавам, че съм навършил 18 години» is a toggle on the terms screen — the acceptance waits for it and carries it (`ageConfirmed: true`), so every first sign-in declares — and on the farm wizard's last step for a person `/me` says never declared (`ageConfirmedAt: null`; a server that does not send the key asks nothing). The wizard records the declaration before it makes the farm.
- An account made before the rule is held only while the server's flag `auth.age-confirmation` asks (default off): 403 `AGE_CONFIRMATION_REQUIRED`, or a sign-in answer's `agePending`. The phone shows «Потвърждение на възрастта» — the toggle, «Продължи», «Изход» — after the key and the terms, as the server orders them. Kept with the pair across relaunches, like the others; a queued write waits on it.

## Who a direct message is from (agri-saas #3772, owner 2026-12-22)

- A direct message names its sender as a channel post does: «{published name}, {farm}», whichever of the two there is, else «Потребител». Never the account name, never an id, never empty.
  - «Съобщения»: the row's name is the other person (`counterparty`), and the server's `title`, the newest message's text, is shown beneath it. VoiceOver reads the name first.
  - The conversation's title is the other person, once the page is read; until then, the name the row or push carried.
  - Each bubble from the other side is captioned with its `sender`, a deleted one included. Mine stays «Вие».
- The farm the person writes as goes with opening a conversation and with every send (`tenantSlug`). It is the farm active when the screen opened, kept for the screen's life, so a retried send carries the farm it was written under. The server records it once per person per conversation and refuses a farm the person is not in: «Не сте член на това стопанство. Изберете друго стопанство и опитайте отново.»
- An older server sends neither field. Its `title` was always the newest message's body, never a name (agri-saas `inbox.ts`), so the row is named «Лично съобщение» with that text beneath it, and bubbles are captioned «the other side». The same applies after a server rollback.
- Blocking is unchanged: offered only once the other person has written, from the id on their message. `counterparty.userId` is null on my own request until they write, and the name shows all the same.
- A photo carries it too, as the multipart field `tenantSlug`.

## Photos, reactions, edits and waiting messages in a personal conversation (agri-saas #3859)

- **Photos.** One per message, with or without words, only once the conversation is accepted (the server's rule). Chosen from the library or taken with the camera, turned upright, shrunk to 2000 px and sent as JPEG from the pixels alone, so no place or time leaves the phone with it. A received photo is drawn in its bubble and opens whole on a tap. Pictures are held in memory while the conversation is open and never written to disk; that is why the viewer is not Quick Look.
  - The server's photo route takes no idempotency key, so a photo whose answer was lost is never called safe to resend: the conversation is read again and the person is asked to look first.
  - Борса's messages have no photos on the server and are unchanged.
- **Reactions.** 👍 ❤️ 😄 😮 😢 🙏, by a long press on the message or its «⋯» button, which VoiceOver and Voice Control reach. They show under the message; a tap on one puts mine on or takes it off. The web's six (agri-saas #3859); another one the server sends still shows. Only in an accepted conversation.

- **Editing.** «Редактирай» on my own message with words, in the same menu; an edited one says «редактирано» after its time. No time limit, as on the server.
- **Quotes.** «Отговори» puts the message above the field and goes with the next send. A photo cannot answer a message (the server's photo route takes no quote), so choosing one replaces the other, as on the web.
- **Link cards.** A received card shows the page's title, first words and always its real address, and opens in the app's browser. The first `https://` address in a message goes with it as `linkUrl`, and the SERVER reads that page to make the card; the phone never does. The web shows cards but does not send `linkUrl` yet.
- **«Чака сигнал»** (#145). Every text leaves the field as it is sent and stands at the end of its conversation, «Изпраща се…», then «Изпратено» until the page has it. It is written down before its first attempt, so locking the phone or leaving the conversation meanwhile loses nothing. With no signal it waits there and goes by itself when there is a network, under its first key, in the order written. It can be deleted while it waits. Once an attempt may have arrived it says «Проверява се дали е изпратено…» and cannot be deleted until that is known. A message the assistant prepared does not wait: it stays in the field, as its card must not say «Изпратено» for it. It survives leaving the conversation and closing the app; signing out erases it. One the server refuses, or five unclear answers, says why and offers «Изпрати отново» and «Изтрий»; it no longer comes back into the field. Photos, edits and reactions do not wait: a photo stays above the field to be sent again (it is held while a text sent just before it is on its way, but not behind one that waits for signal), and Борса's messages keep today's behaviour.
  - **The exception to «messaging never touches the disk» (owner, 2026-12-28, #145; it replaces agri-saas OD7 for these two things only).** Kept: the person's own unsent personal messages, until each is sent, discarded or the person signs out, and the names of their conversations, with each one's id and whether it is their own request still unanswered (and when it was sent). Not kept: anything the other person wrote. A waiting answer keeps the id of the message it answers, not its words, and the inbox row's last line is not kept because it can be theirs.
  - How: one file per person in Application Support, AES-GCM with a random key in the Keychain for this device only, file protection until the first unlock, out of every backup (`MessageVault`). Изход, a session the server ended, «Изтрий профила» and a suspension erase the file and the key; Изход says so first when something is waiting. A refused session clears the tokens first, so a start with none erases again; never when the Keychain is only locked. The file carries a format number: a message another version wrote and this one cannot read is carried along untouched, and a file of a later format is not written over.
  - With no signal «Съобщения» lists the names, and a conversation opens with nothing but its field and what waits. They are the newest twenty, the server's page. A request still to be answered is not among them, nor my own unanswered one once its page has been opened on this phone, until the list shows something newer in it or it is opened again: the server's list does not tell it from an accepted conversation, so one never opened here is offered and the message then refused in words. The server's `social.direct-messages` flag keeps its last value there (owner, 2026-10-20): the names are kept only while it is on, and go when a fresh `/me` says it is off.
  - Sent once: `sendDirectMessage` (agri-saas 9ae1340) looks up (sender, `idempotencyKey`) before any check of the conversation and answers 200 with the message it has; the pair is unique in the database and never expires. The key is in the BODY. An attempt is written down before it is made, the first included, so one cut off by the app's end comes back as «Проверява се дали е изпратено…». A 409 from that unique pair is not taken for a refusal. The route's flag check comes first, so a refusal after a lost answer is no proof that the message did not arrive: it says «Не е ясно дали съобщението е изпратено.» with the reason, the row in «Съобщения» says the same, and the button «Изтрий от телефона».
  - A send whose answer never came (a timeout, a 5xx) is kept too, as «Проверява се…», and tried again under its key; it used to stay in the field. Борса's still does. If it did arrive, the conversation shows it twice, once as «Проверява се…», until the next attempt is answered: the page carries no key to match the two by.
  - Refused (blocked, declined, gone, too long): shown in the conversation and on its row in «Съобщения», not tried again by itself, and can be deleted. Blocked, declined and gone say the same «Разговорът не е достъпен.» the open conversation says.
  - Unverified: a real phone (airplane mode, restart, a locked phone).
- **Answering from the lock screen.** An alert whose payload carries `aps.category` = `DM_MESSAGE` has «Отговори», with a field and «Изпрати». The phone asks to be unlocked first. The answer goes through the same queue as one written in the conversation: written down encrypted before its first attempt, one key, «Чака сигнал» without a signal, handed back to «Съобщения» when refused. iOS may start the app for this alone, with no screen, so what waits is read back first.
  - Sent only when somebody is signed in and the conversation is one of theirs: kept on this phone, or its link's farm is one of their farms. The payload names no recipient, so two people who share a phone and have a conversation with each other cannot be told apart on an old alert. When the farm list cannot be read, the words are kept and not sent.
  - A notification says when it was not sent, still waits or is not clear, never with the message's words or a name. The words are not kept only when nobody is signed in, the session ends while the answer is on its way, or the alert is not this person's, and it says so. Without a signal it goes the next time Agrent is open: a suspended app sends nothing.
  - An answer does not mark the conversation read. An alert without the category, and a tap on any alert, are as before.
  - Unverified: a real phone and a real push; the server has to send the category.
- **«Видяно 14:32»**, under the newest of my messages the other person has seen, built against the contract published on agri-saas #3859 and not yet on the server: until it sends `readReceipt`, nothing shows, and until `/me` carries `readReceipts`, Профил has no switch. No reason is given when it is absent. Accepting a request marks it read once more, as the contract asks. A conversation under one of its own sheets (a photo, a page, editing, reporting, the photo picker), under the assistant, or — in a tab of the bar — under a sheet the app itself opens over the bar is read from the server but not marked until it is seen again.

## News strip and parcel owners (agri-saas #3473, #3474, owner 2026-12-09)

- «Начало»'s news strip shows the server's ranked ten (`trends/news?sort=important`): the most important of the last 48 h, scored by a model after each twice-daily pull, within the person's topics. «Новини» stays newest-first. Before the ranked list loads, or on an older server, the strip shows the feed's newest.
- «Парцели в блока»: an «i» beside each parcel opens its owners — companies, municipalities and the state by name and ЕИК from КАИС; private owners as a count (КАИС masks them); the farm's own lessor; and «Провери в Имотния регистър», which copies the number and opens the agency's portal. Private names are not fetched: the registers holding them are paid per-search services for the person searching.

## What is left

1. ~~**Gap 3 — create a listing.**~~ Closed by #30; recorded 2026-09-30.
   Ships unfired. So does **Gap 7, messaging**, closed 2026-09-30 — every
   write in it, and opening a conversation, is still the owner's first.
2. **Phase 4 admin**, against the contract above. The only remaining
   stub screen, and it now has a home in the app menu rather than a tab.
3. ~~**Gap 8 — marking a field operation's parcel lines.**~~ Closed
   2026-10-07 (#138). Ships unfired too: a mark deducts stock and files a
   ДНЕВНИК row, and the first real one is the owner's. The map and the
   per-parcel amounts are follow-ups, not part of it.

Everything else on this list is closed. The order the original version
suggested held up: the AX3 failures first, because a screen that cannot
be read outdoors fails before any parity gap matters.

### Decided — every create action is the bar's rightmost item (owner, 2026-11-06)

"Move all '+' action buttons to the top right on the most right if other buttons are there as well."

- **Moved:**
  - Задачи's floating + («Нова задача»);
  - Борса's «Нова обява», now after «Съобщения»;
  - the wide bottom bars «Нов запис» (Дневник), «Нов разход» (Калкулатор) and «Ново мероприятие» (a parcel's history);
  - Риск's «Застраховай», as a shield because it asks for an offer rather than making a row. In words it squeezed the title to «Риск по п…», so Риск's «Затвори» moved to the left, where Риск has no menu button.
- **Rightmost** because each is the last item of its screen's `.toolbar` (`ScreenAction`). A11yShots `testCreateActionsAreTheBarsRightmost` checks it on four screens; `testRiskHistoryOpens` checks Риск.
- **The bottom** now holds only the «Отмени» bars and the assistant's button.
- **A parcel's history, per section** ("in each section there should be a '+'"):
  - РЕКОЛТИ: «Запиши култура», the web's `AddCropSeasonModal`: «Стопанска година» (two ahead back to 1900, with the web's autumn-sowing hint) and «Култура» from the web's catalogue, grouped by its season captions.
  - ДЕЙНОСТИ: «Ново мероприятие».
  - ПЛЕВЕЛИ: «Запиши плевели», the web's `AddWeedObservationModal`: the thirteen weeds (grasses first, as the closing form groups them) and «Друго», comma-separated, sent as one list to the PARCEL's route, observed now.
  - Задачи: «Нова задача» with the parcel chosen.
  - A season or observation needs only the parcel, so any writer gets one wherever the history opens. An operation or task needs the parcel's block, so those show only when the history is opened from Блокове.
  - **The history's own «+»** («Добави») is a menu of the same four. A section with no entries has no list to open, so the menu is how its first entry gets made.
- **Delete (owner, 2026-11-06, #541: yes):** a swipe «Изтрий» on a РЕКОЛТИ or ПЛЕВЕЛИ row. It asks «Сигурни ли сте, че искате да изтриете културата?» (or «…наблюдението?»), with the web's «Записът няма да се показва повече в архива.» under it. Then five seconds of «Отмени», then the server's soft delete, and the archive reads again (`HistoryRemoval`). ДЕЙНОСТИ has none: an operation is a task's line.
- **Edit (#542):** a РЕКОЛТИ or ПЛЕВЕЛИ row opens its form, filled in; «Запази» sends only what changed (`PATCH`, audited server-side).
- **Yield (owner, 2026-11-06; agri-saas #2802):** on the crop row, «2026 · Пшеница» over «Добив 520 кг/дка». РЕКОЛТИ's «+» has two choices, «Запиши култура» and «Запиши добив». «Добив» opens on the year: that year's row is edited, or a new one is made with its crop. Typed as кг/дка or as the parcel's total in tonnes, the other worked out from its area; stored as kg/дка (a string on read, a number on write). Never summed with `YieldRecord` (a block's tonnage), by owner ruling.
- **«Тревна площ»:** the web added `Grass` to its crop catalogue, so the phone names it too (`CommodityName.cropTable`).
- **The web** keeps its own placements; this is the phone's convention.

### Decided — no conversion anywhere, EUR only (owner, 2026-11-06)

"Text on conversion still there - make sure all server and iOS surfaces are audited and any trace of conversion is uprooted - only EUR should remain everywhere."

- **Removed from the phone:**
  - `EuroChangeover` (the 1,95583 rate);
  - «Превалутирано от … лв. по фиксирания курс 1,95583 лв. за 1 €.» under «Нов разход»'s «Общи» and crop rows;
  - «Последната стойност е в … и не е попълнена.».
- **A last value not in EUR** is now neither prefilled nor mentioned. The field is empty, as for a farm with no history. `OverheadSheetTests.testNoConversionIsLeftInTheApp` fails on any rate or «Превалутира» in the sources.
- **Fixtures** are EUR.
- **What still shows another currency on the phone, and why:** data the server still holds in it. A cost total can read «… EUR и … BGN», and a Тенденции series can be quoted in leva. Neither is a conversion. Both go when the server holds nothing but EUR, which is backend 1's audit: every route, string, PDF and stored row, plus the invoice scan's original-in-leva note. Any rewrite of stored amounts needs the owner's direct OK.

### Matched — a землище's parcels open (owner, 2026-12-26)

- «Карта» → «По землища»: a parcel's row opens its history, as on a block's own
  map. So do its row and its shape on «Всички на картата».

### Built — «Времето» on a block's map (owner, 2026-11-06, #551)

"Add a weather button to the locations map - it needs to show the winds and the cyclones dynamics."

- **Options compared:**
  - Windy Map Forecast: €990/yr, a web map.
  - Open-Meteo: ~$29/mo, a native field.
  - MapTiler: free, 28 km.
  - OpenWeather Maps 2.0: €545/mo.
  - Apple WeatherKit: point forecasts, 500k calls/mo included.
- **The owner chose WeatherKit only, no map.** WeatherKit has no map layers, no isobars and no storm tracks, so a passing low shows the way a barometer shows it: pressure falling over the coming hours.
- **The sheet, for the block's centre:**
  - wind m/s with an arrow and «от ЮЗ», and gusts;
  - pressure, with what its trend usually means and the 24 h change, marked when it falls 6 hPa or more;
  - temperature and humidity;
  - Apple's alerts, in Bulgarian or with a Bulgarian title;
  - 48 h temperature chart (owner, 2026-12-03, #713), above the other two by his choice;
  - 48 h wind and gust chart, and 48 h pressure chart;
  - ten days.
- **The temperature chart (#713), the owner's defaults of 2026-12-03:**
  - hourly («14 ч», every 6 hours, a day's name at midnight), over the same hours as the rain;
  - one line in the pressure chart's colour, and no feels-like line;
  - a scale fitted to the hours, like the pressure chart's. The dashed 0° line, with 0° in the scale, appears only when the hours come within about 2° of 0° (`WeatherWords.nearsFrost`). A warm spell, or a hard freeze far under 0°, keeps its own scale and no line;
  - VoiceOver says «Температура през следващите 10 дни: от 12° до 3°, най-ниско −2°.»: the first hour, the last, then the lowest, as the pressure chart says its own;
  - no new request: the hourly temperature comes in the same single WeatherKit call as before, so no extra quota.
- **The rain chart (owner, 2026-12-25: «there is no way to see rain by hour»):**
  - a bar an hour in millimetres, over the same hours, right under the temperature (`RainChart`);
  - a held finger reads the hour's millimetres and its chance;
  - the scale is never under 1 mm, so a drizzle does not look like a downpour;
  - with no rain in those hours it is one sentence, with the highest chance when that is 10 % or more;
  - no new request: both figures come in the same WeatherKit call.
- **The page of 2026-12-26 (owner's five points):**
  - **Rain is here, not on «Дом».** By the hour, and by the day (30 measured, 7 ahead, Open-Meteo), which was «Дом»'s block «Валежи». The block is gone from «Дом» and its picker; a saved arrangement drops it.
  - **A dropdown for the place**, right of «Времето» on «Дом» and at the top of this page, over one choice: «Около вас» («В стопанството» without the phone's position), then the farm's землища, each at the centre of the blocks with fields in it (`GET /reports/fields-by-district`), then the blocks in no землище. Remembered on the phone for each farm, forgotten at sign-out. Not shown on a farm with no outlined block. Opened from a block's map, the page is that block's and has no dropdown.
  - **The hourly charts slide sideways** over all ten days WeatherKit forecasts, in the same one request; so does the rain by the day, which opens at its latest end. The scale stands still beside them (`SlidingChart`). Wind and pressure stay at 48 hours.
  - **The background is the weather now:** clear, broken cloud, cloud, fog, rain, snow or storm, by day and by night (`Sky`, `SkyBackground`). The page is always dark, so one set of colours is measured (`WeatherPageTests`). The rain stands still with Reduce Motion.
  - **«Дом» reads its data again** when opened after ten minutes in the background.
  - **Not checked on a phone yet:** the sliding under a finger beside the hold that reads a value, and how each sky looks.
- **Required attribution:** Apple Weather's mark and its sources' link.
- **What leaves the phone:** the place's coordinates, a block's or a землище's, go to Apple's weather service and, for the rain by the day, to Open-Meteo. The device's position goes only from «Дом», rounded to about 5 km (`WeatherPlace`).
- **From a block's map** (2026-12-26): «Времето» asks about the middle of the map, now rounded to the same 5 km as the phone's position. Right after «Моето местоположение» the two were the same point, and it went to Apple exact.
- **Owner step:** WeatherKit ticked under both Capabilities and App Services for `bg.agrent.app`. Until then, a TestFlight archive with the entitlement cannot be signed.
### Built — «Вятър и налягане», an Open-Meteo map (owner, 2026-11-06)

"Let's implement open-meteo free version as well."

- **Licence:** Open-Meteo's free tier is non-commercial and Agrent has subscriptions. The owner was told and chose the free tier anyway ("Free tier anyway"). The paid tier is the same request on `customer-api.open-meteo.com` with an `apikey` (`OpenMeteoAPI.url(apiKey:)`). A paid key would go through the server, never into this public repo.
- **Where:** a «Вятър» button on a block's map opens it full screen.
- **Data:** one request for a 0.5° grid over Bulgaria and its margin (170 places, the same for every farm, so nothing farm-specific leaves the phone): 48 h of 10 m wind and sea-level pressure. It's kept for 30 minutes, as the free limit is 10 000 calls a day per address and one opening is 170.
- **On the map:**
  - arrows where the wind blows, coloured by strength (до 4 м/с, 4–8, 8–12, над 12);
  - isobars every 2 hPa, from marching squares;
  - «Н»/«В» at lows and highs with their hPa;
  - the block as a dot;
  - a time slider and ▶, an hour every half second.
- **VoiceOver** hears the hour, the strongest wind and each centre.
- **Attribution:** «Данни: Open-Meteo.com (CC BY 4.0)».

### Built — a note on the parcel itself, «Нов коментар» (owner, 2026-11-06)

- The owner asked for a "Comment living only in the history page of a parcel".
- **«Коментари» «+»** (for anyone but a READER, as on a task):
  - free text up to 2000 characters, on no task;
  - `POST …/agro/parcels/{id}/comments` with an `Idempotency-Key` minted per sheet;
  - listed with the task comments as a plain row (it opens nothing), with its author.
- **Delete** (owner ruling via backend 1: the author, or the farm's OWNER/ADMIN):
  - a swipe «Изтрий», «Сигурни ли сте, че искате да изтриете коментара?», then five seconds of «Отмени»;
  - then `DELETE …/comments/{id}`, which is soft and answers 200.

### Built — the wind and clouds on the block's own map (owner, 2026-11-07)

- **The ask:** "A button on top of the location button renders the wind directly on the map", then "include clouds as well - dark clouds for rain and light for cloudy weather".
- **Where:** a wind disc above «Моето местоположение» on a block's satellite map. It toggles:
  - Open-Meteo's field for the hour under way, as moving streaks over the parcels, with a dark edge so they read on imagery;
  - soft clouds under them;
  - «Вятър сега: 4,2 м/с от ЮЗ» with «Облачно 80 %» or «Дъжд 1,2 мм/ч» at the block, and the data's source.
- **Following the map:** the streaks and clouds read the map's region every frame from a box its UIKit map writes as it pans, so they stay on the land without re-rendering the map.
- **Clouds:**
  - Open-Meteo's `cloud_cover` and `precipitation` joined the same request (five variables per place, still one call each).
  - Grey where cloudy, near-white over imagery, dark slate where it rains (from 0.1 mm in the hour). The amount sets the opacity.
  - Drawn on both maps; on «Вятър» they move with the hours and the legend says «облаци» and «дъжд».

### Removed — the full-screen «Вятър» map (owner, 2026-11-07)

- The owner's words: "Ok, this is better, remove the wind button from the top".
- The disc on the block's own map, with streaks, clouds and «Вятър сега», replaces it.
- Gone with the screen: the isobars, the «Н»/«В» pressure centres and the 48-hour playback. They are in git history, and the field still carries the pressure should any come back onto the block's map.

### Built — the assistant's analysis of a parcel's risk; the same history from Риск (owner, 2026-11-07)

- **5:** "Risk section in history should also include short analysis on click". The owner chose the assistant's analysis over fixed text.
  - Tapping «Риск» on a parcel's history, while the assistant is on, opens its sheet with the question already asked. The page context is `/t/[tenantSlug]/parcels/[parcelId]` with the parcel's id.
  - The question carries what the screen holds, as the assistant has no tool for a parcel's archive: the readings as Риск says them, the crop and area, the last seasons and yields, the last operations, and the weeds last seen.
  - It asks for 3–5 sentences: the likely cause, and what to check in the field.
  - A follow-up is the ordinary composer.
- **5.5:** "Parcel risk accessed through the risk section should open the same section as if entered through history page".
  - The history opened from Риск now has its «Риск» section too: one screen whichever way it was reached.
  - The `fromRisk` flag is gone.


### Built — a parcel's readings over 14, 30 or 60 days (owner, 2026-11-07, #562)

- "Can we store past data so the app and the assistant provide info based on a time period, like the past 14 days". Server side is agri-saas #2837 stage 1: `GET …/agro/parcels/{parcelId}/analysis/history?days=`, every pass in the window, oldest first.
- Under the «Риск» reading on a parcel's history: a picker «14 дни / 30 дни / 60 дни» (14 by default), a chart of «Зеленина» (NDVI) and «Влага» (NDMI), and the change in one sentence, e.g. «За 14 дни зеленината спадна от 0,78 до 0,71 (−9 %)».
  - A cloudy pass is a break in the line, never a drop to 0.
  - «Сателитният анализ не е настроен» (`configured: false`) is said apart from «Няма ясна сателитна снимка за последните N дни».
  - The days are the server's own, as it clamps 7–120.
- The assistant's question carries the same sentence, so its analysis speaks to the days on screen.
- The «Риск» row is now three tap targets: the reading (opens the analysis, as before), the picker, and the «Кратък анализ от асистента» link.
- **Waiting on the server:** the route is in `pendingServerRoutes` until stage 1 is live. Later stages: stored readings (1b), the weakest part of the field (2), and the assistant's own trend tool (3).
### Decided — each «Заснето» date says which picture it is (owner, 2026-11-07, #565)

- Context: agri-saas now judges cloud over the parcel for a parcel's reading (`/analysis`, its history). The block map's index overlay keeps the tile-wide rule, because its region is the whole block. So the two can carry different dates.
- **A parcel's reading:** «Последна ясна снимка на парцела: 2 ноември · преди 5 дни». This covers Риск rows, «Риск» on the history, and the inquiry text.
- **The block map's overlay:** «Картата е заснета на 28 октомври · преди 10 дни».
- Phone only; no server change. The owner turned down making the map judge clouds over the block too.

### Built — how even a parcel is, in words (#562 stage 2a, agri-saas #2856)

- Under the «Риск» explanation on a parcel's history:
  - «7 % от видимата част на парцела е под прага на стрес (NDVI 0,35).»
  - Then one of: «Средната стойност е свалена от малка, много слаба част: огледайте полето за петна.» (mean ≥ 0,05 below the median), or «Полето е неравномерно: …» (P90 − P10 ≥ 0,3).
- **Over the visible part, never the whole parcel.** The server masks cloud out of every figure; the owner chose words first (2026-11-07).
- The assistant's question carries P10/P50/P90 and the share, said as over the visible part.
- Coverage, when under 90 %: «Сателитът е видял само 60 % от парцела през периода; за останалото няма ясен изглед.» It is the composite's coverage (the share of the parcel seen clear at least once in the window), not one pass's clear share.
- **No cause is named for what wasn't seen.** The server masks snow/ice (SCL 11) exactly like cloud, and a part of the parcel can have had no qualifying pass at all (backend 1, 2026-11-08). So the same change dropped «облачно» / «безоблачно» from the trend's empty line and from the no-reading reason; the unknown-reading explanation lists «облаци, сняг или без заснемане».
- **Not yet:** the weakest zone (stage 2b).

### Built — the rain since the picture, and what «Влага» measures (owner, 2026-11-08)

- The owner read «Влага: Стрес» on a farmer's field after a week of non-stop rain. Two causes:
  - the reading is from the last clear pass, before the rain;
  - NDMI is water in the leaves, so a bare field reads low however wet the soil is.
- **Behind «ⓘ» by «Риск»** (under «Влага» until 2026-12-26) on a parcel's history: «Влагата (NDMI) е водата в растенията, не в почвата.» Not on Риск's rows, where it would repeat per parcel.
- **Under the explanation:** «След 28 октомври е валяло 42 мм, а снимката е отпреди това.»
  - Open-Meteo's free tier (the block map's choice), hourly rain at the parcel's middle.
  - Counted from the day after the picture, up to now.
  - Nothing under 1 mm, and nothing when it fails (it's context, not the reading).
- The assistant's question carries both.
- **Server, pending:** no moisture grade on bare land (NDVI below a floor, suggested 0,2). Sent to backend 1; the phone gets a «Няма култура за оценка» chip once the value is named. Shipped builds already show an unrecognised level as «Няма отчет».

### Decided — the Ортофотокарта's ФБ are the newest layer, and say their year (owner, 2026-11-08, #569)

- The owner saw the farm's parcels and the Ministry's blocks numbered differently. The server drew ФБ from the PHOTO's year (`Agricultural_Land_<photo year>`). The newest photo of an area can be years old, and МЗХ renumbers ФБ between years (2023 vs 2025, measured).
- 2021/2022 layers carry `ELGIDENT` (eligible-area elements), not `PHBIDENT`, so they drew no blocks at all. 2020 has no layer.
- **Owner's decision:** always the newest ФБ layer, whatever the photo (server, backend 1). The footer says «Физически блокове (ФБ): 2025» (phone, from the reply's `year`). Accepted trade-off: an outline may not match an older photo where a block was redrawn.
### Built — no moisture grade on bare land (owner, 2026-11-08; agri-saas #2866)

- Moisture is `notAssessed` below NDVI 0,2 (server rule; `overall` ignores it).
- The phone's chip says «Няма култура за оценка», the web's wording, never `unknown`'s «Няма отчет».
- The explanation: «Зеленината е много ниска: на парцела вероятно няма култура (след жътва, обработено или преди поникване). Затова влагата не се оценява.» No drought is named.
- Shipped builds before this showed the value as «Няма отчет» (lenient decode).

### Built — the weakest part of a parcel, in words (#562 stage 2b, agri-saas #2859)

- «Най-слаба е северозападната част на парцела (NDVI 0,39, с 0,14 под медианата).» «…средата…» for the centre. Placed after the evenness sentences on a parcel's history; the assistant's question carries it too.
- `weakest` sits at the top level of `/analysis`, beside `withinField`. The zone is geographic: one of nine cells cut from the parcel's lat/lon box.
- **Null says nothing.** It means "cannot localise" (too small, too cloudy, or even), and these can't be told apart.
- `bounds` is decoded but not drawn: the owner chose words first.

### Built — the quiet-hours summary push opens «Известия» (agri-saas #2510 follow-up, 2026-11-09)

- `push-summary` delivers what a held-back push would have said and leads to the bell. It sent a bare `/notifications`, which opened nothing on the phone and a 404 on the web. Backend 2 is changing it to `/t/{slug}/notifications`, like every other notification link.
- The phone opens that farm's «Известия»: the tab at its root when it's on the bar, otherwise pushed onto the current screen. The bare form stays no link, because it names no farm.
- «Известия» already lists every producer's rows (#471/#472), so owner decision #2510 (reach, not interruption) needed no other phone change.

### Built, held for the server — «Машини» (owner, 2026-11-09, #574; agri-saas #2948)

- **The tracker:** a GPS unit with its own SIM wired to the machine (e.g. Teltonika FMB920/FMC130). Not AirTag: Apple has no Find My API for apps.
- **«Машини», a menu row for OWNER and ADMIN only** (shown only when the server says `canAdmin`). It holds:
  - a map of the machines that have reported;
  - a row per machine with its state, from the server's `moving`, and when it was last heard from;
  - the tracker register (swipe «Премахни»), with who confirmed the drivers were told;
  - «+» «Нов тракер»: pick a machine or create one, the IMEI (15 digits with its check digit), the required «шофьорите са уведомени», and the device setup from the server (or why there's none).
- **A machine's day:** the route for a date (the server keeps routes 30 days and says when one is gone), and the parcels it worked («вероятно» for a weak match). Today's parcels are worked out overnight. Never written into the ДНЕВНИК by itself.
- **Positions are read live and never cached on disk:** where a machine is, is where its driver is.
- **Not a bar surface yet:** the web has no `/machines` page, and the bottom bar holds the web's pages.
- **Next stages:** a task's machines, the mechanisator's notice and own machine; worked parcels → «Нов запис»; the alert push link.
- **Stage 2, a task's machines:**
  - «Машини» on a task shows the machines it uses, and where its machine was last heard from (a small map and «Движи се, 14:31»).
  - OWNER and ADMIN «Добави машина» (machines only) and «Махни» (confirmed).
  - The mechanisator sees their own task's machine. The server's `/farm-tasks/{taskId}/machine` answers 404 for anyone else's task, which reads as no machine.
- **Stage 2, the mechanisator's notice:** «GPS проследяване» at the foot of «Моите задачи» says which machines are tracked (a GPS tracker or the maker's telematics), who sees them (the server's `visibleTo`), and that their own phone is not tracked. Shown only when the farm has tracked machines.
- **Stage 3, worked parcels → «Нов запис»:**
  - «Нов запис от тези парцели» on a machine's day opens «Ново мероприятие» dated that day.
  - The parcels the route crossed are ticked once a crop is chosen, if nothing is chosen yet. Only confident matches are ticked; a «вероятно» one (say, a road along the edge) is left for the person to tick (backend 1, 2026-11-13).
  - No worked area: the server can't derive one (no implement width), so none is shown or filled in.
  - The person picks the kind of work, checks, and adds it. Nothing is written by itself.
- **Stage 4, the alert:** nothing sends it yet (agri-saas #2948 stage 5, not built as of 2026-11-13). The routing is ready and inert: the push link `/t/{slug}/machines/{assetId}` opens that machine's day (`MachineLinkView`), on the «Блокове» tab's stack, or on top of the current one.
- **Position sources (owner, 2026-11-10):**
  - the makers' own telematics first, as one adapter per maker (John Deere, CNH, CLAAS, AGCO), built against their published formats with no real account yet;
  - the SIM tracker as one more adapter;
  - a simulator on a demo farm only.
  - Each machine says its source («John Deere (JDLink)», «GPS тракер», «Демо данни»). No source at all is «Няма източник на местоположение», apart from a source that hasn't reported. A demo screen says so at the top.

### Fixed — a refused session goes to sign-in (2026-11-12)

- A server session lasts 14 days, however much it's used. When it ends, the server refuses the token refresh with 401.
- The phone cleared its tokens on that 401 but stayed in the app. The owner sat over the cache with every flag off and every request failing on the phone itself (the Ортофотокарта was missing).
- Now the refusal ends the session locally and shows the sign-in screen with «Сесията Ви изтече или беше прекратена. Влезте отново.».
- Only a session in the app is ended: a code, suspended or deletion screen stays.

### Built, held for the server — «Канали» on the phone (P9.8, owner 2026-11-12, #583; agri-saas #2986)

- A menu row for every role, mechanisators included (the server's confinement never engages on `/api/social/…`), when `social.channels` is on. It's off in production today.
  - **The directory:** «Моите канали» first, then «Култури», «Области», «Торове, препарати и горива», «Други», grouped by key prefix, never `kind`. Member counts; unread counts once the server sends them.
  - **A channel:** posts newest first, refreshed every 30 s while open (no live stream exists); older pages; «Присъедини се»/«Напусни канала»; «+» «Нова публикация» (optionally a question).
  - **A thread:** replies oldest first; «Отговори» (optionally also to the channel); the asker's «Отбележи като решен»/«Отвори отново».
- **Who wrote it:** «Име, Ферма» once the server sends it (owner's choice; agri-saas #2989). The name is the person's published profile name, often absent at first, so the farm stands alone. The farm is the one recorded when the post was written, absent on older posts. Otherwise «Вие» for one's own and «Член на канала» with neither. Never the internal id. A removed post names nobody, only its time.
- **Removed, retracted and hidden posts:** one state by design, «Публикацията не е налична.»
- **Owner chose, server pending:**
  - name + farm on posts;
  - unread counts (a read cursor), later, after the library reads (#2990);
  - a push on a reply to my post or an answer to my question.
- **Not built, because the server can't support them yet (#2987):** a mentions inbox, a mute, a members list.

### Matched — «Почва», the soil guide (owner, 2026-11-26)

- A menu row under «Знания» for every role. Seven topics (nitrogen rules, slopes and water, manure, soil analysis, erosion and cover, organic matter and rotation, earthworms), each with the documents it summarises, each document opening in Safari's sheet.
- **One source of truth:** the server's `src/lib/knowledge/soil-guide.ts`, read by the web page `/knowledge/soil`, `GET …/knowledge/soil-guide` and the assistant's `soil_guide` tool. The phone renders the server's words; it adds only the screen chrome.
- **The assistant:** a soil answer carries a link to `/knowledge/soil`; the phone has no web page for it, so it opens this screen over the conversation instead (`AssistantSheet.opensSoilGuide`).
- **Offline:** the same for every farm and naming nobody, so it goes through `ResponseCache` like «Подпомагане».

### Built, held for the server — «Вдъхновение» (owner, 2026-11-12, #580; agri-saas #2980)

- A menu row for every role, mechanisators included, shown when the server's `library.enabled` is on.
  - **The shelf:** books by use case («Стратегия», …; a book without one under «Други»).
  - **A book:** its summary, chapters in order, and «За книгата» (translation, source, licence).
  - **A chapter:** in the reader's own text size, with the original title and «Следваща глава».
- **Offline:** the books are the same for everyone and name nobody. So the shelf and every book go through `ResponseCache`, are revalidated by ETag, and are warmed by `OfflinePrefetch`, giving a copy on every phone.
- **Only texts we may give away:** the original AND the translation free in the EU. Sun Tzu is Agrent's own translation from the Chinese; Giles 1910 is protected in the EU to the end of 2028. Texts are uploaded to the server by the superuser, never committed, and published after the owner reads them.

### Built, held for the server — «Покани земеделец» (P10.5, owner rulings OD28 and 2026-12-20; agri-saas #1201)

- A menu row under the messaging group when `social.referrals` is on (off by default). It is hidden from a mechanisator and from an unknown role.
- **Two invitations on one screen, visibly apart:**
  - **Invite a farmer** (anyone):
    - an editable Bulgarian message with the person's own `/r/{code}` link appended last;
    - «Изпрати във Viber» (`viber://forward?text=`; the farmer picks the contact), «Сподели…» or «Копирай връзката».
    
    It joins nobody to anything. On the web the invitee leaves a phone number and Agrent staff call about an access key.
  - **Invite a mechanisator into the farm** (only someone who may manage the farm):
    - an e-mail, then the EXISTING staff invite with role MECHANISATOR (`POST {farm}/admin/members`);
    - the server e-mails it, and the personal `/invite/{token}` link can also go out through Viber or the share sheet;
    - the copy says it is for one person, once, for seven days, and not for a group;
    - no QR.
    
    It is the only invitation that grants, and the only one past the access-key gate.
- **What the inviter sees:**
  - link opens, as a count;
  - the farms that registered, by their PUBLISHED name, else «Стопанство (непубликувано)»;
  - never who.
- **Usage:** `referral_share_native`, `_viber` and `_copied`, for the farm-owner invitation only. The native one is counted on the tap, because `ShareLink` reports no completion.
- **Not mirrored:**
  - the web's QR and WhatsApp buttons (a QR is for printing; WhatsApp is reachable through «Сподели…»);
  - the landing page and the staff console, which are web surfaces.

### Built — a sole owner's farms before deleting the account (owner, 2026-12-22; agri-saas #3792, live 2026-12-23)

- **The read:** `GET /api/account/deletion/farms` lists the farms the person is the only active owner of. A failed or missing read (an older server's 404, offline, an odd body) shows nothing, and the flow is the ordinary one. A farm or person that can't be read costs only itself.
- **«Изтриване на профила»:** above the request, «Стопанства, които ще останат без собственик» and why.
  - Each farm with other people gets a «Нов собственик» picker and «Предай собствеността» (`POST /deletion/handover`). Machine operators aren't offered, with the reason under the farm. A farm that's only the person's is only mentioned.
  - The request is never blocked. With a farm still unhanded, the question warns for each one (`farms.skipWarning`: «Ако продължите, „{farm}“ ще остане без собственик и никой няма да може да назначи нов.»), and its button reads «Продължи без предаване».
- **After screening web #3792:**
  - The server leaves machine operators out of `candidates`. «Механизатор не може…» shows only when `excludedMechanisators` > 0.
  - `needsSecondFactor`: the farm's code is owed, so `candidates` is empty, which doesn't mean nobody is eligible. The farm says so and offers «Въведете кода», which opens the farm's code prompt. After an accepted code the list is read again, and the person chooses as usual. «Никой не може…» is never shown for it. `MFA_REQUIRED` on the POST stays as a fallback.
  - New fields are decoded tolerantly: missing or odd reads as 0, nil or false.
  - A farm is also listed when its only other owner is suspended, leaving or erased. Erased accounts don't count in `otherActiveMembers`. That's the server's rule; the phone shows what it's sent.
  - «Само Вие сте…» shows only with no other members. With members but no candidates, the farm says nobody there can become owner right now.
  - One confirmation before the handover names the person and the farm, and says the change takes effect at once and isn't reversed if the deletion is cancelled.
  - The picker shows name and role. It adds the optional `email` when the name is missing or shared.
  - `MFA_REQUIRED`: the farm's own code prompt opens right on the step, without opening the farm, and works from the recovery screen too. It uses the farm's `POST /api/t/{slug}/security/mfa/challenge/verify` and has its own non-listening `FarmSecondFactor` instance. The handover is sent again once the code is accepted. The server recomputes what the session owes on every request, so no new tokens are needed.
  - Session-wide sign-in for a frozen person: `/api/auth/native/mfa` → `finishTokenSignIn` → `/me` → `stateAfterSignIn` lands on the recovery screen. The server exempts that route.
  - The warning says administrators keep their rights, and that the owner and the ability to appoint one are what's lost. The farm and its records stay, but its public page is taken down (coordinator, 2026-12-22).
  - A handover whose answer is lost never says "not handed over". Lost means no answer, a 401, a 5xx or `FARM_NOT_OWNED`, as on the web (#3792); another device's handover also answers `FARM_NOT_OWNED`. The row says «Не знаем дали „…“ е предадено — проверяваме.» in the warning colour, and reads the list again. That read decides:
    - farm gone from the list: nothing is needed before the deletion any more. The row says «Стопанството вече има друг собственик или не изисква действие.» in place, naming nobody. The server lists a farm only while the person is an active owner and no other owner has a usable account, so the farm also leaves the list when another owner becomes usable or the farm is deleted. The new owner is named only after a confirmed 200;
    - farm still listed: «Собствеността не беше предадена. Опитайте отново или изберете друг човек.»;
    - the read fails: «Не успяхме да проверим дали „…“ е предадено. Проверете отново, преди да опитате пак.», with «Провери отново», which reads the list again and sends nothing.
  - A definite refusal (a 409's ineligible candidate) is said at once and the list isn't read again.
  - A deletion request whose answer is lost to a timeout or a 5xx says «Не знаем дали заявката е получена — може да е записана. Влезте отново, за да проверите.», in the warning colour, with «Влезте отново» (sign-out; signing in shows the recovery screen if it was recorded). A 401 already ends the session with «Сесията Ви е прекратена…».
  - The sign-in screen after a recorded request uses #3792's `login.deletionRequested` and `…NoDate` (with the server's `graceDays`). The way back is the phone's own, «влезте отново и възстановете профила»: the web's «Профил» → «Сигурност» is its own page. The suspended screen uses `suspended.erasure.pending`.
  - After a successful cancel, no "scheduled for deletion" notice stays. The recovery screen gives way to the farm, and a pending deletion still on the held `/me` (if the refresh failed) is dropped in the same turn. A suspended person sees «Изтриването е отменено…» without the date. Checked in code (`AuthClient.restoreAccount`, `CurrentUserStore.deletionCancelled`); unchanged here.
  - **The handover's question and code sheet** sit once on each `List` (`FarmHandoverPrompts`), never on `ForEach(farms)`, whose modifiers go to every farm. The question pins the person chosen when it was asked; after a farm's code, only that farm's refused handover is sent again, to that person. «Не сега», or another farm's code asked for, drops it. A list read again keeps the farms already finished on this screen, so «… вече е собственик» stays.
  - **A farm's code before the cancel** (agri-saas #3792, merged as 4ce82cb0e). A farm that requires a second factor refuses `DELETE /api/account/deletion` with `403 MFA_REQUIRED` until the session presents it, and names the first farm still owed in `error.params.tenantSlug` (absent when unknown; spec in `helpers.ts`, code in `getUserCtx` and the Edge's `forbiddenJson`). `POST …/security/mfa/challenge/verify` accepts a suspended session. «Отмени изтриването» and «Възстанови профила» both sort the refusal through `AuthClient.cancelRefusal`:
    - With a slug: `suspended.erasure.codeNeeded` and that farm's code sheet (`CancelSecondFactorPrompt`, its own non-listening `FarmSecondFactor` with the `.cancelDeletion` words: `codeLabel`, `codeSubmit`, `codeWrong`). The farm is named from this session's farm list, or by its slug, as the web does for a farm its page didn't list. An accepted code sends the cancel again by itself; a second farm still owed is named by the next refusal. «Не сега» leaves the sentence and the button.
    - Without one: the phone's own «…Влезте в уеб приложението, въведете кода и отменете изтриването оттам.»
    - **No authenticator for that farm:** `verifyMfaChallenge` answers 400 `MFA_NOT_CONFIGURED`. On the handover's and the farm's own prompt it says the phone's «Стопанството изисква код, а не сте настроили приложение за кодове. Настройте го от уеб приложението и опитайте отново.» The sheet then shows `codeNotSetUpNoAddress` and the privacy page as «данни за връзка», and asks for nothing. The web names `PRIVACY_CONTACT_EMAIL` when set; the phone doesn't know the server's, so it is always the no-address form.
    - **A 429 on the code:** the limiter sends `retryAfterMs` in the body and no `Retry-After`, so `APIClient.bodyRetryAfter` carries it, rounded up. Said as «Твърде много опити. Изчакайте {seconds} сек. и въведете нов код.», the web's `codeWait`. On the farm's own prompt too.
    - None of these is final; the button stays.
- **Recovery screen:** «Предай стопанствата си» opens the same step while the deletion is pending, shown only when such a farm exists.
- **Writes:** NOT FIRED from development, CI or A11yShots. A handover changes who owns a farm.
- **Strings:** from agri-saas #3792 at its merge 4ce82cb0e (`farms.confirmBody` now says the new owner is emailed; `mechanisatorNotePending` on the recovery screen's sheet), `FARM_NOT_OWNED` and `HANDOVER_CANDIDATE_INELIGIBLE` included. The phone's own: «Изберете» (the picker's empty choice), «Предай стопанствата си» (the recovery screen's button), and the neutral sentence for a farm gone after a lost answer.

### Matched — unsent work before deleting the account (2026-12-28, agri-saas #3796)

- «Изтриване на профила» says, above the request, how many records are still
  only on this phone and how many of them cannot go now (refused, or waiting for
  a choice in their task). It is the banner's own queue: every farm, this person
  only.
- «Първо синхронизирай» sends them and says whether everything went. During a
  pause, or in a build the server refuses, the banner's reason stands in its
  place. The deletion is never held back.
- The website's words, but for «записи» where it says «промени и снимки»: the
  phone keeps no photographs in its queue.
- The website hides the button without a signal. The phone doesn't check for one
  first: it tries, and says that not everything was sent.
- «Можете да опитате отново» is said only with the button there to try with;
  otherwise «Не всичко беше изпратено.» alone.

### Built — how to object, on the suspended screen (2026-12-28, agri-saas #3863)

- The suspended screen says that the reason goes to the registered email, and to
  write to us if the decision looks wrong. «Контакт» opens the website's public
  contact page (`/dsa-contact`), which works while suspended.
- The phone doesn't name the address: no answer it reads carries one today. The
  website's own page is getting the same sentences and does name it. When `/me`'s
  `403 ACCOUNT_SUSPENDED` carries the address, the phone can show it too.
- The reason itself is not on the screen, on either.

### Built — consent v3 and the logo (owner ruling 2026-12-22; agri-saas #3802, live 2026-12-23)

- **Consent v3** names the logo among what becomes public (logo only, no photographs). The server publishes images only under an agreement to v3 or later. If the phone had stayed on v2, publishing again after a withdrawal would have recorded v2 and dropped the logo. Text and version were copied together, and the hash test moved with them.
- **A farm that agreed to v2** sees v3, with «Текстът за съгласие е обновен…», before its next publication.
- **`logoWithheld`:** on a live page whose logo the server keeps off, «Публикуване» shows the web's notice and «Прочети и потвърди». That opens the consent sheet, which records v3 and publishes again. The field reads tolerantly: missing or odd is false.
- **Final web text:** the v3 body is byte-identical to agri-saas #3802 at its merge 3b5215c5b; exactly `v3` is sent, as a newer version is refused with `FARM_BRAND_CONSENT_VERSION_UNKNOWN`. The recovery screen says `account.security.deletion.pendingPublicPage`: restoring doesn't republish a page the deletion took down. On a live page the stale note is `consentStaleLive` («Страницата остава публична…»), as on the web. The notice and its button are the web's final Bulgarian. The phone ships Bulgarian only, so the English v3 body isn't copied.
- **No photographs:** the phone never sends `photoMediaHashes`; any value is now refused with 400 `FARM_BRAND_PHOTOS_UNAVAILABLE`. «Публична страница» draws the gallery only when `photoUrls` isn't empty, and an empty list is the expected answer.
- **Not built:** uploading or showing the logo on the phone.

### Built — AI consent with two switches (owner, 2026-12-22; agri-saas #3789, live 2026-12-22)

- **Why:** the 2026-12-21 text said only what the person sends goes to the provider, but the assistant also sends the farm's records, the conversation so far and remembered notes. Version `2026-12-22`, so everyone is asked again.
- **Two switches, both off at first and never set for the person:**
  - «Функции с ИИ» is the first.
  - «Асистентът да вижда данните на стопанството» works only while the first is on, and turning the first off turns it off.
  - «Запазване» stays disabled while the first is off; «Не сега» sends nothing.
  - One `POST /api/account/ai-consent {agree, version, extraData}` records both.
- **Профил:** the same two switches.
  - The first on opens the question, so the words are read first. Off is `DELETE`, which withdraws both.
  - The second has its own `POST` / `DELETE /ai-consent/extra-data`.
  - The footer says which way the farm's data stands. The server keeps the data out when the second is off; the phone only shows it.
- **`extraData` on the wire:** always sent on `POST /ai-consent`, true or false, because the server requires a boolean.
- **Facts the app writes itself go on the second switch only.** «Анализ на риска» puts the parcel's crop, area, readings, yields, work and weeds into its question.
  - With the second switch off or unknown, nothing is sent. The sheet asks for that switch in the intro's place, then sends the question once it's on.
  - The person can still type their own question meanwhile, which needs only the first switch.
  - `testEveryQuestionTheAppWritesIsGatedOnTheSecondAnswer` derives the writers from the source, so a new one fails until it's gated.
- **The field overview moves to the second switch** (owner, 2026-12-22). The server builds it from the farm's crops, areas and readings.
  - It's read only when the second answer is yes; while that's unknown, nothing is asked.
  - With the first switch on and the second off, the block explains why and offers «Включване», the same setting as in Профил. The overview is read once that's on.
  - The server refuses it with `AI_EXTRA_DATA_CONSENT_REQUIRED`, with `{provider, currentVersion}`. That code's sentence names the provider, and it turns only the second answer off locally.
- **Still on the first switch:** the photo hint (the person's photo) and the invoice scan (the file the person chose).
- **Words:** `aiConsent.*` and the three `errors` codes are word for word from agri-saas #3789's merge f6a767457 (live 2026-12-22). The sheet follows the web's order:
  - the intro;
  - «Функции с ИИ» over its list of what each feature sends;
  - «Асистентът да вижда данните на стопанството» over what it adds;
  - the training sentence, «Можете да промените…» and the privacy link.
  - In Профил: «Включени от {date}.», «Включено от {date}.» and «Първо включете „Функции с ИИ“.»
- **Contract, checked against the spec at f6a767457:**
  - `POST /ai-consent` always sends `extraData`. Both POSTs answer an outdated or missing field with `400 AI_CONSENT_VERSION_MISMATCH` carrying `currentVersion`, not a 409.
  - `POST /ai-consent/extra-data` is refused with `403 AI_CONSENT_REQUIRED` while the first switch isn't current.
  - `AI_EXTRA_DATA_CONSENT_REQUIRED` is reachable only on the field briefing.
  - The route snapshot is refreshed at that commit; it adds `/api/account/ai-consent/extra-data`.
- **The phone's own words:**
  - A wording newer than this build's says «Обновете приложението» where the web says to reload the page. `AI_CONSENT_VERSION_MISMATCH` says the same.
  - A server older than this build's wording is refused locally: «Функциите с ИИ не могат да се включат в момента.»
  - The «Анализ на риска» ask, which the web doesn't have.
- **Against a server before #3789** (`currentVersion` 2026-12-21, no `extraData`):
  - nothing is agreed from this build;
  - a person who agreed to 2026-12-21 keeps the AI features, but the overview and «Анализ на риска» wait for a second answer that server can't record.
  - So this build shipped after #3789 was live.
- **Older builds after #3789:** the server's 2026-12-22 is newer than their wording, so they say «Текстът на съгласието е променен. Обновете приложението…» and send nothing. One that posts before it has read the state gets 400 `AI_CONSENT_VERSION_MISMATCH`, which says the same sentence.
- **`extraData` on the way in** is decoded optionally: a server before it, or an odd value, reads as off.
- **Never consent to unseen words, in either direction:**
  - A server newer than this build says «Обновете приложението».
  - A server still on 2026-12-21 says the AI features can't be turned on right now, and nothing is recorded.
  - A server `AI_CONSENT_VERSION_MISMATCH` is said the same way, by which side is behind.
- **Strings:** the web's, at #3789's merge f6a767457. The phone's own are listed above.
- **Routes:** the snapshot is refreshed at f6a767457 and carries `/api/account/ai-consent/extra-data`.
- **The phone is the only gate for «Анализ на риска»'s facts.** The server can't tell them from typed words.
  - So the sheet reads `GET /api/account/ai-consent` right before sending, and sends only on a fresh yes.
  - A failed read says «Настройката не можа да се зареди…» with «Опитайте отново».
  - A question the person typed meanwhile stays in the composer.
- **A stale answer can't undo a write.** A `/me` (or our own read) that started before or during a consent write is not adopted after it (`AIConsent.writeMark`). Otherwise a `/me` started before «switch off» could answer after it and turn the switch back on.
- **The second switch is never turned on without its text.** `farmDataBody` is shown everywhere it can be turned on: the consent sheet, «Анализ на риска»'s ask, «Дом»'s overview block, and Профил under the switch.
- **«Към разходи» in «Документи»** asks the consent question first, as «Нов разход» does before its scan.
- **Offline, cold launch:** the field overview isn't shown from the cache until the consent state is known.
  - It's read from a fresh `/me` or `GET /ai-consent`, and the consent is kept in memory only, never on disk.
  - So a launch with no signal shows no overview, where it used to show the cached one.
  - Accepted by the coordinator's review, 2026-12-22. The rest of «Дом» shows from the cache as before.

### Built — a page taken down by moderation (agri-saas #3759)

- `GET /farm-brand`'s `removedByModeration` (false when absent). While it is true, «Публичен профил» shows the web's notice in place of «Страницата е публикувана», the share kit, «Карта за печат (A6)» and «Отвори страницата», even though `published` may still read true.
- «Публикувай» is not offered, and «Промени адреса» is disabled with a footer saying why: the server refuses both (409 `FARM_BRAND_REMOVED_BY_MODERATION`, said in its own Bulgarian). «Спри публикуването» stays while `published` is true, and its ask says what it means here: «Страницата вече е свалена. Ако спрете публикуването, тя няма да се върне сама, когато решението бъде отменено.» Saving the text still works without bringing the page back.
- Logo and photos are not built yet: their contract comes later.

### Built — the share kit (P6.9, owner ruling 2026-12-21; agri-saas #2774, #2772)

- **One composition, the web's `shareKitForMessage`:** the text, ` — `, then the url last (chat apps preview the final url). No url means the text alone. Viber and WhatsApp get it encoded as `encodeURIComponent` does (`ShareKit`).
- **The channels (`ShareKitButtons`):**
  - «Изпрати във Viber» (`viber://forward?text=`), shown only when `canOpenURL` says Viber is installed (`viber` in `LSApplicationQueriesSchemes`);
  - «Изпрати в WhatsApp» (`https://wa.me/?text=`), always, as it opens WhatsApp's web page without the app;
  - «Сподели…» (the share sheet: the link with the words beside it, or the words alone);
  - «Копирай връзката», or «Копирай текста» when there is no link.
  
  Each only opens a picker or the sheet; the farmer chooses the recipient. Nothing is sent from the phone.
- **Where:**
  - «Публичен профил», once published: the kit beside the A6 card, the farm's name then `/f/{handle}`;
  - a farm's public page: the kit in the toolbar's «Сподели» menu, uncounted as on the web (sharing another farm's page is not this farm's share);
  - an open listing: «Сподели обявата» asks `GET /exchange/listings/{listingId}/share` on the tap, never deriving it from the screen. It shares the `/f/{handle}` of the farm that published the listing (the buyer's on a «Купува» listing), or the line alone when that farm has no page; the footer names neither side. The line is the web's `listingMessage`: «Продава: Пшеница, 100 т, 200,50 €/т», «Пазарна / по договаряне» without a price. Only the server's target is kept; the line is built from the listing on every draw, so an edit made with the pencil while the kit is open goes out with the new price.
- **Refusals on a listing:** `PAST_DUE_RESTRICTED` is a statement, no payment route (App Store 3.1.1). `LISTING_NOT_FOUND` (any hidden state) says the listing is no longer active. Either way the control goes. Any other failure keeps it, to try again.
- **Usage:** `profile_share_native` / `_viber` / `_whatsapp` / `_copied`, `profile_card_downloaded`, and the four `listing_share_*`. Never the handle, the listing or the recipient. The share sheet is counted on the tap, as `ShareLink` reports no completion.
- **Not mirrored:** the web's on-screen QR. The phone's QR is the server's A6 card, one encoder for the one address, and a listing has none.
- **The publish prompt** («Публикувайте стопанството си», agri-saas #2782): built once the read arrived (#3761, `GET /farm-brand/prompt`). See the next section.

### Built — the publish prompt on «Дом» (agri-saas #2782, #3761)

- **Whether to ask is the server's.** `GET /farm-brand/prompt` → `{prompt}`, true only for an owner or admin, with the flag on, on a farm that has neither published nor declined. The card has no rule of its own. It is asked unconditionally, as the route's author asked (it never refuses for the flag), and any failure or odd body means "don't ask".
- **Where:** a card row at the top of «Дом», under the notification ask. The web's words, its two lines and its two ways out:
  - «Към публичния профил» pushes the editor (`AppRoute.publicProfileEditor`). A page published there ends the card on the way back, with «Дом»'s own reload. The card itself publishes nothing, because the consent is shown in full only in the editor.
  - «Не сега» hides the card at once and sends `PUT /farm-brand/prompt {dismissed:true}` without waiting. A read already in flight can't bring it back; only a failed PUT lets it return. It is kept per farm, so no device asks again. A failed write costs one more prompt, as on the web. NOT FIRED from development: it is the farm's own answer.
- **Usage:** `profile_prompt_shown` once per screen, and `profile_published` in `FarmBrandAPI.publish()` once the server took it, so the editor and the consent sheet count alike.
- **Unverified:** the card on a real farm. The synthetic fixtures serve no `/farm-brand/prompt`, so A11yShots never draws it.

### Decided — ✨ on a block's map, and the orthophoto without white (owner, 2026-12-21, #868, #845)

- **✨ (#868):** under the magnifier only while the map is full screen. In the page it keeps the page's bottom-right corner, below the map (`placesAssistantBelow(mapFullScreen)`).
- **White areas (#845):** МЗХ flies the country in parts, a part a year, and one year's image is white outside its part. A tile across two parts came back half white at zooms 10 to 12. The server now fills it from the other years; where no year has a photo it is plain ground.
- The phone kept tiles for 60 days, so the folder moved to `ortho-tiles-v2` and the old one is deleted on the first write.

### Decided — the boxes' spacing and corners (owner, 2026-12-22, #892)

- **32 pt between two boxes**, bottom rule to top rule, on every page with boxes (it was 16 to 18). The owner's words on «Наклон»: «Increase the spacing between the sections a bit more and close the borders at the corners a bit more»; sample «В» of four.
- **6 pt open at each corner** (it was 20). The rules stay straight and thin toward their ends.
- **A heading on two lines** is centred on its rule and takes real room, so it no longer touches the box above.
- **One place:** a scrolling page stacks its boxes in `FormSections`, a List uses `FormListSection`. `FormLegendPlacementTests` measures both as drawn; `FormBoxTests` fails on a page that spaces its own.
- **The map marker's two sheets** drew their boxes inside a form's card, with a patch of the page's colour behind each heading. They now sit on the page like the others.

### Built — the gaps found before the App Review build (2026-12-23, #898, #899, #900)

- **The key screen asks again (#898).** As it appears and on every return to the app it refreshes the token and reads `GET /api/me/farms`. It does not read `/me`, which is past the hold and never says `ACCESS_KEY_REQUIRED`. Let through, it moves on as after a spent key, to the terms or the age if they are owed. No automatic ask while the token is under two minutes old, and a failed one leaves the token usable for «Продължи». One ask per two minutes once the server answered (the refresh route allows ten per quarter of an hour). No answer is said, with «Провери отново».
- **Борса's live signal (#900).** «Обяви» (list and map) and «Моите обяви» read again on a `listing` frame: 2 seconds after the first, then at most every 30. Only at the top of the list; further down the change waits until the reader comes back up, because a `List` would otherwise move under them. All the pages on screen are read again, and a failed read changes nothing.
  - Not covered: an open listing's own page, and signals sent while the app was in the background (the server keeps none). Pull to refresh works as before.
- **What moderators can do (#899).** The review notes no longer claim a channel ban. Nothing on the server sets one before agri-saas #3785.
- **Unverified:** no held account has been let through on the real server, since registration is not open yet, and no live signal has been watched on a phone.

### Built — a farm joined in the browser opens at once (2026-12-23)

- **The gap:** the access token lists the person's farms as they were when it was minted, and the server's edge checks that list. After an invitation accepted in the browser the phone listed the new farm, and every request to it was refused for up to 15 minutes. Only a farm created on the phone marked the token.
- **The mark:** a farm new to `GET /api/me/farms` marks the token (`Tokens.farmsStale`), and the next request refreshes first. A mark and not an expiry: if the server puts that refresh off, the other farms go on with the token in hand.
- **The refusal:** a farm joined while the app was closed is caught by its first 403, `cross_tenant_access_denied` or, for a person whose first farm it is, `no_tenant_access`. One refresh and one more try, then none for that farm for 5 minutes, as a farm the person has left answers the same.
- **A refresh answered 429** never signed anybody out, but every later request asked again. Now the next ask waits for `Retry-After`, and never longer than 60 seconds: the server's lockout is by address, which the phone may have left. A pull, a press or another network tries once at once.
- **Unverified:** no invitation has been accepted against the real server, and no live 429 has been met.

### Built — Google and Apple on an existing account (2026-12-23, agri-saas #3872)

- **Why:** «Вход с Apple» with «Hide My Email» matches no account, so a farmer who already had one got a second, empty one. Sign-in itself stays Google and Apple only (owner); there is no email button.
- **«Вход с Google и Apple» in Профил**, above «Passkey»: what is connected, «Свържете …» and «Премахни». Apple uses its own sheet with the server's nonce and no scopes; Google uses the private browser sheet that sign-in uses. The answer is a one-time code that only this session can spend.
- **A sign-in that opens another, empty account** is moved here only after a yes, with the same code. One that opens an account in use, or one with an invitation waiting, is refused with what to do.
- **A lost answer** is asked for once more with the same code. The list is read again after every change that was sent.
- **A recent sign-in:** the server takes these changes, and adding or removing a passkey, only within 15 minutes of signing in. A token refresh does not count. Both pages then offer «Изход», instead of «Опитайте отново». This is also what `addProof: SIGN_IN_AGAIN` shows now. The words name no number of minutes, because the passkey check says ten and #3872 fifteen.
- **No «Изход» there for an account whose only way in is Microsoft** (no Google, Apple or passkey): Microsoft has no button any more, so leaving would lock the person out. Both pages say to write to us, with the contact page.
- **Guidance for the second account:** the key and terms screens say it when the server reports that this sign-in made a new account on a hidden address (`newRelayAccount`, kept with the tokens until the holds end or there is a farm, as the terms can be asked again later). The sign-in screen says it beside Apple's button, and the no-farm screen says it to everyone.
- **Differs from the web:** the app has no «Сигурност» page, so the words name „Профил“ → „Вход с Google и Apple“.
- **Unverified:** nothing has been connected, moved or removed on the real server, and neither sheet has been opened on a phone.

### Built — «Моите сигнали», and deleting my own channel post (2026-12-23, agri-saas #3876)

- **«Моите сигнали» in Профил:** each report, its reason, its number and where it stands. Never behind the blocking flag. It says whether we acted, never what was done, since that concerns somebody else. A kind or a status this build has no word for leaves its own line out. This row and «Блокирани потребители» are hidden only from a person who is a MECHANISATOR in every farm, because the server refuses them both.
- **«Изтрий» on my own post or reply** in a channel, from its menu. It asks, then holds «Отмени» for 5 seconds (20 under VoiceOver or Switch Control) before anything is sent, because the server has no way back. The post keeps its place and its answers and reads «Публикацията не е налична.»
- **When it can't be deleted** after «Отмени» has gone, every stack says so, with the reason, until it is closed: the person was told it was deleted and may be anywhere by then. A lost answer is asked for once more. If that is lost too, it says it is not sure, and the thread reads the post again.
- **A reply sent to the channel too** is two posts on the server and nothing in either says so. The question says the copy is deleted separately.
- **Signing out, or iOS ending the app, inside the window** sends nothing, and the post stays.
- **Unverified:** no post has been deleted on the real server.

### Built — adding the ЕИК later (2026-12-23, agri-saas #3874)

- **Where:** «Профил на стопанството», for an owner or administrator of a farm with no number and no claim (`eik` empty and `eikVerification` `NONE`). The wizard already promised it.
- **Once:** afterwards only staff change it, so the digits are shown back in a question first. Ten digits (an ЕГН) can't be sent.
- **After it:** the profile is read again and shows «В процес на проверка». It never says the number was accepted. A lost answer is never sent again by itself: the profile says whether it was filed.
- **Differs from the web:** the question before sending, and the note about ten digits.
- **Unverified:** no number has been submitted to the real server.

### Matched — no download for a role without the export right, and leaving Sign in with Apple (2026-12-24, agri-saas #3877)

- **The right:** the server refuses every export and generated file to a role whose `reports.export` is off. The phone reads `permissions.canExport` for the open farm (`CurrentUser.mayExport`). Not told, as from an older server or a farm remembered before the field, still offers it.
- **Hidden without it:** «Дневник (PDF)» over the journal; «Изтегли PDF» and «Дневник на стопанството» on an entry; the same button, and the note that promises it, after recording; «Файлове за СЕУ и GPS» on «Карта» and on a block's map; the whole ФБ selection, since it leads only to «Изтегли за СЕУ»; and the ДНЕВНИК the assistant offers. Holding a ФБ then adds a marker, or does nothing for a person who may not add one. A screen left with no action has no button in the bar.
- **Not hidden:** documents and photos somebody uploaded, reading an invoice, a public page's share kit and its printed card. The server does not gate them by this right.
- **Custom roles:** the server sends the custom role's own export right as `canExport`, on `/me` and in the farm list. A server older than 2026-12-24 answered from the base role alone; there a hidden or a refused button could be wrong, and the refusal is a sentence that can be read.
- **«Изтриване на профила»** ends with how to remove Agrent from one's Apple account, in the web delete screen's words. Since 2026-12-28 only where the server cannot end the link itself (agri-saas #3881, at the end of this file).
- **Unverified:** written without Xcode, so not compiled or run by its author: CI is the first build. No role without the right has been signed in on a phone.

### Matched — a create pressed twice makes one record (2026-12-24, agri-saas #3896)

- **What changed:** seven creates sent no `Idempotency-Key`, or a new one on each press: a new listing, a task saved as a template, a БАБХ notice, «Нов блок» in the import, a map marker, a machine added with its tracker, a drawn landscape feature. Each form now keeps one key while its content is unchanged (`CreateKey`), and the server answers a repeat with the record the first press made.
- **When the key ends:** the create worked, the content changed, or the server answered `IDEMPOTENCY_KEY_REUSED`. A marker whose photo failed keeps its key, so «Запази» again reaches the same marker.
- **Not retried by itself:** the phone still never repeats these on its own. A listing with no answer still says «Неясен резултат», and an offer typed again in a new form is a new offer.
- **Not covered:** the tracker itself; the server does not answer that create once yet.
- **Unverified:** no listing was sent. An older server ignores the key and behaves as before.

### Matched — the assistant opens any screen (2026-12-24, #909)

- **44 screens by name** (`AssistantDestination`): every surface, every «Меню»
  and «Админ» page, and a diary record, task, block, parcel, channel or
  machine by its id. The names are the server's
  (`Tests/Contract/assistant-actions.txt`, refreshed by
  `scripts/refresh-assistant-actions.sh`), and they go out in
  `X-Agrent-Actions`, so the server never offers one this build lacks.
- **By itself only when the server says so** (`mode: now`: a clear request,
  one match, no strangers' text read); otherwise a button, and up to five when
  several fit. Never over an unsaved form: then the button waits and says why.
  A page out of reach says why (role, switched off) and is not a button.
- **«Назад към разговора»** stands where ✨ was until the conversation is
  opened again.
- **Filters**: diary type and crop, task status and term, cost category,
  exchange crop and oblast. What a screen cannot filter by (a diary status, a
  period, bought or sold) is said under the button.
- **What is open is sent with the question** (`OnScreen`): the task, the diary
  record or the parcel by id, a list's filters as codes. The server reads the
  record as the person; the AI provider is told only that one is open.
- **A mechanisator has no ✨** until the server's flag for them is on (#915,
  below), nor ever the analysis under «Риск».
- **Not yet**: an expense, a document, a stock item and a ЕПОРД notice by id
  (no server screen for them, agri-saas #3897 follow-up); pages only the web
  has (#910); undo for a switch such as «Тема».
- **On the server:** live since 2026-12-25 (agri-saas #3937).
- **Unverified**: a real answer from it on a phone.

### A mechanisator's assistant (2026-12-28, #915)

- **Off until the owner turns on `assistant.mechanisators`** (agri-saas #4072),
  beside `assistant.enabled`. The web never gives this role an assistant
  (owner, 2026-12-26), so this is the phone's alone.
- **Four things**: their own tasks, the map, risk and «Профил», in writing and
  by voice. The server refuses the rest, whatever the phone asks.
- **On their one screen**: «Задачи» and «Карта» both open it, «Риск» opens
  over it. It filters by nothing, so opened for
  «днес» it says that these are all of their tasks.
- **A prepared comment on a task** is the only form shown. No paper clip, and a
  file sent from another app is refused with the reason.
- **No «Минали разговори» in the chat**: one from an earlier role is not
  continued by the server. They stay in «Профил», to read or delete.
  None is gone on with there either, so nothing is asked while the flag is off.
- **A role changed while the app is open** begins a new conversation.
- **No «Кратък анализ от Агрент» under a parcel's risk**: its question carries
  yields and treatments.
- **Unverified**: a real answer on a phone.

### Matched — «Склад» and a delivery by the assistant (2026-12-24, #905)

The owner asked the assistant «Можеш ли да добавиш в наличности 100 кг белите» and was told it could not, and the phone had no warehouse to do it in either.

- **«Склад» in the menu,** under «Стопанство»: products (lots of one product added up), name, kind, total, «под минимума» or «под нулата», a search. For every role but a mechanisator's, on a farm with the INVENTORY module; until «Дом» has said which modules a farm has, the row shows and the server decides. «Ниски наличности» on «Дом» opens it.
  - **Never a total across units.** A product with lots in kilograms and in litres says both.
  - **Every page is read** before anything is added up. If a later page fails, the screen says the quantities may be incomplete.
- **A product:** its lots, each with what is left, when it came, its expiry and price («без цена» when there is none, never 0). «Преброй» takes what the person counted and sends the difference with a reason; the lot is read again first, and if it moved meanwhile nothing goes until they have seen the new figure. «Въведи цена» sets or corrects a price.
  - **A lot that cannot be read** is left out, and the screen says the quantities may be incomplete.
- **«Нова доставка»,** the «+»: product (searched among the farm's, or «Нов продукт» in place), quantity in the units of its measure, price per unit or in total, day, supplier, batch and expiry, and «Запиши и в „Разходи“» when there is a price. One request, `POST /inventory/receipts`, with one key per content: a retry after a lost answer is the same delivery. It then says what the stock was and is.
  - **An answer lost on any of the three tries of one tap** is «Неясен резултат», even when the last try only had no signal. The fields are then locked to what was sent.
  - **The rest of the form comes after the product.** A reason it cannot be saved stands in the box it is about.
  - **An expiry date is picked, never filled in.** A product kept in a dose rate (кг/дка) is said and stopped: its unit is changed on the web.
- **The assistant** prepares a delivery (`kind: "stock_receipt"`), and «Отвори доставката» opens that form over the conversation, filled in. The same name, whatever its case and spaces, is chosen; near names are only offered; an unknown one becomes a new product. A unit the product cannot be kept in is shown, never converted.
  - **A delivery whose answer was lost keeps its form** for as long as the conversation: the button opens the same one, and says it may be saved already. A form filled in anew is another request to the server, and could book it twice. The expense from an invoice still has that gap (`InvoiceReviewView`).
  - The question carries `X-Agrent-Proposals`: the kinds this phone opens, from the one list the decoder uses. An older phone sends none and is prepared no delivery.
- **Saved is saved, for every kind:** the button becomes «Записано» for the rest of the conversation. Before, a saved entry or expense was still offered, and a second tap opened it again. Kept in memory under the turn, with none of its words. An entry that waits on the phone for a signal says that instead.
- **The conversation at the accessibility text sizes** opens full height and puts the keyboard away when scrolled. At half height there was room for one line of an answer, and the button of what it prepared was out of sight. At any size an answer that prepared something puts the keyboard away and brings that button to the middle, not to the end of its note.
- **A locked menu is not gold** (`MenuPicker`, for every form): the unit of a delivery whose outcome is not known cannot be changed, and gold said that it could.
- **A risk analysis' prepared entry** now opens «Нов запис» too. Its button did nothing.
- **Differs from the web:** a count is typed as what is there, not as a change; the mechanisator's screen has none of it.
- **On the server:** `POST /inventory/receipts` is live since 2026-12-25 (agri-saas #3918). The proposal and the header are agri-saas #3929: until it is live the assistant prepares no delivery, and the form is opened by hand. The usage event for `/inventory` is dropped until the server lists the screen.

### Matched — the assistant fills in the app's forms (2026-12-25, #907)

- **Several forms in one answer,** each under its own button and each with its own «Записано». A day told in one go («орах, пръсках, намерих плевели») is several records, and saving one leaves the others to be saved.
- **New forms it fills:** a task (type, term, parcels, person), a note on a parcel, weeds (with day and note), a crop or its yield, and closing a task with its three questions answered.
  - **A yield goes to the crop already recorded for the year.** The seasons are read before the form opens; if they do not load, it says so and offers to try again. The form also says the yield already recorded.
- **Corrections of a saved record:** a task, a diary record (a treatment or other work), an expense, a product (name, minimum, quarantine) and a stock count.
  - **The record is read again first,** and its own edit form opens with the changes in. Each change is listed on top with a pencil.
  - **A value that meanwhile became something else** is a warning, not a silent overwrite.
  - **The right to edit is the record's own.** A task the person may not edit says so. A record that is gone says that, with a retry.
  - **A count is what was counted,** and the difference is still worked out by «Преброй».
- **Nothing is saved without the person's tap,** in their form, through the same request as by hand.
- **`X-Agrent-Proposals` names every form this phone has,** corrections one by one (`change.task`, …) and `several`. The server prepares nothing outside the list.
- **Differs from the web:** the web has no assistant. The edit forms for an expense and a product are new here and open only from the assistant so far (#921).
- **The water rate of a treatment** is said on a line and not changed: the correction form has no field for it.
- **Not yet:** a listing, an insurer's request, an offer request and a message (agri-saas #3939).
- **On the server:** live since 2026-12-25 (agri-saas #3937).
- **Unverified:** a real answer from it on a phone, and a save from one of these forms.

### Matched — the web's own pages, inside the app (2026-12-25, #910)

- **What opens:** the pages only the website has («Аренда», contracts, silos,
  yields, planning, the farm's settings), by asking the assistant, and every
  form the assistant prepares for them (`page_form`, 27 forms). The page signs
  itself in with this app's session (`/api/auth/native/adopt`) and leaves out
  the site's menu.
- **What stays out:** the subscription's pages (App Store rule 3.1.1), signing
  in, two-step verification and connections to other systems. Somebody else's
  address opens in the browser; a file is not downloaded.
- **Nothing is kept:** each page has a store in memory that goes with it.
- **Not known to the phone:** whether a form was saved on the page. The answer
  keeps its button and does not say «Записано».
- **Not verified on a phone:** signing in with 2FA, a session that ends while a
  page is up, and photos picked inside a page.

### Matched — a file attached in the conversation (2026-12-25, #911)

- **The paperclip** beside the question: camera, scanner, photos, files. The
  AI says which form the file belongs to, and that form opens (owner,
  2026-12-25): an invoice becomes expenses, a sick plant a hint, a paper goes
  to «Документи». Boundaries (KML, KMZ, GeoJSON, a zipped shapefile) open the
  import, known by their name.
- **When it is not sure, the person is asked,** and so on any failure. The
  other forms stay under the file after one has opened, so a wrong guess is
  one tap to put right.
- **Nothing is saved by attaching.** Each form keeps its own rules and button.
- **On the server:** `POST /assistant/file-kind`, agri-saas #3953. Before it is
  live every photo and PDF is asked about.
- **Unverified:** how often the AI is right, on real papers; the camera and the
  scanner from inside the conversation, on a phone.
- **«Отвори с Agrent»** (#911): a file sent from Mail, Viber or «Файлове» opens
  the conversation with it attached. A form that is open is finished first.
- **Not yet:** a share extension (#911), which needs an identifier of its own.

### Matched — an expense and a product changed by hand (2026-12-25, #921)

- **«Промени»** beside «Изтрий» on an expense's row, and at the top of a
  product's page, for a person who may write. The same two forms the assistant
  fills (#907), each reading its record first.
- **On the server** (agri-saas #3964): the figure per decare follows a corrected
  total, so the next «Нов разход» starts from the right one.

### Matched — stock used, in the calculator (2026-12-25, #906)

- **«Използвано от склада»** in the box «Разходи», folded: by kind, what no crop
  carries, what a typed cost replaced, and which products have no price. For the
  farm, and for one crop. Never added to what was paid.
- **A diary record** has «Склад»: what came off which lot, and why less did or
  nothing. Nothing is said on a farm that does not deduct.
- **«Преброяване»** in «Склад» (`stock.opening-count`, on for everyone since
  2026-12-25): what is on the shelf, and from today or tomorrow the diary
  deducts. An empty field leaves its product as it is.

### Matched — a delivery note into the store (2026-12-25, agri-saas #3899)

- **«Стокова разписка»** on the paperclip: a photo or a PDF is read into its
  goods, each opens «Нова доставка» filled and is ticked once saved. Packs of a
  printed size arrive as the kilograms they are.
- **A lost answer** keeps the note: it is shown before another paper is read,
  so no delivery is booked twice.
- **Unverified:** how well real notes are read.

### The assistant's conversation, redrawn (owner, 2026-12-26)

- **The whole height**, on the page's own colour. On half the screen iOS 27 left
  the question's bar under the title once the keyboard had gone.
- **One rounded bar** for the question, a line high, with the paperclip and the
  send button inside; while it answers, the button stops it.
- **Four questions to start with**, one tap each, once both AI answers are given.
- Pages, prepared forms and an attached file's choices are one kind of row.
- **The close button is in the header here**, not lower left as on other sheets:
  that corner belongs to the conversation.
- **Its voice** is the server's (agri-saas #3969): the answer first, briefly.

### The phone first — wind and rain as blocks of «Дом» (owner, 2026-12-26)

- «Вятър, 48 часа», «Валежи по часове» and «Валежи по дни» can be added under
  «Още блокове», with the weather page's own charts and the same place. Off until
  added.

### Matched — a table into the farm (2026-12-26, #934)

- **«От таблица»**: a .xlsx or .csv on the paperclip, or opened with Agrent,
  becomes stock, costs or field details after a check. Each row says what is
  wrong with it; the kind, the columns, the order of the dates and a missing
  category can be put right. 25 rows at a time, the same again after a lost
  answer.
- **On the server:** agri-saas #3970. An old .xls goes to «Документи».

- **A boundary file that leaves out parcels of the block** is asked about before
  they are marked as missing (agri-saas #3973): nothing changes until the farmer
  says yes. An older server imports at once, as before.

### Matched — any file of the farm, asked for (2026-12-26, agri-saas #3900)

- «Дай ми файловете за СЕУ», «ведомостта за рентата за 2025», «полицата от
  «Документи»»: the answer has a row for each, made and opened when it is
  tapped. «Дневника за 2026» is both campaigns of that year.
- A pack or a table is an export and asks for that right; a saved document asks
  for its own. What was opened is removed when it is closed.

### The phone first — three sections of a parcel's «История» are folded (owner, 2026-12-26)

- «Нитратно уязвима зона», «Елементи на ландшафта (ДЗЕС 8)» and «Риск» open and
  close by their titles. On the website they are always open.

### Matched — one product or one expense, by name (2026-12-26, agri-saas #3927)

- «Колко селитра имам» opens the product with its lots; «покажи разхода към …»
  opens the expense in its form, over the conversation. Several matches are
  buttons. «Отвори документите» opens «Документи».
- A person who may only look gets the list of expenses: one opens as a form.

### The phone first — speaking to Агрент (2026-12-26, #912, agri-saas #3902)

- **A microphone in the question's bar**: tap, speak up to a minute, tap «Готово».
  The words are the question.
- **Three switches**: `assistant.voice` for the installation, «Диктуване в
  стопанството» behind the gear on Агрент's page (in Админ until the evening of
  2026-12-26), and each person's own agreement, asked before their
  first recording and taken back in «Профил».
- The recording is thrown away once read, cancelled or refused. One that could
  not be sent waits for «Изпрати пак».
- The website has no microphone yet.

### Matched — what a treatment takes from «Склад», before it is saved (2026-12-27, agri-saas #4007)

- «Проверка» shows «От склада» (before, after) and «Струва», the server's figures;
  the website's review step has the same two rows. A correction says it too, with
  what the treatment had taken so far (agri-saas #4010); the website has no correction.

### The phone first — one tap in the conversation (owner, 2026-12-26, #907)

- A new task, a note on a field and a comment on a task are saved from the
  conversation: «Запази», five seconds of «Отмени», then the request. The website
  opens their forms. Everything else keeps its form on both.

### Matched — a new and the old conversations with Агрент (owner, 2026-12-27)

- «×» and «≡» on the left of its bar, «+» on the right, on both; on the phone
  beside the gear. «≡» opens «Минали разговори»: a chosen one takes the place of
  the one on screen and the next question continues it. A swipe deletes one.
- One had in another farm is read, and continued only there, on both.
- «+» is always shown, and works once something has been asked.
- «Какво помни Агрент» in «Профил» keeps the list too, and «Изтрий всички».

### Matched — «Почвен анализ» on a parcel (owner, 2026-12-27, agri-saas #4012)

- The laboratory's figures with the units of its report, in «Грижа» on «История»
  and on the website's parcel page: add, correct, delete. No doses are advised.

### The phone first — Агрент speaks back (2026-12-26, #913)

- **A question that was spoken is answered aloud**, and every answer has
  «Прочети на глас», in an AI voice, on a farm whose owner or administrator
  turned «Глас на Агрент (ИИ)» on behind the same gear. Units, money and dates are said as
  words. Off for oneself in «Профил»; quiet while VoiceOver is on.
- **Whose voice it is** is chosen under that switch: two women's and a man's
  (owner, 2026-12-26), heard as soon as it is chosen.
- **An owner or administrator sees the microphone while the farm's switch is
  off**, and can turn it on there.
- **What was said is asked at once** (owner), unless something was typed before
  it. A record still opens as a form to check and save.
- Still to come: talking without touching the phone.

### Matched — the market's forms, filled by Агрент (2026-12-26, #907, agri-saas #3891)

- A new listing, a change to one's own, a request to the insurer, a request
  about a supplier's offer, and a message about a listing, in a conversation or
  in a channel. As on the web, the person publishes and sends; the consent and
  the contact are never filled in.
- **The phone's own:** a message about a listing opens the listing first, with
  the text waiting. The website opens its inquiry form, which the phone does
  not have (owner, 2026-10-01).

### Built — what follows from a field's records (owner, 2026-12-27; agri-saas #4041)

- «Какво следва от записаното» on the parcel's page, above «Земя», only when
  something follows: a waiting period that has not ended, a planned harvest
  inside one, no period recorded, a spraying that does not agree with the БАБХ
  register. «Защо?» opens the diary record and the task behind it.
- The rules are the server's. It is read each time and not kept on the phone, so
  an old «nothing» is never shown as today's. The website has the same card.

### Built — the БАБХ register on a spraying (owner, 2026-12-27; agri-saas #4037)

- Under «Продукт», from the third letter, one row of the register's names, new
  with every next letter. A tap fills in the name and its authorisation number.
  Kept on the phone, so it works without a signal. The website has the same row
  under its search.
- «Проверка» warns of what does not agree: another crop, a dose outside the
  authorised ones, a shorter waiting period, a number that is not there. Silence
  when all agrees or the register is not clear. Saving is never stopped.
- No dose and no period is offered from it.

### Built — a harvest inside a spray's waiting period (owner, 2026-12-27; agri-saas #4036)

- «Проверка» of a harvest and the parcels of a new «Жътва» task warn of the
  recorded sprays whose карантинен срок has not ended, with the first allowed
  day. A spray with no period recorded is named too. The rule is the server's.
- A warning: «Добави» and «Създай» work as before. Without a signal nothing is
  shown, and the record is kept.
- The website warns in the journal's harvest and in «Добив». Its task form has
  no parcels to choose, so a planned harvest is warned about on the phone only.

### The phone first — a hands-free conversation with Агрент (owner, 2026-12-27, #913)

- It starts from the iPhone's Action button too, or from Spotlight and a shortcut:
  «Разговор с Агрент» opens the app, the chat and the microphone. The phone's own;
  the press is the person's, as the tap is.
- «Разговор» listens again by itself after each answer. The website has the
  microphone and no such loop.
- **It goes on over the page an answer opens.** A strip in the place of «Назад към
  разговора» says whether it listens, thinks or speaks; «Край» ends it, and the
  words lead back to the chat. Where the strip cannot be seen (a form, the
  keyboard) the conversation ends and says why. A form an answer prepared ends it
  too, and so does a page of the website or a document: the answer is heard to
  its end. «Прочети на глас» pressed while it listens closes the microphone.
- **An answer that prepared something brings the chat back**, for its card and
  «Запази» are there. A page the same answer asks for is then a button in the chat.
- A lost signal does not end it while the chat asks whether the voice is on; the
  server's «no» does. Turning «Диктуване с глас» off ends it with the tap.
- **Beside VoiceOver** the microphone waits until VoiceOver has finished, and a
  short tone says that it is open. If VoiceOver moves or an announcement ends
  meanwhile, the recording is thrown away, a lower tone says so, and «Микрофон»
  opens it again (or a double tap with two fingers while VoiceOver is on the strip).
  iOS does not say when VoiceOver is talking, so the wait is by the length of what
  it reads, and a banner it reads by itself may not be noticed. **Unverified on a
  phone.**

### Matched — when each farm notifies the person (2026-12-26, #926)

- «Профил» → «Кога да Ви известяваме»: at once, once a day or not at all, for
  each farm, as on the web's profile (agri-saas #3923).

### Matched — the diary on a period, the prices on a crop (2026-12-26, agri-saas #3897)

- «Покажи пръсканията през ноември» opens «Дневник» on those days, and «цената
  на ечемика» opens «Тенденции» on barley, on both.

### Matched — the second part of «Канали» (2026-12-28, #1001; agri-saas #3858, #3785, #2938)

- **«Предложени за Вас» and «Теми».** What suits the open farm is under «Моите
  канали», which stay first here (the website has no such group). Nobody is
  joined by the app.
- **«Споменете човек»** in a new post and in a reply. The name goes at the END of
  the text: iOS 17 does not tell an app where the cursor is. A person is told
  only while their «@Име» stands in the text at sending. The website's
  «Отговорете на този човек» is not here.
- **«Полезно»** is a button on the post's own screen. In a channel's list the
  count is shown and the press is in the row's menu: a button there would fight
  the row's own tap.
- **A closed channel** is in no list, as on the website. A link or «За Вас»
  opens it, with its name and photos and nothing to write in. For
  someone who was never in it, it is not found.
- **A ban from one channel** says where its reason went, with the contact page for
  a review; a refused photo there says it is for the ban.
- **«Цени днес»** is the price of «Тенденции», by the same rule, and opens it on
  that crop. Older than 7 days it is «Последна цена». It is read each time and
  not kept on the phone.
- **Not compiled or seen on a phone when written:** the screens. The rules under
  them were run on Linux.

### Matched — four follow-ups to the website (2026-12-28, #1002)

- **An interest is answered on the offer** (agri-saas #2929). The alert about a
  first interest opens your offer, which now shows its interests under the facts:
  how much, the whole message, and «Приеми» / «Отхвърли», each behind a question.
  Accepting says first that contacts are shared, and then shows the other side's.
  «Приеми» needs an active offer; a reader sees the interests without buttons.
  They come from `my-listings`, the only answer that carries them, read live and
  never kept, and again when the app comes back to the open offer. After a lost
  answer the list is read again and decides; one that could not be read says so,
  with «Опитай пак». **NOT FIRED**: the first real answer is the owner's.
- **Organisations before deleting the account** (agri-saas #3797), beside the farms:
  one the person alone administers is named, and a member can be made an
  administrator, in the web's words. The person stays one too. A code it waits for
  belongs to some farm the server does not name, so the row says what to do and no
  prompt opens; the recovery screen's step reads the list again each time it opens.
  The phone's own word: «Избери нов администратор», when no farm is left. **NOT FIRED.**
- **«Кога да Ви известяваме»** names the four new alerts, as the web does.
- **A chapter's original title** carries its own language (agri-saas #3036), or none
  when the server gives none. That VoiceOver changes voice for it is **unverified on
  a phone**.

### Matched — the registered name beside an ЕИК (2026-12-28, agri-saas #3862)

- When the server names the company, the farm wizard says «Валиден ЕИК — {name}. Вашето ли е?» and «Да, това е моето стопанство» puts the name in the field. Without a name it says «Валиден ЕИК. Не можем да потвърдим името от регистъра.», as on the web, and goes on.
- A name from the register goes away with its number, and with a change to «физическо лице». A name the person typed or changed stays. One over 120 characters is only shown.
- The server does not say that a company is closed, so neither does the phone.
- **Unverified:** the server has not sent a name to a phone yet.

### Matched — deleting the account ends the «Вход с Apple» link (2026-12-28, agri-saas #3881)

- **On «Изтриване на профила»** the page asks the server whether the account has Apple and whether the link can be ended from a phone. Then it says that Apple will ask once more. After the person's own confirmation comes Apple's sheet, with no scopes, and its one-use code goes with the deletion.
- **Nothing about Apple holds the deletion back.** No answer from the server (five seconds at most), an older server, a closed sheet or a failed one: it is sent without a code. The sign-in screen then adds the instructions for removing Agrent by hand, or that the link is gone, or that the server will try again for days.
- **A link ended in the Apple account signs the phone out**, with a sentence saying why. The phone asks iOS when Apple's notification comes and each time the app opens or comes back. Only for a session «Вход с Apple» made on this phone: Apple's id for the person is kept with that session's tokens, is never sent anywhere, and no other sign-in has one. Only on «revoked»: «not found» and an error change nothing.
- **A session from an older version** has no such id, so it is left alone until the next «Вход с Apple».
- **An answer that was lost:** a code may have reached the server all the same. A second try asks the server again before it shows Apple's sheet, and a link found ended then is said to be the deletion's doing, not the person's.
- **Left by hand:** a person who signs in with Apple during the 30 days makes the link anew. The recovery screen says so to a session made with Apple, and how to end it, as the website does; it does not end it itself.
- **Phone only:** the website sends the person to Apple's page instead of a sheet.
- **Unverified:** written without Xcode, so CI is the first build. The rules were run on Linux with stand-ins for Apple's frameworks. Apple's second sheet, the revocation and the notification have not been seen on a phone. **NOT FIRED**: no deletion was sent.

### Matched — the note about a crop in flower (2026-12-30, agri-saas #4110)

- **On the ЕПОРД preview**, for a crop bees go to, the page says what the law bans if it is in flower that day. It never claims to know that it is, and it blocks nothing.
- **The list of crops is the website's**, copied into `BeeCrops.swift`: change the two together.
- **Phone gap:** the website also says it beside the spraying form on the map.
