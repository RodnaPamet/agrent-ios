import Charts
import SwiftUI

/// The marks of the hourly charts, one way for all of them: every sixth hour
/// below, and a line at each figure `SlidingChart` writes at the side.
extension View {
    func hourAxes(_ hours: [WeatherReport.Hour], upTo end: Date?, scale: ChartScale, past: Bool) -> some View {
        chartYScale(domain: scale.domain)
            .chartXScale(domain: WeatherWords.hourSpan(hours, upTo: end))
            .chartXAxis {
                AxisMarks(values: WeatherWords.axisHours(hours)) { value in
                    AxisGridLine()
                    if let date = value.as(Date.self) {
                        AxisValueLabel {
                            Text(WeatherWords.mark(date, past: past)).font(.caption2).axisLabelScaling()
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(values: scale.ticks) { _ in AxisGridLine() }
            }
    }
}
