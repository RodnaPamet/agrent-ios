import Charts
import SwiftUI

/// The rain by the day: 30 days measured, 7 ahead lighter, and the 30-day
/// total (#671). A block of its own on «Дом» until 2026-12-26, when the owner
/// moved the rainfall to the weather page; it slides sideways, and opens at
/// its right end, on the last days and the forecast.
struct RainfallChart: View {
    let rainfall: Rainfall

    /// Two weeks and more on a phone, the week ahead among them.
    static let dayWidth: CGFloat = 18

    var body: some View {
        let scale = ChartScale(domain: 0...max(rainfall.days.map(\.millimetres).max() ?? 0, 1), most: 4)
        VStack(alignment: .leading, spacing: 8) {
            Text(RainfallWords.total(rainfall))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
            SlidingChart(units: Double(rainfall.days.count), unitWidth: Self.dayWidth, scale: scale,
                         restsAtEnd: true) { report in
                Chart(rainfall.days) { day in
                    BarMark(x: .value("Ден", day.date, unit: .day), y: .value("мм", day.millimetres))
                        .foregroundStyle(day.isForecast ? Palette.accent.opacity(0.45) : Palette.accent)
                }
                .chartYScale(domain: scale.domain)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: 4)) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let date = value.as(Date.self) {
                                Text(BgDate.dayMonthShort(date)).font(.caption2).axisLabelScaling()
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(values: scale.ticks) { _ in AxisGridLine() }
                }
                .frame(height: 140)
                .reportsPlot(report)
                .chartScrub(dates: rainfall.days.map(\.date), label: RainfallWords.spoken(rainfall)) { date in
                    guard let day = rainfall.days.first(where: { $0.date == date }) else { return nil }
                    return ChartReading(date: date, title: BgDate.dayMonth(date), values: [
                        .init(text: day.isForecast
                              ? "\(DashboardWords.millimetres(day.millimetres)), \(RainfallWords.ahead)"
                              : DashboardWords.millimetres(day.millimetres)),
                    ])
                }
            }
            Text(RainfallWords.source)
                .font(.caption2)
                .foregroundStyle(Palette.secondaryText)
        }
    }
}

enum RainfallWords {
    static let source = "Open-Meteo"
    static let ahead = "прогноза"
    static let failed = "Валежите по дни не могат да се заредят в момента."

    /// «42 мм за 30 дни».
    static func total(_ rainfall: Rainfall) -> String {
        "\(DashboardWords.millimetres(rainfall.measuredTotal)) за 30 дни"
    }

    static func spoken(_ rainfall: Rainfall) -> String {
        let ahead = rainfall.days.filter(\.isForecast).reduce(0) { $0 + $1.millimetres }
        return "Валежи за последните 30 дни \(DashboardWords.millimetres(rainfall.measuredTotal)). "
            + "Прогноза за следващите 7 дни \(DashboardWords.millimetres(ahead))."
    }
}
