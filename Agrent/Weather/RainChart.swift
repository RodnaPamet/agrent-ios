import Charts
import SwiftUI

/// The rain by the hour, a bar an hour, in millimetres (owner, 2026-12-25:
/// «there is no way to see rain by hour»), ten days of it, slid sideways. A
/// held finger reads the hour's amount and its chance.
///
/// On the weather page only since 2026-12-26 (owner: «move the rainfall
/// section from the home to the weather page»), right under the temperature
/// and to the same scale, so an hour can be read down both.
///
/// Ten dry days draw no chart: empty hours look like a chart that did not
/// load, so they are said in words instead.
struct RainChart: View {
    let hours: [WeatherReport.Hour]
    var height: CGFloat = 130

    var body: some View {
        if WeatherWords.isWet(hours) {
            chart
        } else {
            Text(WeatherWords.rainSummary(hours))
                .font(.footnote)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var chart: some View {
        let scale = ChartScale(domain: WeatherWords.rainDomain(hours), most: 4)
        return SlidingChart(width: CGFloat(hours.count) * TemperatureChart.hourWidth, scale: scale) { report in
            Chart(hours) { hour in
                BarMark(x: .value("Дата", hour.date, unit: .hour), y: .value("мм", hour.precipitationMM))
                    .foregroundStyle(Palette.Gold.fill)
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
            .chartScrub(dates: hours.map(\.date), label: WeatherWords.rainSummary(hours), startsAtFirst: true) { date in
                guard let hour = hours.first(where: { $0.date == date }) else { return nil }
                return ChartReading(date: date, title: BgDate.weekdayHour(date), values: [
                    .init(text: WeatherWords.rain(hour.precipitationMM), y: hour.precipitationMM),
                    .init(text: "Вероятност \(WeatherWords.percent(hour.precipitationChance))"),
                ])
            }
        }
    }
}
