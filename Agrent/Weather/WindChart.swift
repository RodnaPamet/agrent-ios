import Charts
import SwiftUI

/// The wind and its gusts over the next 48 hours, in m/s: the weather page's
/// chart, and a block of «Дом» for whoever adds it (owner, 2026-12-26). A held
/// finger reads the hour.
struct WindChart: View {
    /// Two days: past them the hourly wind is a guess.
    static let hours = 48

    let hours: [WeatherReport.Hour]
    var height: CGFloat = 180

    var body: some View {
        Chart {
            ForEach(hours) { hour in
                LineMark(x: .value("Дата", hour.date), y: .value("м/с", hour.windMS),
                         series: .value("Вид", "Вятър"))
                    .foregroundStyle(by: .value("Вид", "Вятър"))
                    .interpolationMethod(.monotone)
                if let gust = hour.gustMS {
                    LineMark(x: .value("Дата", hour.date), y: .value("м/с", gust),
                             series: .value("Вид", "Пориви"))
                        .foregroundStyle(by: .value("Вид", "Пориви"))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        .interpolationMethod(.monotone)
                }
            }
        }
        .chartForegroundStyleScale(["Вятър": Palette.ChartSeries.colors[0], "Пориви": Palette.ChartSeries.colors[1]])
        .chartXAxis { WeatherAxis.halfDays }
        .chartYAxis { WeatherAxis.numbers }
        .frame(height: height)
        .chartScrub(dates: hours.map(\.date), label: Self.summary(hours), startsAtFirst: true) { date in
            guard let hour = hours.first(where: { $0.date == date }) else { return nil }
            return ChartReading(date: date, title: BgDate.weekdayHour(date), values: [
                .init(text: "Вятър \(WeatherWords.speed(hour.windMS))", y: hour.windMS,
                      color: Palette.ChartSeries.colors[0]),
                hour.gustMS.map { .init(text: "Пориви \(WeatherWords.speed($0))", y: $0,
                                        color: Palette.ChartSeries.colors[1]) },
            ].compactMap { $0 })
        }
    }

    /// «Вятър през следващите 48 часа: от 3 до 10,2 м/с, пориви до 18 м/с».
    static func summary(_ hours: [WeatherReport.Hour]) -> String {
        let winds = hours.map(\.windMS)
        let gust = hours.compactMap(\.gustMS).max()
        return A11y.sentence([
            "Вятър през следващите 48 часа: от \(WeatherWords.speed(winds.min() ?? 0)) до \(WeatherWords.speed(winds.max() ?? 0))",
            gust.map { "пориви до \(WeatherWords.speed($0))" },
        ])
    }
}

/// The axes the 48-hour charts share.
@MainActor
enum WeatherAxis {
    static var halfDays: some AxisContent {
        AxisMarks(values: .stride(by: .hour, count: 12)) { value in
            AxisGridLine()
            if let date = value.as(Date.self) {
                AxisValueLabel {
                    Text(BgDate.hourMark(date)).font(.caption2).axisLabelScaling()
                }
            }
        }
    }

    static var numbers: some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 4)) { value in
            AxisGridLine()
            if let number = value.as(Double.self) {
                AxisValueLabel {
                    // A tick at zero can come as −0.0 (the first step above a
                    // negative start), which formats «-0». On the temperature
                    // chart that tick is the frost line, so it reads plain 0.
                    Text(Num.text(number == 0 ? 0 : number)).font(.caption2).axisLabelScaling()
                }
            }
        }
    }
}
