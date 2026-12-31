import Charts
import SwiftUI

/// The rain by the hour, a bar an hour, in millimetres (owner, 2026-12-25:
/// «there is no way to see rain by hour»), ten days of it, slid sideways, with
/// the week that was to its left (owner, 2026-12-31). A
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
    var past: [WeatherReport.Hour] = []
    var height: CGFloat = 130

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !WeatherWords.isWet(hours) {
                Text(WeatherWords.rainSummary(hours))
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Dry days ahead and rain behind them: said, and there to slide to.
            if WeatherWords.isWet(past + hours) { chart }
        }
    }

    private var chart: some View {
        let scale = ChartScale(domain: WeatherWords.rainDomain(past + hours), most: 4)
        return SlidingChart(units: Double(hours.count), pastUnits: past.units(until: hours.first?.date),
                            unitWidth: TemperatureChart.hourWidth, scale: scale) { report in
            bars(hours, upTo: nil, scale: scale, label: WeatherWords.rainSummary(hours)).reportsPlot(report)
        } past: {
            bars(past, upTo: hours.first?.date, scale: scale, label: WeatherWords.pastRain(past))
        }
    }

    private func bars(_ hours: [WeatherReport.Hour], upTo end: Date?, scale: ChartScale, label: String) -> some View {
        Chart(hours) { hour in
            BarMark(x: .value("Дата", hour.date, unit: .hour), y: .value("мм", hour.precipitationMM))
                .foregroundStyle(Palette.Gold.fill)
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
            let fell = ChartReading.Value(text: WeatherWords.rain(hour.precipitationMM), y: hour.precipitationMM)
            // What has passed has no chance any more.
            let chance = ChartReading.Value(text: "Вероятност \(WeatherWords.percent(hour.precipitationChance))")
            return ChartReading(date: date, title: WeatherWords.hour(date, past: end != nil), values: end == nil ? [fell, chance] : [fell])
        }
    }
}
