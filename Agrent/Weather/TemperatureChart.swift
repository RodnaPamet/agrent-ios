import Charts
import SwiftUI

/// The temperature by the hour, ten days of it, slid sideways, and the week
/// that was to its left (owner, 2026-12-31): the weather page's first chart
/// (#713), and «Дом»'s weather card's (owner, 2026-12-03). One chart for both,
/// so the home screen cannot draw the same hours differently from the page.
///
/// One line in the accent; no feels-like line (owner's defaults,
/// 2026-12-03, #713). The dashed 0° line, the parcel «Риск» chart's frost
/// line, is drawn only when the hours come near 0° (`WeatherWords.nearsFrost`),
/// and FIRST, so the temperature line crosses over it rather than under it.
struct TemperatureChart: View {
    let hours: [WeatherReport.Hour]
    var past: [WeatherReport.Hour] = []
    var height: CGFloat = 160
    /// What a short tap does: «Дом» opens the weather page.
    var onTap: (() -> Void)? = nil

    /// About a day and a half on a phone. Ten days are 2400 points, 7200
    /// pixels at 3x, which stays under the 8192 a single layer may be on
    /// every phone iOS 17 runs on.
    static let hourWidth: CGFloat = 10

    var body: some View {
        let values = (past + hours).map(\.temperatureC)
        // Fitted, as the pressure chart is; 0° is in the scale only when its
        // line is drawn.
        let scale = ChartScale(domain: WeatherWords.temperatureDomain(values))
        SlidingChart(units: Double(hours.count), pastUnits: past.units(until: hours.first?.date),
                     unitWidth: Self.hourWidth, scale: scale) { report in
            curve(hours, upTo: nil, scale: scale, frost: WeatherWords.nearsFrost(values),
                  label: WeatherWords.temperatureSummary(hours))
                .reportsPlot(report)
        } past: {
            // To the first hour ahead, so the line does not break at now.
            curve(past + hours.prefix(1), upTo: hours.first?.date, scale: scale, frost: WeatherWords.nearsFrost(values),
                  label: WeatherWords.pastSummary("Температура", past.map(\.temperatureC), WeatherWords.spokenDegrees))
        }
    }

    /// `end` is where the past stops, at now; nil ahead.
    private func curve(_ hours: [WeatherReport.Hour], upTo end: Date?, scale: ChartScale, frost: Bool, label: String) -> some View {
        Chart {
            if frost {
                RuleMark(y: .value("°C", 0))
                    .foregroundStyle(Palette.secondaryText)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            ForEach(hours) { hour in
                LineMark(x: .value("Дата", hour.date), y: .value("°C", hour.temperatureC))
                    .foregroundStyle(Palette.Gold.text)
                    .interpolationMethod(.monotone)
            }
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
        .chartScrub(dates: hours.map(\.date), label: label, startsAtFirst: end == nil, onTap: onTap) { date in
            guard let hour = hours.first(where: { $0.date == date }) else { return nil }
            return ChartReading(date: date, title: WeatherWords.hour(date, past: end != nil),
                                values: [.init(text: WeatherWords.temperature(hour.temperatureC),
                                               y: hour.temperatureC)])
        }
    }
}
