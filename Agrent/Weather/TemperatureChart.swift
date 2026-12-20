import Charts
import SwiftUI

/// 48 hours of temperature: the weather sheet's first chart (#713), and
/// «Начало»'s weather card's (owner, 2026-12-03). One chart for both, so the
/// home screen cannot draw the same hours differently from the sheet.
///
/// One line in the accent; no feels-like line (owner's defaults,
/// 2026-12-03, #713). The dashed 0° line, the parcel «Риск» chart's frost
/// line, is drawn only when the hours come near 0° (`WeatherWords.nearsFrost`),
/// and FIRST, so the temperature line crosses over it rather than under it.
struct TemperatureChart: View {
    let hours: [WeatherReport.Hour]
    var height: CGFloat = 160
    /// What a short tap does: «Начало» opens the weather sheet.
    var onTap: (() -> Void)? = nil

    var body: some View {
        let values = hours.map(\.temperatureC)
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
        // Fitted, as the pressure chart is; 0° is in the scale only when its
        // line is drawn.
        .chartYScale(domain: WeatherWords.temperatureDomain(values))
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
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                if let number = value.as(Double.self) {
                    AxisValueLabel {
                        // A tick at zero can come as −0.0, which formats «-0»;
                        // here that tick is the frost line, so it reads 0.
                        Text(Num.text(number == 0 ? 0 : number)).font(.caption2).axisLabelScaling()
                    }
                }
            }
        }
        .frame(height: height)
        .chartScrub(dates: hours.map(\.date), label: WeatherWords.temperatureSummary(hours), onTap: onTap) { date in
            guard let hour = hours.first(where: { $0.date == date }) else { return nil }
            return ChartReading(date: date, title: BgDate.weekdayHour(date),
                                values: [.init(text: WeatherWords.temperature(hour.temperatureC),
                                               y: hour.temperatureC)])
        }
    }
}
