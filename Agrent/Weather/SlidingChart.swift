import SwiftUI

/// The numbers beside a chart: its scale's bounds and the lines drawn on it.
struct ChartScale: Equatable, Sendable {
    let domain: ClosedRange<Double>
    let ticks: [Double]

    /// Round steps (1, 2, 5, and those by tens), the smallest that needs no
    /// more than `most` lines; the step before it when that would leave a
    /// single line, which is no scale. Whole multiples of the step, so zero is
    /// exactly 0 and never a −0 that would print «-0».
    init(domain: ClosedRange<Double>, most: Int = 6) {
        self.domain = domain
        let span = domain.upperBound - domain.lowerBound
        guard span > 0, span.isFinite, most > 1 else {
            ticks = [domain.lowerBound]
            return
        }
        let base = pow(10, (log10(span / Double(most))).rounded(.down))
        var step = base
        for factor in [1.0, 2, 5, 10, 20, 50] {
            let candidate = base * factor
            let lines = Self.multiples(of: candidate, in: domain).count
            if lines >= 2 || factor == 1 { step = candidate }
            if lines <= most { break }
        }
        ticks = Self.multiples(of: step, in: domain).map { Double($0) * step }
    }

    private static func multiples(of step: Double, in domain: ClosedRange<Double>) -> [Int] {
        let slack = 1e-9
        let first = Int((domain.lowerBound / step - slack).rounded(.up))
        let last = Int((domain.upperBound / step + slack).rounded(.down))
        return first <= last ? Array(first...last) : []
    }

    /// Where a value stands from the top, 0…1.
    func fromTop(_ value: Double) -> Double {
        let span = domain.upperBound - domain.lowerBound
        return span > 0 ? (domain.upperBound - value) / span : 0
    }
}

/// A chart wider than the screen, slid sideways with a finger, with its scale
/// standing still beside it (owner, 2026-12-26: «slideable right and left»).
///
/// OUR OWN SCROLL VIEW, not Swift Charts' `chartScrollableAxes`. Every chart
/// here is read by holding a finger on it, through a UIKit view laid over the
/// chart (`ChartScrub`), and that view would cover the chart's own scrolling.
/// Inside a scroll view it does not: the hold gives up as soon as the finger
/// moves, and the scroll view takes it, which is how the page already scrolls
/// under these charts.
///
/// The scale is drawn here and not by the chart, or it would slide away. It
/// takes its place from the chart's real plot (`reportsPlot`), so a number
/// stands on its own line whatever the axis under the chart measures.
///
/// THE PAST IS A CHART OF ITS OWN, joined to the forecast on its left: the week
/// that was and the ten days to come in one would be wider than a layer may be
/// on some phones, and a person using VoiceOver gets each by its own name. Now
/// is where they meet, marked with a line, and where the chart rests
/// (`SlideHome`).
struct SlidingChart<Past: View, Content: View>: View {
    /// How many hours or days the chart has from now on, and before now.
    let units: Double
    let pastUnits: Double
    /// A unit's width; wider when what is ahead would not fill the screen.
    let unitWidth: CGFloat
    let scale: ChartScale
    /// Rests at the far end and not at now: the rain by the day.
    var restsAtEnd = false
    /// Whether the two meet at now. A price's period begins there instead.
    var marksNow = true
    /// Given what to call with the chart's plot; the chart does it with
    /// `reportsPlot`.
    @ViewBuilder let chart: (@escaping (CGRect) -> Void) -> Content
    @ViewBuilder let past: () -> Past

    @State private var viewport: CGFloat = 0
    @State private var plot: CGRect = .zero
    @State private var hold = ChartHold()

    private var unit: CGFloat { max(unitWidth, units > 0 ? viewport / units : 0) }
    private var pastWidth: CGFloat { unit * pastUnits }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 0) {
                    if pastUnits > 0 {
                        past()
                            .frame(width: pastWidth)
                            .overlay(alignment: .topTrailing) { if marksNow { nowLine } }
                    }
                    chart { plot = $0 }
                        .frame(width: unit * units)
                }
                .environment(\.chartHold, hold)
                .background { SlideHome(home: restsAtEnd ? nil : pastWidth, hold: hold).accessibilityHidden(true) }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { viewport = $0 }
            numbers
        }
    }

    private var nowLine: some View {
        Rectangle()
            .fill(Palette.Gold.text.opacity(0.7))
            .frame(width: 1, height: plot.height)
            .offset(y: plot.minY)
            .accessibilityHidden(true)
    }

    private var numbers: some View {
        ZStack(alignment: .topLeading) {
            ForEach(scale.ticks, id: \.self) { tick in
                Text(Num.text(tick))
                    .font(.caption2)
                    .axisLabelScaling()
                    .foregroundStyle(Palette.secondaryText)
                    // No height of its own, so the number is centred on its line.
                    .frame(height: 0)
                    .offset(y: plot.minY + scale.fromTop(tick) * plot.height)
            }
        }
        .opacity(plot.height > 0 ? 1 : 0)
        .accessibilityHidden(true)
    }
}

extension SlidingChart where Past == EmptyView {
    /// A chart that holds its own past.
    init(units: Double, unitWidth: CGFloat, scale: ChartScale, restsAtEnd: Bool = false,
         @ViewBuilder chart: @escaping (@escaping (CGRect) -> Void) -> Content) {
        self.init(units: units, pastUnits: 0, unitWidth: unitWidth, scale: scale, restsAtEnd: restsAtEnd,
                  chart: chart, past: { EmptyView() })
    }
}

extension View {
    /// Says where the chart's plot is inside it, now and when it changes.
    func reportsPlot(_ report: @escaping (CGRect) -> Void) -> some View {
        chartBackground { proxy in
            GeometryReader { geometry in
                let plot = proxy.plotFrame.map { geometry[$0] } ?? .zero
                Color.clear.onChange(of: plot, initial: true) { _, new in report(new) }
            }
        }
    }
}

extension EnvironmentValues {
    /// Set when the chart is inside a `SlidingChart`: the card a held finger
    /// reads must stay in the part that shows, and the chart must not slide
    /// away while it is read (`ChartScrub`).
    @Entry var chartHold: ChartHold? = nil
}
