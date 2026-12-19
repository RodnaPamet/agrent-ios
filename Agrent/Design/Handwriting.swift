import SwiftUI

/// The hand-written journal's fundamentals (#770; owner, 2026-12-18): «This
/// does not look like a hand-written journal… keep some sort of hand touch».
///
/// The idea is the paper ДНЕВНИК itself: a PRINTED form that a farmer FILLS
/// IN by hand. So the labels stay in the system face and only what was
/// recorded — the values, the title — is written in Balsamiq Sans, a solid
/// face with only a touch of the hand and full Cyrillic (SIL OFL, bundled
/// under `Resources/Fonts`). Bad Script came first; on 2026-12-19 the owner
/// found it too thin and chose Pangolin, then, the same day, found Pangolin
/// «too handwritten — we need a more solid font, with the very slightest of
/// handwritten note» and chose Balsamiq Sans from six set side by side. On the
/// journal list only each entry's title is in it (owner, same day). Around
/// it, since the same day a formal document rather than a notebook (owner:
/// «not like a scribbled notebook»): straight sections with hairline edges,
/// solid rules between facts, the dates to keep set apart in the warning ink,
/// the status as an upright badge. Each piece is here, not in the journal,
/// so the next surface like it reuses it.
///
/// ── The switch ──
///
/// «Ръкописен дневник» in «Профил», on by default (`Handwriting.enabledKey`).
/// Off, the hand font goes and everything else — the sections, their boxes,
/// the dates set apart, the status — stays: those organise the page, the
/// hand only dresses it.
///
/// ── Size ──
///
/// The hand follows Dynamic Type (`relativeTo:`) and is set a little larger
/// than the system face it replaces, so its lowercase stands level with the
/// label above it. Balsamiq Sans's x-height is 520/1000, the system face's
/// own, so it is set at the system size (Pangolin's 555 had 1.05, Bad
/// Script's 505 needed 1.18).
enum Handwriting {
    static let fontName = "BalsamiqSans-Regular"
    static let enabledKey = "handwrittenJournal"
    static let switchTitle = "Ръкописен дневник"
    static let switchNote = "Стойностите в записите на «Дневник» са с ръкописен шрифт. Изключете, за да са с обикновен."

    /// A value as the hand writes it. The date formatter puts a NARROW
    /// no-break space (U+202F) before «г.»; neither Balsamiq Sans nor Bad
    /// Script has that glyph, so iOS borrowed it from a fallback face and «2026 г.»
    /// showed a wide gap (seen on the first cream-paper screenshot,
    /// 2026-12-19). An ordinary no-break space keeps the year and «г.»
    /// together, in the hand's own width.
    static func written(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{202F}", with: "\u{00A0}")
    }

    /// How much larger the hand is set than the system size of its style.
    static let scale: CGFloat = 1.0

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
    /// The journal's ink (#770). The page stays the app's own (owner
    /// 2026-12-19: a cream page was tried and turned down — «keep the green
    /// background, change the font only»), and since the same day without
    /// ruled lines or a margin: a formal document, not a notebook. Ink is
    /// cream on the dark page and a ballpoint blue on the light one.
    enum Journal {
        static let ink = Color(token: { theme in
            switch theme {
            case .dark: Color(hex: 0xF1E6C8)
            case .light: Color(hex: 0x1F3A6E)
            case .highContrast: Color(hex: 0x0F2550)
            }
        })
        static let box = Palette.secondaryText.opacity(0.7)
        static let stamp = Palette.success
    }
}

// MARK: - Text

private struct HandText: ViewModifier {
    @AppStorage(Handwriting.enabledKey) private var enabled = true
    let style: Font.TextStyle
    /// A value to keep (`keyValue`): the warning ink, and semibold in the
    /// system face. Set here, not around the text: the ink set inside would
    /// win over any colour set outside it.
    var key = false

    func body(content: Content) -> some View {
        if enabled && Handwriting.isAvailable {
            content.font(Handwriting.font(style)).foregroundStyle(key ? Palette.warning : Palette.Journal.ink)
        } else {
            content.font(.system(style, weight: key ? .semibold : .regular)).foregroundStyle(key ? Palette.warning : .primary)
        }
    }
}

extension View {
    /// What the farmer recorded, written by hand (or the system face when the
    /// switch is off).
    func handwritten(_ style: Font.TextStyle = .body) -> some View {
        modifier(HandText(style: style))
    }

    /// A value that must be kept — the quarantine, the earliest harvest —
    /// set apart as a formal document does: in the warning ink (semibold too
    /// in the system face).
    /// (A highlighter's stroke until 2026-12-19; owner: «more like a formal
    /// document and not like a scribbled notebook».)
    func keyValue(_ style: Font.TextStyle = .body) -> some View {
        modifier(HandText(style: style, key: true))
    }
}

// MARK: - Sections, status

/// A section of the record, as a formal document sets one (owner,
/// 2026-12-19: «the what when where is a very good structure — just make it
/// a bit more like a formal document and not like a scribbled notebook»): a
/// straight box with a hairline edge, the heading in the headers' gold small
/// capitals above a rule, the facts below.
struct HandSection<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The house heading (`SectionTitle`): the headers' gold and the
            // header trait.
            SectionTitle(title.uppercased(), font: .caption.weight(.bold))
                .tracking(1.2)
                .padding(.bottom, 8)
            FormRule()
            VStack(alignment: .leading, spacing: 10) {
                content
            }
            .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.Journal.box, lineWidth: 1)
        }
    }
}

/// The hairline between a section's heading and its facts, and between facts.
struct FormRule: View {
    var body: some View {
        Rectangle()
            .fill(Palette.Journal.box.opacity(0.5))
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

/// The status, as a document's status field: upright bordered capitals.
struct Stamp: View {
    let text: String
    var color: Color = Palette.Journal.stamp

    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.bold))
            .tracking(1.2)
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(color, lineWidth: 1))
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
