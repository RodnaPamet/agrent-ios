import SwiftUI

/// A page's section as a formal document sets one — first the journal's
/// record (owner, 2026-12-19: «more like a formal document and not like a
/// scribbled notebook»), then every page grouped the same way (#801: «apply
/// the journal page structure … to other pages as well … the page
/// segregating structure only, with the borders, without the font»).
///
/// The box (owner, 2026-12-20): a hairline edge with its CORNERS OPEN
/// («I like the calculator's not closed borders in the corners — make all
/// others like this as well»), and the heading set INTO the top rule as a
/// form's legend («make what/when/who/where words not on a separate row,
/// but within the upper border itself»). `FormBoxTests` holds both.
struct FormSection<Content: View>: View {
    let title: String?
    let content: Content

    init(_ title: String?, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(FormSectionStyle.inner)
        .padding(.top, title == nil ? 0 : 4)
        .background {
            OpenCornerEdge().stroke(FormSectionStyle.edge, lineWidth: 1)
        }
        .overlay(alignment: .topLeading) {
            if let title {
                FormLegend(title)
                    // Centred on the top rule, not below it.
                    .alignmentGuide(.top) { d in d.height / 2 }
                    .padding(.leading, FormSectionStyle.legendInset)
                    // Read first: the overlay is otherwise read after the box.
                    .accessibilitySortPriority(1)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// A box's heading in its top rule: the headers' gold small capitals (the
/// house `SectionTitle`, with its header trait), on the page's colour so the
/// rule stops either side of it.
struct FormLegend: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        SectionTitle(title.uppercased(), font: .caption.weight(.bold))
            .tracking(1.2)
            .padding(.horizontal, 6)
            .background(Palette.Surface.page)
    }
}

enum FormSectionStyle {
    /// The box's edge and the rules inside it.
    static let edge = Palette.secondaryText.opacity(0.7)
    /// From the screen's edge to the box's, in a List.
    static let listMargin: CGFloat = 16
    /// From the box's edge to its content.
    static let inner: CGFloat = 14
    /// From the box's edge to its legend: past the open corner and the
    /// rule's curl, so the legend sits on the straight part of the rule.
    static let legendInset: CGFloat = OpenCornerEdge.gap + OpenCornerEdge.curlRun + 2
}

/// The hairline between a section's heading and its contents, and between rows.
struct FormRule: View {
    var body: some View {
        Rectangle()
            .fill(FormSectionStyle.edge.opacity(0.5))
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

/// A printed label and its value, side by side as a document's two columns,
/// stacked at the accessibility sizes. One element to VoiceOver.
struct FormFact: View {
    let label: String
    let value: String
    var emphasis = false
    /// The emphasis's colour — the warning ink unless said.
    var emphasisColor: Color = Palette.warning
    /// The emphasis in words, for VoiceOver — colour is not a channel
    /// everyone has.
    var spokenEmphasis: String? = nil
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .footnote) private var labelWidth: CGFloat = 118

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            Text(label)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.secondaryText)
                .frame(width: dynamicTypeSize.isAccessibilitySize ? nil : labelWidth, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Text(value)
                .font(.body.weight(emphasis ? .semibold : .regular))
                .foregroundStyle(emphasis ? emphasisColor : .primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(A11y.sentence([label, value, emphasis ? spokenEmphasis : nil]))
    }
}

// MARK: - In a List

/// Where a row sits in its boxed list section, for the slice of the box's
/// edge it draws. A List page keeps its rows as rows — their swipe actions,
/// refresh and lazy loading — and still reads as the journal's boxes (#801):
/// each row draws its part of one bordered box.
enum FormRowPosition: Equatable {
    case only, first, middle, last

    /// Row `index` of `count` in the box; `heading` when a heading row is
    /// above them (then the first row is a middle one).
    static func at(_ index: Int, of count: Int, heading: Bool = true) -> FormRowPosition {
        let first = index == 0 && !heading
        let last = index == count - 1
        switch (first, last) {
        case (true, true): return .only
        case (true, false): return .first
        case (false, true): return .last
        case (false, false): return .middle
        }
    }
}

/// A row's slice of the box: its sides, and the top or bottom rule where it
/// starts or ends the box — with the corners open, as `FormSection`'s. The
/// page colour behind it.
///
/// IN A PLAIN LIST (`formList()`), drawn `listMargin` in from the row's
/// edges. An inset list clips its first and last rows to its own corner, so
/// the box would depend on iOS's radius rather than on this.
struct FormRowEdge: View {
    let position: FormRowPosition
    /// The heading row: the top rule runs through its middle, under the legend.
    var legend = false

    var body: some View {
        ZStack {
            Palette.Surface.page
            OpenCornerEdge(
                top: position == .first || position == .only,
                bottom: position == .last || position == .only,
                topAtMiddle: legend
            )
            .stroke(FormSectionStyle.edge, lineWidth: 1)
            .padding(.horizontal, FormSectionStyle.listMargin)
        }
    }
}

extension View {
    /// A List row as its part of a boxed section (#801), in a plain list. The
    /// List's own separator stays between a box's rows, kept inside the box
    /// by the trailing guide; the heading and closing rows hide theirs.
    func formRow(_ position: FormRowPosition, insets: EdgeInsets? = nil, legend: Bool = false) -> some View {
        let side = FormSectionStyle.listMargin + FormSectionStyle.inner
        return frame(maxWidth: .infinity, alignment: .leading)
            .alignmentGuide(.listRowSeparatorTrailing) { d in d[.trailing] }
            .listRowBackground(FormRowEdge(position: position, legend: legend))
            .listRowSeparatorTint(FormSectionStyle.edge.opacity(0.5))
            .listRowSeparator(position == .middle ? .visible : .hidden)
            .listRowInsets(insets ?? EdgeInsets(top: 10, leading: side, bottom: 10, trailing: side))
    }

    /// The List of a page made of boxes: plain, so nothing clips the boxes,
    /// and rows as short as their content, so a heading row is the legend's
    /// height and a box's closing row its few points.
    func formList() -> some View {
        listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 1)
    }
}

/// The first row of a boxed List section: the legend, set in the top rule.
struct FormListHeading: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        FormLegend(title)
            .formRow(
                .first,
                // Room above for the gap between boxes, below for the open
                // corner; the rule runs through the middle, under the legend.
                insets: EdgeInsets(top: 8, leading: FormSectionStyle.listMargin + FormSectionStyle.legendInset,
                                   bottom: 8, trailing: FormSectionStyle.listMargin),
                legend: true
            )
    }
}

/// A boxed section in a List (#801): the legend row (or a thin top edge when
/// there is no heading), the rows — each drawing the box's sides — and a thin
/// row that closes the box. The rows keep their swipe actions; a row's own
/// `pageRow()` would hide its edge, so rows inside leave it off.
struct FormListSection<Content: View>: View {
    let title: String?
    let content: Content

    init(_ title: String?, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        Section {
            if let title {
                FormListHeading(title)
            } else {
                // Tall enough that the open corner is the same as a box's
                // with a legend.
                Color.clear.frame(height: OpenCornerEdge.gap)
                    .formRow(.first, insets: EdgeInsets())
                    .accessibilityHidden(true)
            }
            Group { content }.formRow(.middle)
            FormListClose()
        }
    }
}

/// The last row of a boxed List section: the box's bottom rule.
struct FormListClose: View {
    var body: some View {
        // The open corner's height, so the last row's sides stop where a
        // scrolling box's do.
        Color.clear.frame(height: OpenCornerEdge.gap)
            .formRow(.last, insets: EdgeInsets())
            .accessibilityHidden(true)
    }
}

/// The box's edge with its CORNERS LEFT OPEN (owner, 2026-12-20): each side
/// stops short of the corner, and the top and bottom rules run nearly
/// straight to a soft end — the calculator as first drawn, which the owner
/// chose for every box («the calculator not closed borders in the corners»,
/// and on 2026-12-21 the sample's corners over the tighter hooks that
/// followed: wide gaps, no bracket). Every boxed section draws its edge with
/// this and nothing else; `FormBoxTests` holds that, and that the corners
/// stay open.
struct OpenCornerEdge: Shape {
    var top = true
    var bottom = true
    /// The top rule through the middle of the rect, not its top — a List's
    /// heading row, whose legend sits on the rule.
    var topAtMiddle = false

    /// How far each rule stops short of the corner, both ways — wide, as in
    /// the sample, so the corner reads as open rather than as a bracket.
    static let gap: CGFloat = 20
    /// How far the top and bottom rules' ends drop toward the corner…
    static let curl: CGFloat = 2
    /// …and over how long a stretch: a soft taper, not a hook.
    static let curlRun: CGFloat = 12

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: 0.5, dy: 0.5)
        let g = Self.gap, c = Self.curl, run = Self.curlRun
        let topY = topAtMiddle ? rect.midY : r.minY
        var p = Path()
        if top {
            p.move(to: CGPoint(x: r.minX + g, y: topY + c))
            p.addQuadCurve(to: CGPoint(x: r.minX + g + run, y: topY), control: CGPoint(x: r.minX + g + run / 2, y: topY))
            p.addLine(to: CGPoint(x: r.maxX - g - run, y: topY))
            p.addQuadCurve(to: CGPoint(x: r.maxX - g, y: topY + c), control: CGPoint(x: r.maxX - g - run / 2, y: topY))
        }
        if bottom {
            p.move(to: CGPoint(x: r.minX + g, y: r.maxY - c))
            p.addQuadCurve(to: CGPoint(x: r.minX + g + run, y: r.maxY), control: CGPoint(x: r.minX + g + run / 2, y: r.maxY))
            p.addLine(to: CGPoint(x: r.maxX - g - run, y: r.maxY))
            p.addQuadCurve(to: CGPoint(x: r.maxX - g, y: r.maxY - c), control: CGPoint(x: r.maxX - g - run / 2, y: r.maxY))
        }
        // The sides, from below the top corner to above the bottom one. A row
        // that neither starts nor ends the box runs them its whole height; one
        // too short to clear a corner draws none, and the next row carries on.
        let from = top ? topY + g : rect.minY
        let to = bottom ? r.maxY - g : rect.maxY
        if to > from {
            p.move(to: CGPoint(x: r.minX, y: from))
            p.addLine(to: CGPoint(x: r.minX, y: to))
            p.move(to: CGPoint(x: r.maxX, y: from))
            p.addLine(to: CGPoint(x: r.maxX, y: to))
        }
        return p
    }
}
