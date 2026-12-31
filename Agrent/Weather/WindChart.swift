import Charts
import SwiftUI

/// The wind and its gusts over the next 48 hours, in m/s: the weather page's
/// chart, and a block of «Дом» for whoever adds it (owner, 2026-12-26), with the
/// week that was to its left (owner, 2026-12-31). A held finger reads the hour.
struct WindChart: View {
    /// Two days: past them the hourly wind is a guess.
    static let hours = 48

    /// Two days are a phone's width, and one that is wider widens them.
    static let hourWidth: CGFloat = 7

    let hours: [WeatherReport.Hour]
    var past: [WeatherReport.Hour] = []
    var height: CGFloat = 160

    var body: some View {
        let scale = ChartScale(domain: Self.domain(past + hours), most: 4)
        VStack(alignment: .leading, spacing: 8) {
            SlidingChart(units: Double(hours.count), pastUnits: past.units(until: hours.first?.date),
                         unitWidth: Self.hourWidth, scale: scale) { report in
                curves(hours, upTo: nil, scale: scale, label: Self.summary(hours)).reportsPlot(report)
            } past: {
                curves(past + hours.prefix(1), upTo: hours.first?.date, scale: scale,
                       label: WeatherWords.pastSummary("Вятър", past.map(\.windMS), WeatherWords.speed))
            }
            legend
        }
    }

    private func curves(_ hours: [WeatherReport.Hour], upTo end: Date?, scale: ChartScale, label: String) -> some View {
        Chart {
            ForEach(hours) { hour in
                LineMark(x: .value("Дата", hour.date), y: .value("м/с", hour.windMS),
                         series: .value("Вид", "Вятър"))
                    .foregroundStyle(Palette.ChartSeries.colors[0])
                    .interpolationMethod(.monotone)
                if let gust = hour.gustMS {
                    LineMark(x: .value("Дата", hour.date), y: .value("м/с", gust),
                             series: .value("Вид", "Пориви"))
                        .foregroundStyle(Palette.ChartSeries.colors[1])
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        .interpolationMethod(.monotone)
                }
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
        .chartScrub(dates: hours.map(\.date), label: label, startsAtFirst: end == nil) { date in
            guard let hour = hours.first(where: { $0.date == date }) else { return nil }
            return ChartReading(date: date, title: WeatherWords.hour(date, past: end != nil), values: [
                .init(text: "Вятър \(WeatherWords.speed(hour.windMS))", y: hour.windMS,
                      color: Palette.ChartSeries.colors[0]),
                hour.gustMS.map { .init(text: "Пориви \(WeatherWords.speed($0))", y: $0,
                                        color: Palette.ChartSeries.colors[1]) },
            ].compactMap { $0 })
        }
    }

    /// Drawn here and not by the chart, which would slide it away.
    private var legend: some View {
        HStack(spacing: 14) {
            ForEach(Array(["Вятър", "Пориви"].enumerated()), id: \.offset) { index, name in
                HStack(spacing: 5) {
                    Circle().fill(Palette.ChartSeries.colors[index]).frame(width: 7, height: 7)
                    Text(name)
                }
            }
        }
        .font(.caption)
        .foregroundStyle(Palette.secondaryText)
        .accessibilityHidden(true)
    }

    /// From calm to a little over the strongest gust.
    static func domain(_ hours: [WeatherReport.Hour]) -> ClosedRange<Double> {
        0...max((hours.map { max($0.windMS, $0.gustMS ?? 0) }.max() ?? 0) * 1.05, 1)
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
