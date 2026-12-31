import Charts
import SwiftUI

/// The air pressure over the next 48 hours, and the week that was to its left
/// (owner, 2026-12-31): how a low comes and goes.
struct PressureChart: View {
    let hours: [WeatherReport.Hour]
    var past: [WeatherReport.Hour] = []
    var height: CGFloat = 160

    var body: some View {
        let values = (past + hours).map(\.pressureHPa)
        // Fitted, not from zero: a low is a few hPa, invisible on 0…1030.
        let scale = ChartScale(domain: ((values.min() ?? 1000) - 2)...((values.max() ?? 1030) + 2), most: 5)
        SlidingChart(units: Double(hours.count), pastUnits: past.units(until: hours.first?.date),
                     unitWidth: WindChart.hourWidth, scale: scale) { report in
            curve(hours, upTo: nil, scale: scale, label: Self.summary(hours)).reportsPlot(report)
        } past: {
            curve(past + hours.prefix(1), upTo: hours.first?.date, scale: scale,
                  label: WeatherWords.pastSummary("Налягане", past.map(\.pressureHPa), WeatherWords.pressure))
        }
    }

    private func curve(_ hours: [WeatherReport.Hour], upTo end: Date?, scale: ChartScale, label: String) -> some View {
        Chart(hours) { hour in
            LineMark(x: .value("Дата", hour.date), y: .value("hPa", hour.pressureHPa))
                .foregroundStyle(Palette.Gold.text)
                .interpolationMethod(.monotone)
        }
        .hourScales(hours, upTo: end, scale: scale)
        .chartXAxis {
            AxisMarks(values: WeatherWords.axisHours(hours)) { value in
                AxisGridLine()
                if let date = value.as(Date.self) {
                    AxisValueLabel {
                        Text(BgDate.hourAxis(date, past: end != nil)).font(.caption2).axisLabelScaling()
                    }
                }
            }
        }
        .frame(height: height)
        .chartScrub(dates: hours.map(\.date), label: label, startsAtFirst: end == nil) { date in
            guard let hour = hours.first(where: { $0.date == date }) else { return nil }
            return ChartReading(date: date, title: WeatherWords.hour(date, past: end != nil),
                                values: [.init(text: WeatherWords.pressure(hour.pressureHPa), y: hour.pressureHPa)])
        }
    }

    /// «Налягане през следващите 48 часа: от 1016 до 1005 hPa, най-ниско 1005».
    static func summary(_ hours: [WeatherReport.Hour]) -> String {
        let values = hours.map(\.pressureHPa)
        guard let first = values.first, let last = values.last else { return "Налягане" }
        return A11y.sentence([
            "Налягане през следващите 48 часа: от \(WeatherWords.pressure(first)) до \(WeatherWords.pressure(last))",
            values.min().map { "най-ниско \(WeatherWords.pressure($0))" },
        ])
    }
}
