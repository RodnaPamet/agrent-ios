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
        LegendBoxLayout(hasLegend: title != nil) {
            OpenCornerEdge().tapered().fill(FormSectionStyle.edge)
                .accessibilityHidden(true)
            if let title {
                FormLegend(title)
            }
            VStack(alignment: .leading, spacing: 10) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
    }
}

/// A box, its heading and its content, placed by the heading's own height:
/// the top rule runs through the MIDDLE of the heading (owner, 2026-12-21:
/// «center the 'what' and all relevant words»), and the content starts below
/// all of it.
///
/// A layout rather than an overlay moved up by half the heading's height,
/// which took no room: a heading on two lines («Дял от площта по нитратната
/// програма») touched the box above it and the text below (owner,
/// 2026-12-22). `FormLegendPlacementTests` measures the rendered box.
private struct LegendBoxLayout: Layout {
    let hasLegend: Bool

    /// The heading's height — none without a heading — and the content's.
    private func heights(width: CGFloat, _ subviews: Subviews) -> (legend: CGFloat, content: CGFloat) {
        let legend = hasLegend
            ? subviews[1].sizeThatFits(ProposedViewSize(width: width - 2 * FormSectionStyle.legendInset, height: nil)).height
            : 0
        let content = subviews[subviews.count - 1]
            .sizeThatFits(ProposedViewSize(width: width - 2 * FormSectionStyle.inner, height: nil)).height
        return (legend, content)
    }

    /// From the box's top to its content.
    private func lead(_ legend: CGFloat) -> CGFloat {
        hasLegend ? legend + FormSectionStyle.underLegend : FormSectionStyle.inner
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 0)).width
        let (legend, content) = heights(width: width, subviews)
        return CGSize(width: width, height: lead(legend) + content + FormSectionStyle.inner)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (legend, content) = heights(width: bounds.width, subviews)
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY + legend / 2),
                          proposal: ProposedViewSize(width: bounds.width, height: bounds.height - legend / 2))
        if hasLegend {
            subviews[1].place(at: CGPoint(x: bounds.midX, y: bounds.minY), anchor: .top,
                              proposal: ProposedViewSize(width: bounds.width - 2 * FormSectionStyle.legendInset, height: legend))
        }
        subviews[subviews.count - 1].place(
            at: CGPoint(x: bounds.minX + FormSectionStyle.inner, y: bounds.minY + lead(legend)),
            proposal: ProposedViewSize(width: bounds.width - 2 * FormSectionStyle.inner, height: content))
    }
}

/// The boxes of a scrolling page, one under another at the app's one distance
/// (owner, 2026-12-22, sample «В»). Each page had its own number before, 16 on
/// some and 18 on others; `FormBoxTests` holds that they come through here.
struct FormSections<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: FormSectionStyle.between) {
            content
        }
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
            // A heading too long for one line stays centred on its rule.
            .multilineTextAlignment(.center)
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
    /// From the heading's letters down to the content.
    static let underLegend: CGFloat = 10
    /// From one box's bottom rule to the next one's heading. With half a
    /// one-line heading (8) the two RULES are 32 apart: the owner's choice of
    /// four samples (2026-12-22, «increase the spacing between the sections»),
    /// 16 before.
    static let between: CGFloat = 24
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
    /// The box's first or last row of content (`OpenCornerEdge.sidesFadeIn`).
    var fadeIn = false
    var fadeOut = false
    /// How much of the fade the heading row above has already drawn.
    var fadedAbove: CGFloat = 0
    /// Page left over the top rule and under the bottom one, between boxes.
    var above: CGFloat = 0
    var below: CGFloat = 0

    var body: some View {
        ZStack {
            Palette.Surface.page
            OpenCornerEdge(
                top: position == .first || position == .only,
                bottom: position == .last || position == .only,
                topAtMiddle: legend,
                sidesFadeIn: fadeIn,
                sidesFadeOut: fadeOut,
                fadedAbove: fadedAbove
            )
            .tapered()
            .fill(FormSectionStyle.edge)
            .padding(.top, above)
            .padding(.bottom, below)
            .padding(.horizontal, FormSectionStyle.listMargin)
        }
    }
}

extension View {
    /// A List row as its part of a boxed section (#801), in a plain list. The
    /// List's own separator stays between a box's rows, kept inside the box
    /// by the trailing guide; the heading and closing rows hide theirs.
    func formRow(_ position: FormRowPosition, insets: EdgeInsets? = nil, legend: Bool = false,
                 fadeIn: Bool = false, fadeOut: Bool = false, fadedAbove: CGFloat = 0,
                 above: CGFloat = 0, below: CGFloat = 0) -> some View {
        let side = FormSectionStyle.listMargin + FormSectionStyle.inner
        return frame(maxWidth: .infinity, alignment: .leading)
            .alignmentGuide(.listRowSeparatorTrailing) { d in d[.trailing] }
            .listRowBackground(FormRowEdge(position: position, legend: legend, fadeIn: fadeIn, fadeOut: fadeOut,
                                           fadedAbove: fadedAbove, above: above, below: below))
            .listRowSeparatorTint(FormSectionStyle.edge.opacity(0.5))
            // Each edge set ONCE: an all-edges call before a `.bottom` one
            // wins over it, and the last row's divider stayed on screen. That
            // divider would run just above the box's bottom rule — a double
            // line where the sample has one.
            .listRowSeparator(position == .middle ? .visible : .hidden, edges: .top)
            .listRowSeparator(position == .middle && !fadeOut ? .visible : .hidden, edges: .bottom)
            .listRowInsets(insets ?? EdgeInsets(top: 10, leading: side, bottom: 10, trailing: side))
    }

    /// The List of a page made of boxes: plain, so nothing clips the boxes,
    /// and rows as short as their content, so a heading row is the legend's
    /// height and a box's closing row its few points.
    func formList() -> some View {
        listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 1)
    }

    /// A row on a page of boxes that is NOT in a box — the calculator's crop
    /// picker, a page's lead text. The page colour, and NO divider: a plain
    /// List draws one above and below such a row, and on «Калкулатор» those
    /// were two straight full-width lines over the boxes that the sample the
    /// owner chose does not have (owner, 2026-12-21: «the borders are still
    /// not changed»). On a page of boxes the only lines are the boxes' own.
    func formPageRow() -> some View {
        pageRow()
            .listRowSeparator(.hidden)
    }
}

/// The first row of a boxed List section: the legend, set in the top rule.
struct FormListHeading: View {
    let title: String
    /// The legend's height, told to the section: the sides start in this row
    /// and the first row of content carries their fade on from there.
    @Binding var legendHeight: CGFloat

    init(_ title: String, legendHeight: Binding<CGFloat>) {
        self.title = title
        _legendHeight = legendHeight
    }

    /// The rule runs through the middle, under the legend. Equal above and
    /// below, so the middle of the row is the middle of the letters; the rest
    /// of the gap between boxes is the closing row's (`FormListClose`).
    static let insets = EdgeInsets(top: 8, leading: FormSectionStyle.listMargin + FormSectionStyle.legendInset,
                                   bottom: 8, trailing: FormSectionStyle.listMargin + FormSectionStyle.legendInset)

    var body: some View {
        // Centred in the top rule, as in `FormSection` (owner, 2026-12-21).
        FormLegend(title)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { legendHeight = $0 }
            .frame(maxWidth: .infinity, alignment: .center)
            .formRow(.first, insets: Self.insets, legend: true)
    }
}

/// A boxed section in a List (#801): the legend row (or a thin top edge when
/// there is no heading), the rows — each drawing the box's sides — and a thin
/// row that closes the box. The rows keep their swipe actions; a row's own
/// `pageRow()` would hide its edge, so rows inside leave it off.
struct FormListSection<Content: View>: View {
    let title: String?
    let content: Content
    /// One line of the heading until it is measured (`FormListHeading`).
    @State private var legendHeight: CGFloat = 16

    init(_ title: String?, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        Section {
            if let title {
                FormListHeading(title, legendHeight: $legendHeight)
            } else {
                // The open corner's height, and over it what a heading's row
                // takes above its rule, so this box is as far from the one
                // before.
                Color.clear.frame(height: FormListClose.below + OpenCornerEdge.gap)
                    .formRow(.first, insets: EdgeInsets(), above: FormListClose.below)
                    .accessibilityHidden(true)
            }
            rows
            FormListClose()
        }
        // A plain List also rules a line across the page above and below each
        // SECTION; the box draws its own edge, so those would be lines outside
        // it (see `formPageRow`).
        .listSectionSeparator(.hidden)
    }
}

extension FormListSection {
    /// How much of the sides the heading row draws: from the open corner
    /// under its rule to the row's end.
    var fadedAbove: CGFloat {
        guard title != nil else { return 0 }
        return max(0, legendHeight / 2 + FormListHeading.insets.bottom - OpenCornerEdge.gap)
    }

    /// The rows, each drawing its slice of the box. From iOS 18 the box
    /// knows which row is its first and which its last, and their sides fade
    /// in and out as the sample's do; on iOS 17 every row draws its sides at
    /// full weight, the look before.
    @ViewBuilder
    var rows: some View {
        if #available(iOS 18, *) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    row.formRow(.middle, fadeIn: row.id == rows.first?.id, fadeOut: row.id == rows.last?.id,
                                fadedAbove: row.id == rows.first?.id ? fadedAbove : 0)
                }
            }
        } else {
            Group { content }.formRow(.middle)
        }
    }
}

/// The last row of a boxed List section: the box's bottom rule, and under it
/// the gap to the next box.
struct FormListClose: View {
    /// The next heading row has the rest of the gap above its letters.
    static let below = FormSectionStyle.between - FormListHeading.insets.top

    var body: some View {
        // The open corner's height, so the last row's sides stop where a
        // scrolling box's do.
        Color.clear.frame(height: OpenCornerEdge.gap + Self.below)
            .formRow(.last, insets: EdgeInsets(), below: Self.below)
            .accessibilityHidden(true)
    }
}

/// The box's edge with its CORNERS LEFT OPEN (owner, 2026-12-20): each side
/// stops short of the corner, and the top and bottom rules run nearly
/// straight to a soft end — the calculator as first drawn, which the owner
/// chose for every box («the calculator not closed borders in the corners»,
/// and on 2026-12-21 straight rules over the hooks that followed; the opening
/// itself was made small on 2026-12-22, «close the borders at the corners a
/// bit more»). Every boxed section draws its edge with
/// this and nothing else; `FormBoxTests` holds that, and that the corners
/// stay open.
struct OpenCornerEdge: Shape {
    var top = true
    var bottom = true
    /// The top rule through the middle of the rect, not its top — a List's
    /// heading row, whose legend sits on the rule.
    var topAtMiddle = false
    /// A List row that is its box's FIRST below the heading, or its LAST
    /// above the closing row: its sides fade in at its top, or out at its
    /// bottom, as the sample's do (owner, 2026-12-21: «borders are still not
    /// fixed» — the sides started at full weight where the first row began).
    var sidesFadeIn = false
    var sidesFadeOut = false
    /// How far the sides have already run above this row, so a fade that
    /// starts in a List's heading row goes on in the next instead of starting
    /// over.
    var fadedAbove: CGFloat = 0

    /// How far each rule stops short of the corner, both ways: nearly closed,
    /// and still open (owner, 2026-12-22, sample «В»; 20 before). The rules
    /// thin over their last stretch (`TaperedEdge`), so the opening looks
    /// wider than this.
    static let gap: CGFloat = 6
    /// How far the top and bottom rules' ends drop toward the corner: NONE.
    /// The rules are STRAIGHT, as in the sample (owner, 2026-12-21, on the
    /// phone: «look at the curved upper borders on the phone and the straight
    /// borders on the sample»); their ends soften by thinning (`TaperedEdge`),
    /// never by bending. Kept as a number so the test can hold it at zero.
    static let curl: CGFloat = 0
    /// The stretch at each end the rule is drawn in, sampled finely so the
    /// thinning has points to run along.
    static let curlRun: CGFloat = 12

    /// One rule or side of the edge, as points along its middle, and whether
    /// each end is a REAL end — at an open corner — or only where a List row
    /// stops and the next row's side carries on.
    struct Run {
        var points: [CGPoint]
        var openStart: Bool
        var openEnd: Bool
        /// The length of the same side already drawn by the row above.
        var before: CGFloat = 0
    }

    /// Longer than any box: a list row is a few thousand points at the most.
    private static let longest: CGFloat = 100_000

    /// False for NaN as well, which is not under anything.
    private static func isDrawable(_ rect: CGRect) -> Bool {
        [rect.minX, rect.minY, rect.maxX, rect.maxY].allSatisfy { abs($0) < longest }
    }

    /// The rules and sides, each a run of points: the corner ends' soft drops
    /// are sampled, so a run can be drawn thinning along its length.
    ///
    /// None in a rect with no real size: SwiftUI hands one over while a list is
    /// updating, and the count of points along an endless rule stopped the app
    /// (build 335, 2026-12-26). The next layout has the real one.
    func runs(in rect: CGRect) -> [Run] {
        guard Self.isDrawable(rect) else { return [] }
        let r = rect.insetBy(dx: 0.5, dy: 0.5)
        let g = Self.gap, c = Self.curl, run = Self.curlRun
        let topY = topAtMiddle ? rect.midY : r.minY
        func rule(at y: CGFloat, dropTo cy: CGFloat) -> Run {
            var pts = Self.quad(from: CGPoint(x: r.minX + g, y: cy), control: CGPoint(x: r.minX + g + run / 2, y: y),
                                to: CGPoint(x: r.minX + g + run, y: y))
            pts += Self.quad(from: CGPoint(x: r.maxX - g - run, y: y), control: CGPoint(x: r.maxX - g - run / 2, y: y),
                             to: CGPoint(x: r.maxX - g, y: cy))
            return Run(points: pts, openStart: true, openEnd: true)
        }
        var out: [Run] = []
        if top { out.append(rule(at: topY, dropTo: topY + c)) }
        if bottom { out.append(rule(at: r.maxY, dropTo: r.maxY - c)) }
        // The sides, from below the top corner to above the bottom one. A row
        // that neither starts nor ends the box runs them its whole height; one
        // too short to clear a corner draws none, and the next row carries on.
        let from = top ? topY + g : rect.minY
        let to = bottom ? r.maxY - g : rect.maxY
        if to > from {
            for x in [r.minX, r.maxX] {
                out.append(Run(points: [CGPoint(x: x, y: from), CGPoint(x: x, y: to)],
                               openStart: top || sidesFadeIn, openEnd: bottom || sidesFadeOut,
                               before: fadedAbove))
            }
        }
        return out
    }

    /// The middle line of every run — what the tests measure the corners on.
    func path(in rect: CGRect) -> Path {
        var p = Path()
        for run in runs(in: rect) {
            p.addLines(run.points)
        }
        return p
    }

    private static func quad(from a: CGPoint, control c: CGPoint, to b: CGPoint) -> [CGPoint] {
        stride(from: 0.0, through: 1.0, by: 1.0 / 8).map { t in
            let u = 1 - t
            return CGPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x,
                           y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
        }
    }

    /// The edge as the sample draws it (owner, 2026-12-21: «the lines become
    /// thinner at the end in the sample»): full weight along each rule and
    /// side, thinning to a hair over its last stretch into an open corner.
    func tapered(width: CGFloat = 1) -> TaperedEdge {
        TaperedEdge(edge: self, width: width)
    }
}

/// `OpenCornerEdge` drawn as filled ribbons rather than a stroke, because a
/// stroke has one width all along. Fill it with the box colour.
struct TaperedEdge: Shape {
    let edge: OpenCornerEdge
    let width: CGFloat
    /// How long the thinning runs, back from an open end…
    static let taperRun: CGFloat = 36
    /// …and what is left of the width at the very end: a hair, not a point,
    /// so the end stays visible.
    static let endWidth: CGFloat = 0.15

    func path(in rect: CGRect) -> Path {
        var p = Path()
        for run in edge.runs(in: rect) {
            p.addPath(ribbon(run))
        }
        return p
    }

    /// The width at a distance along a run: eased from `endWidth` up to full
    /// over `taperRun` at each OPEN end, full everywhere else.
    func width(along s: CGFloat, of length: CGFloat, run: OpenCornerEdge.Run) -> CGFloat {
        func ease(_ d: CGFloat) -> CGFloat {
            let t = min(max(d / Self.taperRun, 0), 1)
            let smooth = t * t * (3 - 2 * t)
            return Self.endWidth + (1 - Self.endWidth) * smooth
        }
        var f: CGFloat = 1
        if run.openStart { f = min(f, ease(s + run.before)) }
        if run.openEnd { f = min(f, ease(length - s)) }
        return width * f
    }

    private func ribbon(_ run: OpenCornerEdge.Run) -> Path {
        // Points every couple of points along the run, so the width can change
        // along a straight stretch as well as along the sampled curves.
        var pts: [CGPoint] = []
        for (a, b) in zip(run.points, run.points.dropFirst()) {
            let n = max(1, Int((hypot(b.x - a.x, b.y - a.y) / 2).rounded(.up)))
            for i in 0..<n {
                let t = CGFloat(i) / CGFloat(n)
                pts.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        if let last = run.points.last { pts.append(last) }
        guard pts.count > 1 else { return Path() }

        var along: [CGFloat] = [0]
        for (a, b) in zip(pts, pts.dropFirst()) {
            along.append(along[along.count - 1] + hypot(b.x - a.x, b.y - a.y))
        }
        let length = along[along.count - 1]
        var left: [CGPoint] = [], right: [CGPoint] = []
        for i in pts.indices {
            let a = pts[max(i - 1, 0)], b = pts[min(i + 1, pts.count - 1)]
            let dx = b.x - a.x, dy = b.y - a.y
            let d = max(hypot(dx, dy), 0.0001)
            let half = width(along: along[i], of: length, run: run) / 2
            let nx = -dy / d * half, ny = dx / d * half
            left.append(CGPoint(x: pts[i].x + nx, y: pts[i].y + ny))
            right.append(CGPoint(x: pts[i].x - nx, y: pts[i].y - ny))
        }
        var p = Path()
        p.addLines(left + right.reversed())
        p.closeSubpath()
        return p
    }
}
