import Charts
import SwiftUI

/// The price curve, slid sideways like the weather's (`SlidingChart`), and back
/// at the last price five seconds after it is let go (`PriceCurve`).
struct PriceChart: View {
    let curve: PriceCurve
    /// What the period at rest says, for VoiceOver.
    let label: String

    var body: some View {
        let scale = ChartScale(domain: curve.domain, most: 5)
        SlidingChart(units: curve.days, pastUnits: curve.pastDays, unitWidth: 0, scale: scale, marksNow: false) { report in
            plot(from: curve.start, to: curve.end, scale: scale, label: label)
                .reportsPlot(report)
        } past: {
            plot(from: curve.earliest, to: curve.start, scale: scale, label: pastLabel)
        }
    }

    private func plot(from: Date, to: Date, scale: ChartScale, label: String) -> some View {
        let shown = curve.lines.flatMap(\.points).filter { $0.day >= from && $0.day < to }
        return Chart {
            ForEach(curve.lines) { line in
                let points = PriceCurve.around(line.points, from: from, to: to)
                ForEach(points, id: \.day) { point in
                    LineMark(x: .value("Дата", point.day), y: .value("Цена", point.price),
                             series: .value("Източник", line.id))
                        .foregroundStyle(Palette.Gold.text)
                        .interpolationMethod(.monotone)
                        .opacity(line.leads ? 1 : 0.5)
                    // A line through one point draws nothing: the owner's
                    // screenshot (2026-11-15) showed «1 мес.» for wheat as bare
                    // gridlines, the weekly EC price having one point in it. A
                    // sparse range shows its points as dots.
                    if PriceCurve.showsDots(points.count) {
                        PointMark(x: .value("Дата", point.day), y: .value("Цена", point.price))
                            .foregroundStyle(Palette.Gold.text)
                            .opacity(line.leads ? 1 : 0.5)
                    }
                }
            }
        }
        .chartXScale(domain: from...max(to, from))
        .chartYScale(domain: scale.domain)
        .chartPlotStyle { $0.clipped() }
        .chartXAxis {
            // None in the last of the width, where its words would be cut.
            AxisMarks(values: PriceCurve.marks(from: from, to: to.addingTimeInterval(-curve.days * 86_400 * 0.1), days: curve.days)) { value in
                AxisGridLine()
                if let date = value.as(Date.self) {
                    AxisValueLabel {
                        Text(BgDate.priceAxis(date, days: curve.days))
                            .font(.caption2)
                            .axisLabelScaling()
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: scale.ticks) { _ in AxisGridLine() }
        }
        .frame(height: 220)
        // Hold, then slide (owner, 2026-11-19): the held day's price and date,
        // and whose price it is once there is more than one source.
        .chartScrub(dates: shown.map(\.day), label: label) { day in
            guard let line = curve.lines.first(where: { $0.points.contains { $0.day == day } }),
                  let point = line.points.first(where: { $0.day == day }) else { return nil }
            var values = [ChartReading.Value(text: Num.text(point.price), y: point.price)]
            if curve.lines.count > 1 { values.append(.init(text: SeriesSource.publisher(of: line.series))) }
            return ChartReading(date: day, title: BgDate.rowDay(day), values: values)
        }
    }

    private var pastLabel: String {
        let before = curve.lines.flatMap(\.points).filter { $0.day >= curve.earliest && $0.day < curve.start }.map(\.price)
        guard let low = before.min(), let high = before.max() else { return "По-стари цени" }
        return "По-стари цени, от \(Num.text(low)) до \(Num.text(high))"
    }
}
