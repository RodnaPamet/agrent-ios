import SwiftUI

/// The app's colour, by ROLE — and since P2.8 (agri-saas#1193) every role's
/// value comes from the design tokens rather than from a literal here.
///
/// WHERE THE VALUES LIVE. agri-saas `design/tokens.json` generates both the
/// web CSS and `Tokens.swift`; `scripts/sync-design-tokens.sh` vendors the
/// latter into `Design/Generated/` and a hash check fails on any hand edit.
/// So a colour change is made ONCE, in tokens.json, and reaches both
/// platforms — the web and this app had been choosing their palettes
/// separately, and the ochre, the green-black page and the systemGreen below
/// were three places where they had drifted apart. This file chooses WHICH
/// token answers each role; it never chooses a hex value.
///
/// WHICH THEME. The tokens have three arms: dark, light and highContrast,
/// the web's «Слънце». On the web «Слънце» is an explicit theme the user
/// picks, and it is the LIGHT palette plus a contrast overlay (agri-saas
/// `attributesFor('sunlight')` sets `data-theme="light"` AND
/// `data-contrast="high"`; the generator resolves highContrast through light
/// for that reason). iOS has no theme picker, so the system settings choose:
///
///     Dark appearance                      -> dark
///     Light appearance                     -> light
///     Light appearance + Increase Contrast -> highContrast («Слънце»)
///     Dark appearance + Increase Contrast  -> dark
///
/// The last row is the decision. «Слънце» is a white page with black ink, so
/// handing it to someone in dark mode would flip a whole dark interface —
/// system bars, sheets, keyboards — to a white app inside it. There is no
/// dark high-contrast arm to give them instead, and the dark arm already
/// passes 4.5:1 for every text role below, most of them above 7:1 (the
/// lowest is `accentDeep` at 5.11). Increase Contrast in
/// dark mode still does what it did before this change: the parcel map's
/// near-solid fills (`Map.fillOpacity(_:)`) and the per-view strokes that
/// read `colorSchemeContrast` themselves.
///
/// WHY THE ACCENT IS GOLD AND NOT GREEN, which is the load-bearing decision
/// and survives the move to tokens: green on the parcel map is DATA — it
/// encodes whether a parcel is sown. An app accent in the same family would
/// read as one more state, so the accent is the brand gold, a colour the map
/// never uses. Before the tokens the LIGHT accent was a canvas ochre
/// (#A04E1B); the web's light rebrand (P2.4) made it a deep goldenrod and
/// this app now follows it.
///
/// EVERY RATIO BELOW is WCAG 2.x, measured on the token values with
/// translucent fills composited over `Surface.page`, and `PaletteTokenTests`
/// recomputes each from the colours as the app resolves them — a comment can
/// go stale, a test of the resolved colour cannot. Columns are
/// dark / light / «Слънце».
///
/// Map colours are NOT tokens: they are data encodings tuned for sunlight
/// over a schematic ground, and the web has no parcel map to share them with.
enum Palette {
    /// Tabs, buttons, links, and the fill of the floating action button.
    /// `--brand-default`.
    ///
    ///     on Surface.page    7.91   4.90   5.49
    ///
    /// Light is the tightest pair in this file that still passes; it is the
    /// web's own measured link colour on the same cream page.
    static let accent = Color(token: AgrentColor.brandDefault)

    /// THE LOGO'S GOLD, AS A GRADIENT (owner, 2026-12-20): «apply its gold
    /// colour gradient to the mobile app styling as well … everywhere gold
    /// is». The web's `--grad-gold` runs the same way (142°, light at the
    /// top left to deep at the bottom right); its stops are NOT used as they
    /// are, because the web paints it on a dashboard number only and two of
    /// them fail as text here — `#A9760B` under the dark ink is 4.47, and the
    /// light theme's `#B98A22` on the cream page is 2.9. So each arm keeps
    /// the web's direction and hue with stops that hold, and
    /// `PaletteTokenTests` measures every stop.
    ///
    /// Two of them, for the two jobs gold does:
    ///
    ///     text  — words, glyphs, strokes on the page (`Surface.page` and a
    ///             form's `--bg-muted`): every stop ≥ 4.5
    ///                 dark   #E4C55C → #D4AF37 → #B8860B   4.79 lowest
    ///                 light  #8A6200 → #7A5800 → #6E4E08   4.70
    ///                 Слънце #7A5800 → #6E4E08 → #5E4300   5.32
    ///     fill  — a shape with `onAccent` written on it (a button, a chip,
    ///             a badge): every stop ≥ 4.5 under `onAccent`
    ///                 dark   #F6E7AC → #D4AF37 → #B8860B   5.46 lowest
    ///                 light  #8A6200 → #7A5800 → #6E4E08   5.21
    ///
    /// `AnyShapeStyle`, so a state can pick between gold and a flat colour
    /// (`ticked ? Palette.Gold.text : AnyShapeStyle(Palette.secondaryText)`).
    /// Where a single COLOUR is required — `.tint`, a UIKit colour, a chart
    /// series, a map overlay — `accent` stays: a gradient has no one value,
    /// and the map's colours are data. `GoldStyleTests` keeps every other
    /// gold through these two.
    enum Gold {
        static func textStops(_ theme: AgrentTheme) -> [Color] {
            switch theme {
            case .dark: [hex(0xE4C55C), hex(0xD4AF37), hex(0xB8860B)]
            case .light: [hex(0x8A6200), hex(0x7A5800), hex(0x6E4E08)]
            case .highContrast: [hex(0x7A5800), hex(0x6E4E08), hex(0x5E4300)]
            }
        }
        static func fillStops(_ theme: AgrentTheme) -> [Color] {
            switch theme {
            case .dark: [hex(0xF6E7AC), hex(0xD4AF37), hex(0xB8860B)]
            case .light, .highContrast: [hex(0x8A6200), hex(0x7A5800), hex(0x6E4E08)]
            }
        }

        static var text: AnyShapeStyle { AnyShapeStyle(gradient(textStops)) }
        static var fill: AnyShapeStyle { AnyShapeStyle(gradient(fillStops)) }

        /// One themed colour per stop, so the gradient follows the theme the
        /// way every token colour does.
        private static func gradient(_ stops: (AgrentTheme) -> [Color]) -> LinearGradient {
            let colours = (0..<3).map { i in Color(token: { theme in stops(theme)[i] }) }
            return LinearGradient(colors: colours, startPoint: .topLeading, endPoint: .bottomTrailing)
        }

        private static func hex(_ value: UInt32) -> Color {
            Color(red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
        }
    }

    /// The weather page's sky (owner, 2026-12-26), top to bottom. Not tokens:
    /// like the map's colours they picture something, and the web has no such
    /// page. The page is always in the dark arm, whatever the phone is set to,
    /// so its white and gold are the ones measured here (`WeatherPageTests`): white on
    /// every stop with the clouds over it, and gold and secondary text on
    /// `card`, all 4.5:1 or more.
    enum SkyTones {
        static let cloud = Color.white
        static let cloudOpacity = 0.08
        static let sun = hex(0xFFD978)
        /// The cards the figures stand on: the dark page, a little see-through.
        static let card = AgrentColor.bgPage(.dark).opacity(cardOpacity)
        static let cardOpacity = 0.92

        static func stops(_ sky: Sky) -> [Color] { values(sky).map(hex) }

        static func top(_ sky: Sky) -> Color { hex(values(sky)[0]) }

        static func values(_ sky: Sky) -> [UInt32] {
            switch (sky.kind, sky.isNight) {
            case (.clear, false): [0x17508F, 0x22619E, 0x2F6B9E]
            case (.clear, true): [0x070B1F, 0x10183A, 0x1F2A55]
            case (.partlyCloudy, false): [0x23507E, 0x325D86, 0x43657F]
            case (.partlyCloudy, true): [0x0B1026, 0x1A2342, 0x2B3557]
            case (.cloudy, false): [0x36444F, 0x46545F, 0x525F68]
            case (.cloudy, true): [0x14191F, 0x222A32, 0x303A44]
            case (.fog, false): [0x48525A, 0x515C63, 0x586369]
            case (.fog, true): [0x1A1F24, 0x2A3036, 0x383F46]
            case (.rain, false): [0x26333F, 0x34444F, 0x40505B]
            case (.rain, true): [0x0C1218, 0x19222B, 0x27323D]
            case (.snow, false): [0x3D4E61, 0x4A5B6D, 0x546475]
            case (.snow, true): [0x161E2B, 0x263245, 0x36445A]
            case (.storm, false): [0x1C2030, 0x2A2F43, 0x3A3F54]
            case (.storm, true): [0x08090F, 0x141624, 0x212438]
            }
        }

        private static func hex(_ value: UInt32) -> Color {
            Color(red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
        }
    }

    /// Pressed, and the stronger brand ink. `--brand-emphasis`.
    ///
    ///     on Surface.page    5.11   5.82   6.51
    static let accentDeep = Color(token: AgrentColor.brandEmphasis)

    /// WHAT TO WRITE ON TOP OF `accent`. Never `.white` directly.
    /// `--content-inverted`, which is what the web's primary button writes
    /// on its brand fill.
    ///
    /// The reason this exists is unchanged: the dark accent is gold and gold
    /// is bright, so white on it measured 2.10:1. Three sites once wrote
    /// `.foregroundStyle(.white)` over an accent fill — the floating action
    /// button, the map's index chips and the exchange map's region fills —
    /// and a farmer was reading white on gold outdoors. A pair defined
    /// together cannot drift apart, and the next accent-filled control gets
    /// it for free.
    ///
    ///     on accent          8.45   5.21   5.21
    ///     on accentDeep      5.46   6.19   6.19
    static let onAccent = Color(token: AgrentColor.contentInverted)

    /// The page: every scrolling screen, and every List row through
    /// `pageRow()`. `--bg-page`.
    ///
    /// ONE COLOUR, not a page/card pair, and that part is deliberate history.
    /// The first dark theme had a page under lighter cards, and getting that
    /// right meant touching every list in the app — three of seven were
    /// reached, so three screens had green rows and four still had black
    /// ones. A single value is much harder to get half-right: every surface
    /// takes the same colour, and a screen that is missed is obviously wrong
    /// rather than subtly inconsistent.
    ///
    /// LIGHT CHANGES with this: it was `systemBackground` (white) and is now
    /// the web's warm off-white, #F4F2ED; «Слънце» is pure white.
    ///
    /// SOLID, ALL OF IT (P2.8 "solid surfaces"). DESIGN.md's first exception
    /// to Apple's defaults: translucency spends a contrast budget a farmer in
    /// direct sun does not have, and a material takes its colour from
    /// whatever scrolls under it — over the satellite map, that is a
    /// different colour for every field. So every surface that carries text
    /// is one of the opaque tokens below. The navigation bar is `page` (see
    /// `SolidChrome`), so a large title sits on the same colour as the list
    /// it heads.
    ///
    /// Every ratio on `bar` / `card` is in `PaletteTokenTests`, all three
    /// arms. «Слънце» has `--bg-default` equal to the page (both white), so
    /// there the separation is carried by `edge` alone — which is #8A8A8A in
    /// that arm, the strongest of the three, as it should be.
    enum Surface {
        static let page = Color(token: AgrentColor.bgPage)

        /// A band pinned to an edge of the screen: the tab bar, the bottom
        /// action bars («Нов запис», «Нов разход»), the composer, the outbox
        /// banner, the map's index controls and its target button.
        /// `--bg-default`, which is exactly what the web's bottom tab bar
        /// (`BottomTabBar.tsx`) is painted with.
        ///
        ///     accent             6.59   5.09   5.49
        ///     secondaryText      7.64   7.24  11.37
        ///     warning            8.30   6.48   7.13
        ///     error              6.05   7.85   7.75
        ///     success            8.54   6.83   8.08
        ///     primary           13.85  19.47  21.00
        ///
        /// NOT `accentDeep`: 4.26 in dark, below 4.5. Nothing writes it on a
        /// bar today, and a test pins the shortfall so it stays visible.
        static let bar = Color(token: AgrentColor.bgDefault)

        /// A grouped block on the page — the parcel list under the map, a
        /// Тенденции chart card. The web's card is the same token as its
        /// bar, so this is a second NAME for one value: a role that may
        /// diverge later, not a second colour today.
        static let card = Color(token: AgrentColor.bgDefault)

        /// The hairline between a bar and what scrolls past it.
        /// `--border-subtle`, the web bottom bar's `border-t`. Decorative —
        /// it is not the only thing separating the two, so it carries no
        /// 3:1 obligation.
        static let edge = Color(token: AgrentColor.borderSubtle)

        /// What a `PageForm` sits on: `page`, except in «Слънце», where it
        /// is `--bg-muted`.
        ///
        /// A form's rows are FIELDS on `card`, and a text field or a text
        /// editor has no border of its own — the card is its shape. In
        /// «Слънце» `card` and `page` are both white, and the first capture
        /// of the token forms (#156) showed what that means: «Бележки» was a
        /// blank stretch of white with nothing to say where to type. So in
        /// that arm alone the form's ground steps down to the tokens' muted
        /// surface and the cards stay white — the arrangement the system's
        /// grouped form had, with token values. Dark and light keep the page,
        /// where `card` already differs from it.
        ///
        /// Only footers and section headers sit on it; `PaletteTokenTests`
        /// measures what the app writes there (`secondaryText`, `warning`,
        /// `error`) in all three arms.
        static let formPage = Color(token: { theme in
            theme == .highContrast ? AgrentColor.bgMuted(theme) : AgrentColor.bgPage(theme)
        })
    }

    /// The ONLY colour that means "something is broken". Reserved: staleness,
    /// refusals and withheld data are not errors and must not borrow it.
    /// `--content-error`.
    ///
    /// It is the colour every failure message in the app is written in — a
    /// failed cost save, a refused operation, a listing that would not post —
    /// so it is the message a farmer most needs to read. The pre-token dark
    /// value had to be lightened for exactly that reason (#B4472A measured
    /// 3.39:1 on the dark page); the token is already light in dark.
    ///
    ///     on Surface.page    7.26   7.57   7.75
    static let error = Color(token: AgrentColor.contentError)

    /// A control that ends or destroys something — «Изход», «Изтрий профила»
    /// — written in `error`'s ink without borrowing its meaning: starting a
    /// deletion is not a failure. Its own name for that reason, and so the
    /// two can part later without a hunt through every call site.
    ///
    /// Not the system's destructive red, which `role: .destructive` draws in
    /// a List: #FF3B30 measures about 3.2:1 on the light page, below the 4.5
    /// body text needs. `role:` stays on those buttons for what it means to
    /// dialogs and VoiceOver; the ink is set over it.
    ///
    ///     on Surface.page    7.26   7.57   7.75
    static let destructive = Color(token: AgrentColor.contentError)

    /// WHAT TO WRITE ON TOP OF `error` when it is the FILL rather than the
    /// ink — the same pairing `onAccent` makes, for the same reason: the dark
    /// error is light precisely so it can be READ on a dark page, which
    /// makes it a poor thing to put white on. `--content-inverted`.
    ///
    ///     on error           7.76   8.05   7.37
    static let onError = Color(token: AgrentColor.contentInverted)

    /// The counterpart: something WORKED. Reserved the same way `error` is.
    /// `--content-success`.
    ///
    /// `Color.green` once stood in for this at three sites, and systemGreen
    /// on white is 2.22:1 — «Запитването е изпратено.», the one sentence
    /// confirming an inquiry reached a buyer, was printed at that.
    ///
    /// This does not contradict the header's rule about green. That rule is
    /// about the ACCENT; a success tick is not on the map and is not the
    /// accent.
    ///
    ///     on Surface.page   10.25   6.59   8.08
    static let success = Color(token: AgrentColor.contentSuccess)

    /// NOT BROKEN, BUT NOT RIGHT EITHER — the caveat colour.
    /// `--content-warning`.
    ///
    /// What it marks, everywhere: a satellite reading older than a pass, an
    /// outbox entry the server refused, a break-even that is not covered, a
    /// product with no ЗЗР number, a file that will duplicate every parcel if
    /// it has already been imported. None of those is an error and none is
    /// decoration — they are the sentence a farmer must read before acting,
    /// which is why fourteen sites of `Color.orange` (2.20:1 on white) were
    /// replaced by this.
    ///
    ///     on Surface.page    9.96   6.24   7.13
    static let warning = Color(token: AgrentColor.contentWarning)

    /// SECONDARY TEXT, at 109 sites. `--content-muted`.
    ///
    /// `Color.secondary` is `secondaryLabel`, #3C3C43 at 60%, and over a
    /// white row it composites to 3.44:1 — Apple's own value behaving as
    /// documented, and below the 4.5:1 body text needs. A literal (now a
    /// token) also fixes what opacity could not: a translucent grey takes its
    /// final colour from whatever is behind it, which is how a chip's label
    /// once ended up at 3.19:1 over a fill nobody had measured it against.
    ///
    /// Secondary text has a job — being visibly subordinate to primary — and
    /// the tokens keep that separation: primary (`--content-emphasis`) is
    /// 16.63 / 15.56 / 21.00 on the page.
    ///
    ///     on Surface.page    9.17   6.98  11.37
    static let secondaryText = Color(token: AgrentColor.contentMuted)

    /// Entry-type chips. Two families so a glance separates an input
    /// application from an observation without reading, plus a neutral one.
    /// The pairs follow the web's `Badge` variants (agri-saas
    /// `src/components/ui/badge.tsx`), with one exception that is the
    /// input text.
    ///
    /// Ratios are text on its own fill, the fill composited over the page —
    /// a chip's text is `.caption`, normal-size text, so 4.5:1 applies:
    ///
    ///     input              7.33   5.29   5.83
    ///     activity           6.53   6.79   7.43
    ///     neutral            7.48   6.51  10.43
    ///     success            7.02   6.02   7.36
    ///
    /// THE INPUT TEXT IS TWO TOKENS. The web's `brand` badge writes
    /// `--brand-muted` on `--brand-subtle`, which passes in dark (7.33) and
    /// measures 1.71 in light and 1.88 in «Слънце». The tokens' own note
    /// names `--brand-emphasis` as the text for brand-subtle tiles, which
    /// passes in light and «Слънце» but measures 3.80 in dark. No single
    /// brand token passes on that fill in all three arms, so dark takes the
    /// badge's token and light/«Слънце» take the note's — both are pairings
    /// the web itself declares, and no value is invented. Filed as
    /// agri-saas#1331; when tokens.json gains one token that passes on the
    /// tint everywhere, this becomes a plain `Color(token:)`.
    /// A graph's series, in the design system's order (#500): the six
    /// `--chart-series-N-start` colours, then the muted one for whatever is
    /// past the sixth, folded into «Останали».
    enum ChartSeries {
        static let colors: [Color] = [
            Color(token: AgrentColor.chartSeries1Start),
            Color(token: AgrentColor.chartSeries2Start),
            Color(token: AgrentColor.chartSeries3Start),
            Color(token: AgrentColor.chartSeries4Start),
            Color(token: AgrentColor.chartSeries5Start),
            Color(token: AgrentColor.chartSeries6Start),
        ]
        static let rest = Color(token: AgrentColor.chartSeriesMuted)
    }

    enum Chip {
        static let inputText = Color(token: { theme in
            theme == .dark ? AgrentColor.brandMuted(theme) : AgrentColor.brandEmphasis(theme)
        })
        static let inputFill = Color(token: AgrentColor.brandSubtle)
        static let activityText = Color(token: AgrentColor.contentInfo)
        static let activityFill = Color(token: AgrentColor.bgInfo)
        /// Two tokens chosen as a pair. Before the tokens this was
        /// `secondaryLabel` over `secondarySystemFill`, two system colours
        /// that drifted against each other to 3.19:1 in light — a grey at 60%
        /// over a grey at 16%. The web's neutral badge is exactly this pair.
        static let neutralText = Color(token: AgrentColor.contentMuted)
        static let neutralFill = Color(token: AgrentColor.bgSubtle)
        /// A field operation's DONE line (agrent-ios#138) — the web's
        /// `success` badge, `bg-bg-success text-content-success`, which its
        /// `operationParcel` status uses for DONE and nothing else here does.
        /// Measured before it was used: 7.02 / 6.02 / 7.36. The lines sit on
        /// `Surface.card`, where the translucent fill composites differently:
        /// 5.83 / 6.24 / 7.36 there, and the neutral chip 6.46 / 6.74 / 10.43.
        static let successText = Color(token: AgrentColor.contentSuccess)
        static let successFill = Color(token: AgrentColor.bgSuccess)
    }

    /// The three speakers of an exchange conversation (agri-saas #1323): me,
    /// a colleague at my farm, and the other side. Each is a FILL and the INK
    /// written on it, chosen as pairs so that the three are told apart by
    /// more than hue:
    ///
    ///     me           solid gold     `accent` under `onAccent`
    ///     colleague    gold TINT      `--brand-subtle` under the input-chip
    ///                                 ink, plus a gold EDGE always
    ///     other side   neutral tint   `Chip.neutralFill` under primary
    ///
    /// Gold is my farm's side, and solid against tinted is me against a
    /// colleague — the same family, plainly not the same object. The edge is
    /// what keeps a colleague's bubble from reading as the other side's in
    /// «Слънце», where both tints are faint; the caption over every bubble
    /// says who in words, so colour is never the only channel.
    ///
    /// No new token pairing is invented: the colleague's pair IS the input
    /// chip's (agri-saas#1331 explains its two-token ink), and the other
    /// side's was the bubble's before #1323. Bubble text is body size, so
    /// 4.5:1 applies; `PaletteTokenTests` measures each:
    ///
    ///     me                 8.45   5.21   5.21
    ///     colleague          7.33   5.29   5.83
    ///     other side        13.57  17.50  19.26
    ///
    /// The colleague's EDGE is `accentDeep`, a non-text boundary (3:1 against
    /// the page: 5.11 / 5.82 / 6.51, measured under `accentDeep on page`).
    enum Bubble {
        static let mineFill = accent
        static let mineInk = onAccent
        static let colleagueFill = Chip.inputFill
        static let colleagueInk = Chip.inputText
        static let colleagueEdge = accentDeep
        static let theirsFill = Chip.neutralFill
        static let theirsInk = Color.primary
    }

    /// A text field drawn by the app rather than by `Form` — the
    /// conversation composer (agrent-ios#156), which sits on a `solidBar`.
    /// It was `.roundedBorder`: a system black box in dark mode on a green
    /// bar, and a hairline the tokens never measured.
    ///
    /// The fill and the placeholder are the web's `Input` (`bg-bg-default`,
    /// `placeholder-content-subtle`); the text is `Color.primary`, as on
    /// every bar. The fill IS the bar, so the edge is the whole boundary, in
    /// every arm — which is what «Слънце» needs anyway, where the bar and the
    /// page are both white.
    ///
    /// THE EDGE IS NOT THE WEB'S. `--ctrl-edge-rest` measures 1.54 / 1.50 /
    /// 1.51 on the bar and every `--border-*` token is under 3:1 in light
    /// (`--border-emphasis` 2.83 / 1.59 / 21.00) — a boundary a farmer in
    /// sun cannot find. The edge is the placeholder's own token,
    /// `--content-subtle`, so the field's outline and its hint are one
    /// colour and both clear 3:1 (non-text) with room to spare:
    ///
    ///     text on fill          13.85  19.47  21.00
    ///     placeholder on fill    5.81   5.32   7.46
    ///     edge against bar       5.81   5.32   7.46
    enum Field {
        static let fill = Surface.bar
        static let text = Color.primary
        static let placeholder = Color(token: AgrentColor.contentSubtle)
        static let edge = Color(token: AgrentColor.contentSubtle)
    }

    /// The text a `List` or `Form` draws AROUND its rows, which the system
    /// otherwise draws in its own greys (agrent-ios#159). Every one of these
    /// is a second name for a role above: no new value, only the decision
    /// that the system's colour is not used here. `FormChrome.swift` is what
    /// writes them; `ListChromeTests` fails on a site that bypasses it.
    ///
    /// What they replace, measured on the token surfaces in #156:
    ///
    ///     header / footer   secondaryLabel    5.82   3.29   4.25
    ///     row value         secondaryLabel    5.18   3.34   4.25
    ///     placeholder       placeholderText    —     ~1.9    —
    ///
    /// What they measure now (`PaletteTokenTests`, dark / light / «Слънце»):
    ///
    ///     header on formPage          7.91   4.90   5.32   (gold, 2026-10-29)
    ///     header on page              7.91   4.90   6.51
    ///     footer on formPage          9.17   6.98   9.28
    ///     footer on page              9.17   6.98  11.37
    ///     value on card               7.64   7.24  11.37
    ///     value on page               9.17   6.98  11.37
    ///     placeholder on card         5.81   5.32   7.46
    ///     menu value on card          6.59   5.09   5.49
    ///     menu value on page          7.91   4.90   5.49
    ///
    /// The last is the dashboard's block picker, a list on page rows (#164).
    /// Until #164 five lists, and the pages `.navigationLink` pickers push,
    /// sat on the system's grouped surfaces and were measured there too; all
    /// of them are on the page now (`FormSurfaceTests`), so those pairs went.
    ///
    /// Борса's search prompt WAS the system's, and failed: `.searchable`
    /// hands UIKit the prompt's string, drawn in `secondaryLabel` on
    /// `tertiarySystemFill` — 4.94 / 3.12 / 5.09, under 4.5 in light — and
    /// nothing styles it (#166 read a styled prompt and an appearance proxy
    /// back from a hosted field). So the board's search is the app's own
    /// `SearchField` now (#164, owner 2026-10-08): `placeholder` on
    /// `Field.fill`, the composer's pair, 5.81 / 5.32 / 7.46.
    enum ListChrome {
        /// A section's title — `SectionHeader`, `Section(titled:)` — in the
        /// gold, on every screen (owner, 2026-10-29): «Разходи» and its kind
        /// were off-white. The accent, except in «Слънце», where a form's
        /// ground is `--bg-muted` and the accent on it measures 4.48, under
        /// AA for text this size; there it is `--brand-emphasis`, the deeper
        /// gold, as the avatar's fill below does. 7.91 / 4.90 / 5.32 on a
        /// form's ground, 7.91 / 4.90 / 6.51 on the page.
        static let header = Color(token: { theme in
            theme == .highContrast ? AgrentColor.brandEmphasis(theme) : AgrentColor.brandDefault(theme)
        })
        /// A section's footer — `SectionFooter`. Muted, as before: a footer
        /// explains, and in gold it would read as a second title.
        static let footer = secondaryText
        /// A row's value — `ValueRow`. What `LabeledContent` draws in
        /// `secondaryLabel` by default.
        static let value = secondaryText
        /// A text field's prompt — `Text.fieldPrompt(_:)`. The composer's,
        /// so a form field and the composer hint in one colour.
        static let placeholder = Field.placeholder
        /// A menu picker's collapsed value — `MenuPicker`. The accent,
        /// because it is the control: the system's own menu picker draws its
        /// value in the tint, and this keeps that.
        static let menuValue = accent
    }

    /// A compact `DatePicker`'s pill — «Дата» in «Нов запис», «Нов разход»,
    /// «Валидна до» on a new listing (#164). The system draws it: a
    /// `tertiarySystemFill` lozenge on the form's card, the date in `label`,
    /// and the date in the TINT while its calendar is open. Read off the
    /// «Нов запис» captures first (dark, AX5): #ffffff on #24433c at rest —
    /// `label` on that fill over the card — and #d4af37, the tint, with the
    /// calendar open. Then measured here in every arm:
    ///
    ///     date at rest (label)        10.79  16.97  16.48
    ///     date open, app tint         5.13   4.43   4.30   ← accent
    ///     date open, this tint        5.13   5.26   5.11
    ///
    /// The app's tint is `accent`, which is 4.9 on the bare page in light
    /// and loses the rest to the grey of the pill. So a date picker is tinted
    /// with THIS: the accent in dark, where `accentDeep` would be 3.32 on
    /// the pill, and `accentDeep` in light and «Слънце».
    enum DatePill {
        static let tint = Color(token: { theme in
            theme == .dark ? AgrentColor.brandDefault(theme) : AgrentColor.brandEmphasis(theme)
        })
    }

    /// Борса's map of Bulgaria (`ExchangeMapView`): the oblasti with no
    /// offer, and the line between oblasti. They were `secondarySystemFill`
    /// and `separator`, two system greys (#156).
    ///
    /// The DATA on this map is the accent tint of an oblast that has offers,
    /// the markers and their VoiceOver proxies; the idle fill and the
    /// boundary are the ground they sit on. So they are the web's diagram
    /// tokens — `--bg-subtle` for the idle oblast (the neutral chip's fill)
    /// and `--canvas-edge`, the token tokens.json defines for edges drawn on
    /// a canvas. Measured against the idle fill over the page:
    ///
    ///     boundary           2.6    2.1    2.3
    ///
    /// Below 3:1, and stated rather than fixed with a colour of this
    /// file's own: the boundary is orientation, not information — every
    /// oblast that carries something says so with a fill, a marker and a
    /// spoken name. It is still stronger than the `separator` it replaces,
    /// which measured about 1.3 in dark and 1.6 in light over its own grey,
    /// and Increase Contrast thickens it (`ExchangeMapView`).
    enum RegionMap {
        static let idleFill = Color(token: AgrentColor.bgSubtle)
        static let boundary = Color(token: AgrentColor.canvasEdge)
    }

    /// The account card's initials circle — a FILL and the INK on it,
    /// defined together for the reason `onAccent` gives: the circle is the
    /// accent and the letters are `onAccent`.
    ///
    ///     ink on fill        8.45   5.21   6.19
    ///
    /// «Слънце» deepens the fill to `--brand-emphasis`, because Increase
    /// Contrast should raise this ratio and the highContrast arm's
    /// `--brand-default` is the same as light's. Dark keeps gold because gold
    /// is already the strongest of the pair; `--brand-emphasis` would drop
    /// it to 5.46.
    enum Avatar {
        static let fill = Color(token: { theme in
            theme == .highContrast ? AgrentColor.brandEmphasis(theme) : AgrentColor.brandDefault(theme)
        })

        static let ink = onAccent
    }

    /// The schematic map. Verified against the canvas value by value.
    /// The weather map's clouds (owner, 2026-11-07: "dark clouds for rain
    /// and light for cloudy weather"): drawn soft and translucent over the
    /// map, so the colour is the kind and the opacity the amount.
    enum Weather {
        /// Cloud without rain: a mid grey. The first, lighter one (C9CED6)
        /// vanished on Apple's pale map at the opacity a thin cloud gets
        /// (measured in A11yShots, 2026-11-07); this reads on the map and on
        /// a satellite photograph alike.
        static let cloud = Color(hex: 0x9AA4B1)
        /// Rain: a dark slate, darker with more rain (by opacity).
        static let rain = Color(hex: 0x2B3440)
        /// Cloud over a satellite photograph, which is dark where the map is
        /// pale: near-white, as a cloud seen from above is.
        static let cloudOnImagery = Color(hex: 0xE6EAF0)
    }

    /// The gold «Дом» button in the middle of the bar (owner, 2026-12-20,
    /// #802; design C from the samples): a polished gold ring round the
    /// farm's logo on the page's green. The same in every theme — it is a
    /// piece of metal, not a surface — and never the only sign of anything:
    /// «Дом» is written under it.
    enum HomeRing {
        /// Round the ring, so the light catches it twice, as on turned metal.
        static let gold: [Color] = [
            Color(hex: 0xF6DD8C), Color(hex: 0xB98D1C), Color(hex: 0xE8C35A), Color(hex: 0x8F6A10),
            Color(hex: 0xF6DD8C), Color(hex: 0xB98D1C), Color(hex: 0xE8C35A), Color(hex: 0x8F6A10),
            Color(hex: 0xF6DD8C),
        ]
        /// The dark line that sets the ring off the bar's glass.
        static let rim = Color(hex: 0x120E05)
        /// The polished edge's highlight.
        static let highlight = Color(hex: 0xFFF0BE).opacity(0.55)
        /// The step down from the ring to the face.
        static let faceEdge = Color(hex: 0x3C2800).opacity(0.8)
        /// The face behind the logo: the app's dark page green, in every theme.
        static let face = Color(hex: 0x05231B)
        static let shadow = Color(hex: 0x000000).opacity(0.45)
    }

    enum Map {
        static let ground = Color(hex: 0x6E6A52)
        static let pathMajor = Color(hex: 0x8C8770)
        static let pathMinor = Color(hex: 0x7E7A63)
        static let sownFill = Color(hex: 0x3E8E4F)
        static let sownStroke = Color(hex: 0x2C6E3A)
        static let fallowFill = Color(hex: 0x9A9560)
        static let fallowStroke = Color(hex: 0x6F6B3E)
        static let label = Color.white
        /// WHAT GOES UNDER THE LABEL, because white alone does not carry it.
        ///
        /// A parcel name is drawn over whichever fill it lands on, and the
        /// fills are muted earth tones chosen for direct sunlight:
        ///
        ///     white on sown   #3E8E4F @0.55 over ground   4.70:1
        ///     white on fallow #9A9560 @0.55 over ground   3.93:1   fails
        ///     white on bare ground #6E6A52                5.46:1
        ///
        /// And with INCREASE CONTRAST on, where the fill goes to 0.92:
        ///
        ///     white on sown                               4.16:1
        ///     white on fallow                             3.20:1
        ///
        /// which is the part that matters. The near-solid fill was added for
        /// people who cannot separate two mid-tone colours, and it makes the
        /// text on top of it LESS readable, not more — the one setting in the
        /// app whose whole purpose is contrast was reducing it.
        ///
        /// A per-state ink would fix the numbers and not the problem: the
        /// placement solver nudges a colliding label down by up to four line
        /// heights, so a label can end up over the other state's fill, over
        /// bare ground, or straddling a boundary. An outline does not care
        /// what it lands on, which is why every map draws them.
        static let labelHalo = Color(hex: 0x0A1712)
        /// The coordinate grid. Shares the minor-path value deliberately —
        /// same family, no new colour introduced into a closed palette — but
        /// named separately because it means something else, and because
        /// path strokes will want their own value the day there is path data.
        static let graticule = Color(hex: 0x7E7A63)
        static let graticuleLabel = Color(hex: 0xC9C4A8)
        /// A physical block's (ФБ) outline on the orthophoto (#458): light
        /// and thin, the colour a ДФЗ map draws them in, so it reads over a
        /// photo of fields and stays below the parcels' green outline.
        static let blockStroke = Color(hex: 0xF2E8A0)
        /// A search's result on a block's map (#711): the amber the task maps
        /// mark "the parcel this is about" with (`TaskParcels.marked`), named
        /// for what it means here. Over Apple's imagery and the orthophoto
        /// alike, and apart from the parcels' green and the ФБ's pale yellow
        /// by its weight as well as its hue.
        static let found = Color(hex: 0xFFC83D)
        static let fillOpacity: Double = 0.55
        static let strokeWidth: CGFloat = 2.5
        static let dash: [CGFloat] = [7, 5]

        /// Increase Contrast is not a preference about taste. It is switched
        /// on by people who cannot reliably separate two mid-tone colours,
        /// and on this map the fill IS the data: #3E8E4F sown against
        /// #9A9560 fallow, both at 0.55 over a #6E6A52 ground, is three
        /// muted earth tones within a narrow band of each other. That is a
        /// deliberate choice for direct sunlight and the wrong one here.
        ///
        /// So the fill goes near-solid and the stroke thickens — the parcel
        /// stops being a tint over the ground and becomes a bordered object.
        /// The dashed/solid distinction is untouched because it already
        /// works: it is the non-colour channel, and it is what keeps the map
        /// readable in a monochrome screenshot.
        static func fillOpacity(_ contrast: ColorSchemeContrast) -> Double {
            contrast == .increased ? 0.92 : fillOpacity
        }

        static func strokeWidth(_ contrast: ColorSchemeContrast) -> CGFloat {
            contrast == .increased ? 3.5 : strokeWidth
        }

        /// A parcel's TRUE outline over Apple's imagery — «Точни очертания».
        /// Finer than a schematic border at rest, so it does not hide the
        /// field edge it traces; under Increase Contrast it is the same
        /// heavy line as on the other two maps.
        /// A field's outline over a photo: a THIN line (owner, 2026-12-20,
        /// #804: «I like how clean the parcel drawing in the map looks»), so
        /// the photo reads through it; a bit thicker since 2026-12-22, his
        /// word again. Increase Contrast keeps the heavy one.
        static func outlineWidth(_ contrast: ColorSchemeContrast) -> CGFloat {
            contrast == .increased ? strokeWidth(contrast) : 2
        }

        /// A number on the map: small yellow type on a dark halo, no box
        /// behind it (#804). Yellow on the halo holds over the orthophoto,
        /// Apple's imagery and the index tiles alike.
        static let number = Color(hex: 0xFFE066)

        /// A TASK'S parcels on the task map (agrent-ios#177), over Apple's
        /// hybrid imagery.
        ///
        /// Fixed values, like the rest of this enum: the imagery under them is
        /// the same in every theme, so a themed colour would only change how
        /// well it reads against the same fields.
        ///
        /// Colour is never the only channel. A parcel still to do is an
        /// outline over a light fill, a finished one is filled near-solid, a
        /// skipped one is a DASHED outline with no fill, and the location's
        /// other parcels are a thin outline. That is what separates them in a
        /// monochrome screenshot, and for anyone who cannot tell a finished
        /// parcel's green from a crop's.
        enum TaskParcels {
            /// Amber: a job's parcel still to do, or a parcel a task is about.
            /// The web outlines parcels in amber too (#D97706); this one is
            /// lighter, because it sits on dark imagery rather than a basemap.
            static let marked = Color(hex: 0xFFC83D)
            static let done = Color(hex: 0x4CD964)
            static let skipped = Color(hex: 0xE5E5EA)
            /// The location's other parcels: there to place the task's, not
            /// to compete with them.
            static let context = Color.white.opacity(0.7)
            /// Under a legend swatch, so the swatch is seen against something
            /// as dark as the imagery its colour was chosen for.
            static let swatchGround = Color(hex: 0x24301F)
            static let markedFillOpacity: Double = 0.25
        }

        /// The part of a parcel inside a nitrate vulnerable zone (agri-saas
        /// #3529), over the parcel's amber outline. A deeper orange and a
        /// DASHED edge: the dash is what tells it from the parcel without
        /// colour, as `TaskParcels` does for a skipped parcel.
        enum NitrateZone {
            static let inside = Color(hex: 0xFF6A13)
            static let insideFillOpacity: Double = 0.5
        }

        /// ДЗЕС 8 landscape features (agri-saas #3576): green for woody
        /// ground; a DASHED edge marks a suggestion, as the web draws it.
        enum Landscape {
            static let fill = Color(hex: 0x16A34A)
            static let line = Color(hex: 0x14532D)
        }
    }
}

extension AgrentTheme {
    /// The token arm a trait collection gets — the table in `Palette`'s
    /// header, and the one place that decides it.
    ///
    /// Read from TRAITS rather than from `@Environment(\.colorScheme)`
    /// because a dynamic `UIColor` is what reaches a MapKit renderer or a
    /// UIKit appearance proxy, and the system asks it again whenever
    /// appearance or contrast changes, with no view having to re-render.
    static func current(_ traits: UITraitCollection) -> AgrentTheme {
        if traits.userInterfaceStyle == .dark { return .dark }
        return traits.accessibilityContrast == .high ? .highContrast : .light
    }
}

extension Color {
    /// One role, three token arms — resolved by the system per
    /// `AgrentTheme.current(_:)`.
    ///
    /// Pass a generated accessor directly (`Color(token:
    /// AgrentColor.bgPage)`). The three arms are converted once, here, so
    /// the provider the system calls on every trait change only picks one.
    init(token: (AgrentTheme) -> Color) {
        let dark = UIColor(token(.dark))
        let light = UIColor(token(.light))
        let high = UIColor(token(.highContrast))
        self.init(UIColor { traits in
            switch AgrentTheme.current(traits) {
            case .dark: return dark
            case .light: return light
            case .highContrast: return high
            }
        })
    }

    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}
