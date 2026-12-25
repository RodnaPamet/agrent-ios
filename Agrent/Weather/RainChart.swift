import Charts
import SwiftUI

/// 48 hours of rain, a bar an hour, in millimetres (owner, 2026-12-25: «there
/// is no way to see rain by hour»). The hour's chance came with the forecast
/// all along and was drawn nowhere; now a held finger reads both.
///
/// One chart for «Дом» and the weather sheet, as `TemperatureChart` is, and
/// always right under it: the same 48 hours, so an hour can be read down both.
///
/// Two dry days draw no chart. Forty-eight empty hours look like a chart that
/// did not load, so they are said in words instead.
struct RainChart: View {
    let hours: [WeatherReport.Hour]
    var height: CGFloat = 120
    /// What a short tap does: «Дом» opens the weather sheet.
    var onTap: (() -> Void)? = nil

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
        Chart(hours) { hour in
            BarMark(x: .value("Дата", hour.date, unit: .hour), y: .value("мм", hour.precipitationMM))
                .foregroundStyle(Palette.Gold.fill)
        }
        .chartYScale(domain: WeatherWords.rainDomain(hours))
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 12)) { value in
                AxisGridLine()
                if let date = value.as(Date.self) {
                    AxisValueLabel {
                        Text(BgDate.hourMark(date)).font(.caption2).axisLabelScaling()
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                if let number = value.as(Double.self) {
                    AxisValueLabel {
                        Text(Num.text(number)).font(.caption2).axisLabelScaling()
                    }
                }
            }
        }
        .frame(height: height)
        .chartScrub(dates: hours.map(\.date), label: WeatherWords.rainSummary(hours), onTap: onTap) { date in
            guard let hour = hours.first(where: { $0.date == date }) else { return nil }
            return ChartReading(date: date, title: BgDate.weekdayHour(date), values: [
                .init(text: WeatherWords.rain(hour.precipitationMM), y: hour.precipitationMM),
                .init(text: "Вероятност \(WeatherWords.percent(hour.precipitationChance))"),
            ])
        }
    }
}
