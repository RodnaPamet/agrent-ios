import Charts
import SwiftUI
import UIKit

/// What a held finger reads at one point of a chart: the day or hour, and
/// each line's value there. `y` places that line's dot on the chart; nil
/// draws none, as for a bar.
struct ChartReading: Equatable {
    struct Value: Equatable {
        let text: String
        var y: Double? = nil
        var color: Color = Palette.accent
    }

    let date: Date
    /// «14 ноември», «чт 14 ч».
    let title: String
    let values: [Value]

    /// What VoiceOver says for the point: the same words the card shows.
    var spoken: String { A11y.sentence([title] + values.map(\.text)) }
}

/// The rules of reading a chart with a finger, apart from the view so they
/// are tests rather than screens.
enum ChartScrub {
    /// How long the finger stays before the chart starts reading. A long
    /// press fails as soon as the finger travels, so a scroll that begins on
    /// a chart still scrolls the page.
    static let hold: Double = 0.25

    /// The point whose date is closest to `date`: the finger lands between
    /// two points far more often than on one, and the card shows a real one.
    static func nearest(to date: Date, in dates: [Date]) -> Date? {
        dates.min { abs($0.timeIntervalSince(date)) < abs($1.timeIntervalSince(date)) }
    }

    /// One point on from `from`, for VoiceOver's swipe: the first swipe lands
    /// on the latest point (on a forecast, on the first: now, not ten days
    /// out), and the ends hold rather than wrap.
    static func step(from: Date?, by offset: Int, in dates: [Date], startsAtFirst: Bool = false) -> Date? {
        guard !dates.isEmpty else { return nil }
        guard let from, let here = dates.firstIndex(of: from) else {
            return startsAtFirst ? dates.first : dates.last
        }
        return dates[min(max(here + offset, 0), dates.count - 1)]
    }

    /// Where a plot wider than the screen shows: the part inside the scroll
    /// view's window, or the whole plot should the two not meet.
    static func showing(plot: ClosedRange<CGFloat>, window: ClosedRange<CGFloat>) -> ClosedRange<CGFloat> {
        plot.overlaps(window) ? plot.clamped(to: window) : plot
    }

    /// Which side of the held line the card goes: away from the finger, so
    /// the finger never covers what it reads, and inside the chart, so a
    /// List row never clips it.
    static func cardLeading(x: CGFloat, width: CGFloat, card: CGFloat, gap: CGFloat = 8) -> CGFloat {
        let right = x + gap
        let left = x - gap - card
        let preferred = x < width / 2 ? right : left
        return min(max(preferred, 0), max(width - card, 0))
    }
}

extension View {
    /// Every chart in the app is read with a finger (owner, 2026-12-03, after
    /// Тенденции's price curve of 2026-11-19): hold, then slide, and the
    /// point under the finger shows its value in a card; lifting the finger
    /// puts the chart back. `ChartScrubRatchetTests` holds every `Chart` to it.
    ///
    /// The modifier is the chart's whole accessibility element, so put it
    /// LAST: `label` is what the chart is, `value` what it says at rest, and
    /// swiping up or down steps through the points — the held finger's
    /// reading for VoiceOver.
    ///
    /// `startsAtFirst` is for a forecast, whose first point is now.
    ///
    /// `onTap`, when given, is what a short tap on the chart does: a chart on
    /// «Дом» opens its screen, and a tap must not be eaten by the hold.
    func chartScrub(
        dates: [Date],
        label: String,
        value: String? = nil,
        startsAtFirst: Bool = false,
        onTap: (() -> Void)? = nil,
        reading: @escaping (Date) -> ChartReading?
    ) -> some View {
        modifier(ChartScrubModifier(
            dates: Array(Set(dates)).sorted(), label: label, value: value,
            startsAtFirst: startsAtFirst, onTap: onTap, reading: reading))
    }
}

private struct ChartScrubModifier: ViewModifier {
    let dates: [Date]
    let label: String
    let value: String?
    let startsAtFirst: Bool
    let onTap: (() -> Void)?
    let reading: (Date) -> ChartReading?

    @Environment(\.chartHold) private var hold

    @State private var held: Date?
    @State private var cardWidth: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    ZStack(alignment: .topLeading) {
                        ChartTouches(onTap: onTap) { point in
                            hold(at: point, proxy: proxy, geometry: geometry)
                        }
                        if let held, let shown = reading(held), let plot = proxy.plotFrame {
                            marker(shown, proxy: proxy, plot: geometry[plot],
                                   showing: showing(geometry[plot], in: geometry))
                                .allowsHitTesting(false)
                        }
                    }
                }
                .accessibilityHidden(true)
            }
            // New data is a new chart: whatever was held is gone.
            .onChange(of: dates) { held = nil }
            .onDisappear { hold?.isHeld = false }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(held.flatMap(reading)?.spoken ?? value ?? "")
            .accessibilityAdjustableAction { direction in
                let by = direction == .increment ? 1 : (direction == .decrement ? -1 : 0)
                held = ChartScrub.step(from: held, by: by, in: dates, startsAtFirst: startsAtFirst)
            }
            .modifier(TapAction(onTap: onTap))
    }

    /// The finger, held: the point under it, or nothing once it lifts.
    private func hold(at point: CGPoint?, proxy: ChartProxy, geometry: GeometryProxy) {
        hold?.isHeld = point != nil
        guard let point else {
            held = nil
            return
        }
        guard let plot = proxy.plotFrame,
              let date = proxy.value(atX: point.x - geometry[plot].origin.x, as: Date.self),
              let nearest = ChartScrub.nearest(to: date, in: dates)
        else { return }
        if nearest != held { held = nearest }
    }

    /// The part of the plot on screen: all of it, or what a `SlidingChart`
    /// has slid into view.
    private func showing(_ plot: CGRect, in geometry: GeometryProxy) -> ClosedRange<CGFloat> {
        guard hold != nil, let window = geometry.bounds(of: .scrollView(axis: .horizontal)) else { return plot.minX...plot.maxX }
        return ChartScrub.showing(plot: plot.minX...plot.maxX, window: window.minX...window.maxX)
    }

    /// The held point: a dashed line down the plot, a dot on each line, and
    /// the card beside it.
    private func marker(_ shown: ChartReading, proxy: ChartProxy, plot: CGRect,
                        showing: ClosedRange<CGFloat>) -> some View {
        let x = (proxy.position(forX: shown.date) ?? 0) + plot.minX
        return ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: CGPoint(x: x, y: plot.minY))
                path.addLine(to: CGPoint(x: x, y: plot.maxY))
            }
            .stroke(Palette.secondaryText.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

            ForEach(Array(shown.values.enumerated()), id: \.offset) { _, value in
                if let y = value.y, let position = proxy.position(forY: y) {
                    Circle()
                        .fill(value.color)
                        .stroke(Palette.Surface.card, lineWidth: 1.5)
                        .frame(width: 9, height: 9)
                        .position(x: x, y: position + plot.minY)
                }
            }

            card(shown)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { cardWidth = $0 }
                .offset(x: showing.lowerBound + ChartScrub.cardLeading(
                            x: x - showing.lowerBound, width: showing.upperBound - showing.lowerBound, card: cardWidth),
                        y: plot.minY)
        }
    }

    private func card(_ shown: ChartReading) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(shown.values.enumerated()), id: \.offset) { _, value in
                Text(value.text)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
            }
            Text(shown.title)
                .font(.caption2)
                .foregroundStyle(Palette.secondaryText)
        }
        // A card's words stop growing where the chart's axis does: the plot
        // is a fixed height, and the values are said to VoiceOver whole.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .fixedSize()
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Palette.Surface.bar, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.Surface.edge, lineWidth: 1) }
    }
}

/// The chart's touches, in UIKit's hands.
///
/// HELD, not a plain drag: the chart sits in a scrolling page. And UIKIT,
/// not a SwiftUI gesture: SwiftUI's long press sequenced before a drag kept
/// a drag that STARTED on a chart from scrolling a `List` at all (measured
/// on the weather sheet, 2026-12-03: A11yShots' drag down from the wind
/// chart moved nothing, on master it scrolled). `UILongPressGestureRecognizer`
/// fails the moment the finger travels more than a few points, so the
/// list's own pan takes it; held still for `ChartScrub.hold` it begins, and
/// then follows the finger wherever it slides — the scrub — until it lifts.
/// A tap waits for the hold to fail, so the two never both fire.
private struct ChartTouches: UIViewRepresentable {
    let onTap: (() -> Void)?
    let onHold: (CGPoint?) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let press = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.press(_:)))
        press.minimumPressDuration = ChartScrub.hold
        press.allowableMovement = 10
        view.addGestureRecognizer(press)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
        tap.require(toFail: press)
        view.addGestureRecognizer(tap)
        context.coordinator.tap = tap
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.parent = self
        // No action, no recognizer: a tap then reaches whatever is around
        // the chart (a «Дом» card takes its own).
        context.coordinator.tap?.isEnabled = onTap != nil
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    @MainActor
    final class Coordinator: NSObject {
        var parent: ChartTouches
        weak var tap: UITapGestureRecognizer?

        init(parent: ChartTouches) {
            self.parent = parent
        }

        @objc func press(_ recognizer: UILongPressGestureRecognizer) {
            switch recognizer.state {
            case .began, .changed: parent.onHold(recognizer.location(in: recognizer.view))
            default: parent.onHold(nil)
            }
        }

        @objc func tap(_ recognizer: UITapGestureRecognizer) {
            if recognizer.state == .ended { parent.onTap?() }
        }
    }
}

/// A chart that opens something is a button to VoiceOver too.
private struct TapAction: ViewModifier {
    let onTap: (() -> Void)?

    func body(content: Content) -> some View {
        if let onTap {
            content
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { onTap() }
        } else {
            content
        }
    }
}
