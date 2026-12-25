import XCTest
@testable import Agrent

/// Rain by the hour (owner, 2026-12-25): what the chart says, how it is
/// scaled, and that both screens draw it under the temperature.
final class RainChartTests: XCTestCase {
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func hours(_ millimetres: [Double], chance: Double = 0) -> [WeatherReport.Hour] {
        millimetres.enumerated().map { index, mm in
            WeatherReport.Hour(date: Self.start.addingTimeInterval(Double(index) * 3600), temperatureC: 5,
                               windMS: 3, gustMS: nil, windFromDegrees: 200, pressureHPa: 1016,
                               precipitationChance: chance, precipitationMM: mm)
        }
    }

    func testTheRainIsSaidWithItsTotalAndItsWettestHour() {
        let when = BgDate.weekdayHour(Self.start.addingTimeInterval(2 * 3600))
        XCTAssertEqual(WeatherWords.rainSummary(hours([0, 0.5, 1.2, 0.8])),
                       "Валежи през следващите 48 часа: общо 2,5 мм, най-много 1,2 мм в \(when).")
    }

    /// No rain is said, and the chance of some with it: a forecast can give
    /// an hour a chance and no amount.
    func testTwoDryDaysAreSaidInWords() {
        XCTAssertFalse(WeatherWords.isWet(hours([0, 0.04])))
        XCTAssertTrue(WeatherWords.isWet(hours([0, 0.05])), "positive control")
        XCTAssertFalse(WeatherWords.isWet([]))
        XCTAssertEqual(WeatherWords.rainSummary(hours([0, 0])), "Без очаквани валежи през следващите 48 часа.")
        XCTAssertEqual(WeatherWords.rainSummary(hours([0, 0], chance: 0.4)),
                       "Без очаквани валежи през следващите 48 часа, вероятност до 40 %.")
        XCTAssertEqual(WeatherWords.rainSummary(hours([0, 0], chance: 0.05)),
                       "Без очаквани валежи през следващите 48 часа.")
    }

    func testADrizzleDoesNotFillTheChart() {
        XCTAssertEqual(WeatherWords.rainDomain(hours([0, 0.1])), 0...1)
        XCTAssertEqual(WeatherWords.rainDomain(hours([0, 6.5])), 0...6.5)
        XCTAssertEqual(WeatherWords.rainDomain([]), 0...1)
    }

    func testBothScreensDrawItUnderTheTemperature() throws {
        for (path, temperature, rain) in [
            ("Agrent/Weather/WeatherSheet.swift", "temperatureChart(report.hours)", "rainChart(report.hours)"),
            ("Agrent/Dashboard/DashboardGlance.swift", "TemperatureChart(hours: report.hours", "RainChart(hours: report.hours"),
        ] {
            let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(path), encoding: .utf8)
            let above = try XCTUnwrap(source.range(of: temperature), "positive control: \(path) draws the temperature")
            let below = try XCTUnwrap(source.range(of: rain), "\(path) draws no rain by the hour")
            XCTAssertLessThan(above.lowerBound, below.lowerBound, path)
        }
    }

    func testTheFixtureHasRainToDraw() async throws {
        let report = try await FixtureWeatherSource().report(latitude: 43.4, longitude: 24.6)
        XCTAssertTrue(WeatherWords.isWet(report.hours))
    }
}
