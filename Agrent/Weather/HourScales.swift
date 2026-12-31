import Charts
import SwiftUI

/// What the hourly charts share: the time they span, and a line at each figure
/// `SlidingChart` writes at the side. The hours below are each chart's own
/// `.chartXAxis`, where CI can see that they are written in Bulgarian.
extension View {
    func hourScales(_ hours: [WeatherReport.Hour], upTo end: Date?, scale: ChartScale) -> some View {
        chartYScale(domain: scale.domain)
            .chartXScale(domain: WeatherWords.hourSpan(hours, upTo: end))
            .chartYAxis {
                AxisMarks(values: scale.ticks) { _ in AxisGridLine() }
            }
    }
}
