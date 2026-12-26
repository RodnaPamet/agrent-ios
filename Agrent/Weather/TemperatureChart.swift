import Charts
import SwiftUI

/// The temperature by the hour, ten days of it, slid sideways: the weather
/// page's first chart (#713), and «Дом»'s weather card's (owner, 2026-12-03).
/// One chart for both, so the home screen cannot draw the same hours
/// differently from the page.
///
/// One line in the accent; no feels-like line (owner's defaults,
/// 2026-12-03, #713). The dashed 0° line, the parcel «Риск» chart's frost
/// line, is drawn only when the hours come near 0° (`WeatherWords.nearsFrost`),
/// and FIRST, so the temperature line crosses over it rather than under it.
struct TemperatureChart: View {
    let hours: [WeatherReport.Hour]
    var height: CGFloat = 160
    /// What a short tap does: «Дом» opens the weather page.
    var onTap: (() -> Void)? = nil

    /// About a day and a half on a phone. Ten days are 2400 points, 7200
    /// pixels at 3x, which stays under the 8192 a single layer may be on
    /// every phone iOS 17 runs on.
    static let hourWidth: CGFloat = 10

    var body: some View {
        let values = hours.map(\.temperatureC)
        // Fitted, as the pressure chart is; 0° is in the scale only when its
        // line is drawn.
        let scale = ChartScale(domain: WeatherWords.temperatureDomain(values))
        SlidingChart(width: CGFloat(hours.count) * Self.hourWidth, scale: scale) { report in
            Chart {
                if WeatherWords.nearsFrost(values) {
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
            .chartYScale(domain: scale.domain)
            .chartXScale(domain: WeatherWords.hourSpan(hours))
            .chartXAxis {
                AxisMarks(values: WeatherWords.axisHours(hours)) { value in
                    AxisGridLine()
                    if let date = value.as(Date.self) {
                        AxisValueLabel {
                            // Midnight says the day it begins.
                            Text(WeatherWords.startsDay(date) ? BgDate.weekdayShort(date) : BgDate.hourMark(date))
                                .font(.caption2).axisLabelScaling()
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(values: scale.ticks) { _ in AxisGridLine() }
            }
            .frame(height: height)
            .reportsPlot(report)
            .chartScrub(dates: hours.map(\.date), label: WeatherWords.temperatureSummary(hours),
                        startsAtFirst: true, onTap: onTap) { date in
                guard let hour = hours.first(where: { $0.date == date }) else { return nil }
                return ChartReading(date: date, title: BgDate.weekdayHour(date),
                                    values: [.init(text: WeatherWords.temperature(hour.temperatureC),
                                                   y: hour.temperatureC)])
            }
        }
    }
}
