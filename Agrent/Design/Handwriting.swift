import SwiftUI

/// The hand-written journal's fundamentals (#770; owner, 2026-12-18): «This
/// does not look like a hand-written journal… keep some sort of hand touch».
///
/// The idea is the paper ДНЕВНИК itself: a PRINTED form that a farmer FILLS
/// IN by hand. So the labels stay in the system face and only what was
/// recorded — the values, the title — is written in Pangolin, a rounded
/// marker hand with full Cyrillic (SIL OFL, bundled under `Resources/Fonts`).
/// It replaced Bad Script on 2026-12-19 (owner: «this one is too thin»; chose
/// Pangolin from eight Cyrillic hands set side by side). Around
/// it: ruled paper with the gold margin line, sections in boxes drawn by
/// hand, a marker over the dates that must be kept, and the status as a
/// stamp. Each piece is here, not in the journal, so the next hand-written
/// surface reuses it.
///
/// ── The switch ──
///
/// «Ръкописен дневник» in «Профил», on by default (`Handwriting.enabledKey`).
/// Off, the hand font and the paper go and everything else — the sections,
/// their boxes, the marker, the stamp — stays: those organise the page, the
/// hand only dresses it.
///
/// ── Size ──
///
/// The hand follows Dynamic Type (`relativeTo:`) and is set a little larger
/// than the system face it replaces, so its lowercase stands level with the
/// label above it (Pangolin's x-height is 555/1000; Bad Script's was 505 and
/// needed 1.18).
enum Handwriting {
    static let fontName = "Pangolin-Regular"
    static let enabledKey = "handwrittenJournal"
    static let switchTitle = "Ръкописен дневник"
    static let switchNote = "Записите в «Дневник» се показват като писани на ръка, на линирана хартия. Изключете, за да са с обикновен шрифт."

    /// A value as the hand writes it. The date formatter puts a NARROW
    /// no-break space (U+202F) before «г.»; neither Pangolin nor Bad Script
    /// has that glyph, so iOS borrowed it from a fallback face and «2026 г.»
    /// showed a wide gap (seen on the first cream-paper screenshot,
    /// 2026-12-19). An ordinary no-break space keeps the year and «г.»
    /// together, in the hand's own width.
    static func written(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{202F}", with: "\u{00A0}")
    }

    /// How much larger the hand is set than the system size of its style.
    static let scale: CGFloat = 1.05

    /// Whether the bundled font registered. Without it `Font.custom` falls
    /// back to the system face silently, which would read as the switch not
    /// working; the tests hold it.
    static var isAvailable: Bool { UIFont(name: fontName, size: 12) != nil }

    /// The hand at a text style's size, scaling with Dynamic Type.
    static func font(_ style: Font.TextStyle) -> Font {
        .custom(fontName, size: baseSize(style) * scale, relativeTo: style)
    }

    /// The default (Large) size of each style, which `relativeTo:` scales from.
    static func baseSize(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline, .body: 17
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        @unknown default: 17
        }
    }
}

extension Palette {
    /// The journal's paper and ink (#770). The page is CREAM PAPER in light
    /// and dark mode alike (owner 2026-12-19: «shouldn't be green… something
    /// similar to FT's creamy background — feels more like paper»), and is
    /// always read as a light page (`journalPage`), so the ink is the
    /// ballpoint blue on it; the lines are the ink, faint; the margin line is
    /// the section headers' gold.
    enum Journal {
        /// FT's paper tone, #FFF1E5; in dark mode a step dimmer, so the sheet
        /// does not glare out of a dark app at night.
        static let paper = Color(token: { theme in
            switch theme {
            case .dark: Color(hex: 0xEFE0D2)
            case .light, .highContrast: Color(hex: 0xFFF1E5)
            }
        })
        static let ink = Color(token: { theme in
            switch theme {
            case .dark: Color(hex: 0xF1E6C8)
            case .light: Color(hex: 0x1F3A6E)
            case .highContrast: Color(hex: 0x0F2550)
            }
        })
        static let rule = ink.opacity(0.13)
        static let margin = ListChrome.header.opacity(0.75)
        static let box = Palette.secondaryText.opacity(0.7)
        static let marker = Color(token: { theme in
            switch theme {
            case .dark: Color(hex: 0xC8963A).opacity(0.38)
            case .light: Color(hex: 0xFAD640).opacity(0.6)
            case .highContrast: Color(hex: 0xFAD640).opacity(0.75)
            }
        })
        static let stamp = Palette.success
    }
}

// MARK: - Text

private struct HandText: ViewModifier {
    @AppStorage(Handwriting.enabledKey) private var enabled = true
    let style: Font.TextStyle

    func body(content: Content) -> some View {
        if enabled && Handwriting.isAvailable {
            content.font(Handwriting.font(style)).foregroundStyle(Palette.Journal.ink)
        } else {
            content.font(.system(style)).foregroundStyle(.primary)
        }
    }
}

extension View {
    /// What the farmer recorded, written by hand (or the system face when the
    /// switch is off).
    func handwritten(_ style: Font.TextStyle = .body) -> some View {
        modifier(HandText(style: style))
    }

    /// The dates that must be kept, under a marker's stroke.
    func markerHighlight() -> some View {
        padding(.horizontal, 4)
            .background(alignment: .center) {
                MarkerStroke()
                    .fill(Palette.Journal.marker)
                    .padding(.vertical, 1)
                    .accessibilityHidden(true)
            }
    }
}

// MARK: - Shapes

/// A rectangle whose edges wander a little, as a box drawn with a ruler-less
/// pen does. Deterministic: the same size always draws the same box, so a
/// re-render never makes it shimmer.
struct HandDrawnBox: Shape {
    var wobble: CGFloat = 2.2
    var corner: CGFloat = 12

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: 1, dy: 1)
        let w = wobble, c = min(corner, r.width / 4, r.height / 4)
        var p = Path()
        p.move(to: CGPoint(x: r.minX + c, y: r.minY + w * 0.3))
        p.addQuadCurve(to: CGPoint(x: r.maxX - c, y: r.minY - w * 0.2),
                       control: CGPoint(x: r.midX, y: r.minY + w))
        p.addQuadCurve(to: CGPoint(x: r.maxX + w * 0.2, y: r.minY + c),
                       control: CGPoint(x: r.maxX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - w * 0.3, y: r.maxY - c),
                       control: CGPoint(x: r.maxX + w, y: r.midY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - c, y: r.maxY + w * 0.3),
                       control: CGPoint(x: r.maxX, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX + c, y: r.maxY - w * 0.2),
                       control: CGPoint(x: r.midX, y: r.maxY - w))
        p.addQuadCurve(to: CGPoint(x: r.minX - w * 0.2, y: r.maxY - c),
                       control: CGPoint(x: r.minX, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX + w * 0.3, y: r.minY + c),
                       control: CGPoint(x: r.minX - w, y: r.midY))
        p.addQuadCurve(to: CGPoint(x: r.minX + c, y: r.minY + w * 0.3),
                       control: CGPoint(x: r.minX, y: r.minY))
        return p
    }
}

/// A highlighter's swipe: a slightly slanted band, wider in the middle.
struct MarkerStroke: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let h = rect.height
        p.move(to: CGPoint(x: rect.minX + 2, y: rect.minY + h * 0.2))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - 1, y: rect.minY + h * 0.08),
                       control: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - 3, y: rect.maxY - h * 0.12))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - h * 0.02),
                       control: CGPoint(x: rect.midX, y: rect.maxY + h * 0.06))
        p.closeSubpath()
        return p
    }
}

/// A pen's underline under a title: one gentle wave.
struct HandUnderline: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let y = rect.midY
        p.move(to: CGPoint(x: rect.minX, y: y + 1))
        p.addCurve(to: CGPoint(x: rect.maxX, y: y),
                   control1: CGPoint(x: rect.minX + rect.width * 0.3, y: y - 3),
                   control2: CGPoint(x: rect.minX + rect.width * 0.6, y: y + 4))
        return p
    }
}

// MARK: - Paper

/// Ruled paper with the gold margin line. The line spacing follows Dynamic
/// Type, so the hand keeps sitting between lines at every size it is set at.
struct RuledPaper: View {
    @ScaledMetric(relativeTo: .body) private var spacing: CGFloat = 30
    /// Where the margin line is drawn, from the leading edge.
    var marginX: CGFloat = 22

    var body: some View {
        Canvas { context, size in
            var y = spacing
            while y < size.height {
                var line = Path()
                line.move(to: CGPoint(x: 0, y: y))
                line.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(line, with: .color(Palette.Journal.rule), lineWidth: 0.7)
                y += spacing
            }
            var margin = Path()
            margin.move(to: CGPoint(x: marginX, y: 0))
            margin.addLine(to: CGPoint(x: marginX, y: size.height))
            context.stroke(margin, with: .color(Palette.Journal.margin), lineWidth: 1.4)
        }
        .accessibilityHidden(true)
    }
}

extension View {
    /// The page as journal paper, behind everything, when the switch is on.
    func journalPaper(marginX: CGFloat = 22) -> some View {
        modifier(JournalPaperBackground(marginX: marginX))
    }

    /// A whole screen as a sheet of cream paper when the switch is on: the
    /// cream behind it, edge to edge, and everything on it read as a LIGHT
    /// page — labels, ink, chips and the stamp take their light colours — in
    /// dark mode too. Off, the app's own page, as every other screen.
    func journalPage() -> some View {
        modifier(JournalPage())
    }
}

extension EnvironmentValues {
    /// What a hand-written section's title is backed with, so it breaks the
    /// box's line in the colour of the page it sits on: the cream paper on a
    /// `journalPage` — resolved in the APP's mode, before the page is forced
    /// light, so the dimmer cream at night — and the app's page elsewhere.
    @Entry var handPageColor: Color = Palette.Surface.page
}

private struct JournalPage: ViewModifier {
    @AppStorage(Handwriting.enabledKey) private var enabled = true
    @Environment(\.self) private var outside

    func body(content: Content) -> some View {
        if enabled {
            content
                .scrollContentBackground(.hidden)
                .environment(\.handPageColor, Color(Palette.Journal.paper.resolve(in: outside)))
                .environment(\.colorScheme, .light)
                // OUTSIDE the light environment, so the paper itself still
                // follows the app's mode: the dimmer cream at night.
                .background(Palette.Journal.paper.ignoresSafeArea())
        } else {
            content.pageBackground()
        }
    }
}

private struct JournalPaperBackground: ViewModifier {
    @AppStorage(Handwriting.enabledKey) private var enabled = true
    let marginX: CGFloat

    func body(content: Content) -> some View {
        content.background {
            if enabled {
                RuledPaper(marginX: marginX)
            }
        }
    }
}

// MARK: - Sections, stamp

/// A section of a hand-written page: a box drawn by hand, its title in the
/// headers' gold sitting ON the line, as a form's printed heading does.
struct HandSection<Content: View>: View {
    let title: String
    let content: Content
    @Environment(\.handPageColor) private var pageColor

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.top, 18)
        .padding(.bottom, 12)
        .background {
            HandDrawnBox().stroke(Palette.Journal.box, lineWidth: 1.3)
        }
        .overlay(alignment: .topLeading) {
            // The house heading (`SectionTitle`): the headers' gold and the
            // header trait, set in small capitals on the box's line.
            SectionTitle(title.uppercased(), font: .caption.weight(.bold))
                .tracking(1.2)
                .padding(.horizontal, 6)
                .background(pageColor)
                .offset(x: 12, y: -8)
        }
        .padding(.top, 8)
    }
}

/// The status as a rubber stamp: bordered capitals, turned a little. Turned
/// only when the switch is on — a stamp at an angle is the hand's touch.
struct Stamp: View {
    @AppStorage(Handwriting.enabledKey) private var enabled = true
    let text: String
    var color: Color = Palette.Journal.stamp

    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.heavy))
            .tracking(1.6)
            .foregroundStyle(color)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(color, lineWidth: 2))
            .rotationEffect(.degrees(enabled ? -7 : 0))
            .accessibilityLabel(text)
    }
}

/// «Ръкописен дневник» in «Профил» (#770): this phone's choice, on by default.
struct HandwritingSwitch: View {
    @AppStorage(Handwriting.enabledKey) private var enabled = true

    var body: some View {
        Toggle(isOn: $enabled) {
            Label(Handwriting.switchTitle, systemImage: "pencil.and.scribble")
        }
        .accessibilityInputLabels(A11y.spokenNames(Handwriting.switchTitle, "Ръкопис", "Handwriting"))
    }
}
