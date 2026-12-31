import XCTest
@testable import Agrent

/// «Времето» (#551): the words and numbers the sheet shows, and that a test
/// run never asks Apple.
final class WeatherTests: XCTestCase {

    func testTheCompassIsBulgarianInEightPoints() {
        XCTAssertEqual(WeatherWords.compass(0), "С")
        XCTAssertEqual(WeatherWords.compass(44), "СИ")
        XCTAssertEqual(WeatherWords.compass(90), "И")
        XCTAssertEqual(WeatherWords.compass(225), "ЮЗ")
        XCTAssertEqual(WeatherWords.compass(337.6), "С", "past NNW is north again")
        XCTAssertEqual(WeatherWords.compass(-45), "СЗ")
        XCTAssertEqual(WeatherWords.compassSpoken(315), "северозапад")
    }

    func testNumbersAreBulgarianAndPressureIsNotGrouped() {
        XCTAssertEqual(WeatherWords.speed(4.25), "4,2 м/с")
        XCTAssertEqual(WeatherWords.pressure(1013.4), "1013 hPa", "no «1 013»")
        XCTAssertEqual(WeatherWords.temperature(-3.4), "-3°")
        XCTAssertEqual(WeatherWords.temperature(-0.4), "0°", "just under freezing is not «-0°»")
        XCTAssertEqual(WeatherWords.temperature(-0.0), "0°")
        XCTAssertEqual(WeatherWords.temperature(-0.6), "-1°", "positive control: a real frost keeps its sign")
        XCTAssertEqual(WeatherWords.temperature(2.5), "2°", "the formatter's rounding, half to even, is kept")
        XCTAssertEqual(WeatherWords.percent(0.72), "72 %")
    }

    /// The "cyclone dynamics" a point forecast can show: where the
    /// pressure is heading, and by how much over a day.
    func testTheTrendSaysWhatIsComing() {
        XCTAssertTrue(WeatherWords.trend(.falling)?.contains("циклон") == true)
        XCTAssertTrue(WeatherWords.trend(.rising)?.contains("антициклон") == true)
        XCTAssertNil(WeatherWords.trend(.unknown))

        let start = Date(timeIntervalSince1970: 0)
        let hours = (0..<30).map {
            WeatherReport.Hour(date: start.addingTimeInterval(Double($0) * 3600), temperatureC: 10,
                               windMS: 3, gustMS: nil, windFromDegrees: 200,
                               pressureHPa: 1016 - Double($0) * 0.4, precipitationChance: 0,
                               precipitationMM: 0)
        }
        let change = try? XCTUnwrap(WeatherWords.pressureChange(hours))
        XCTAssertEqual(change ?? 0, -9.6, accuracy: 0.001)
        XCTAssertEqual(WeatherWords.changeText(-9.6), "−10 hPa за 24 ч")
        XCTAssertTrue(WeatherWords.isSharpFall(-9.6))
        XCTAssertFalse(WeatherWords.isSharpFall(-2))
        XCTAssertNil(WeatherWords.pressureChange(Array(hours.prefix(10))), "a short forecast says nothing")
    }

    /// Apple's alert text is shown only when it is Bulgarian (owner,
    /// 2026-10-13: no English prose).
    func testAnEnglishAlertGetsABulgarianTitle() {
        XCTAssertEqual(WeatherWords.alertTitle("Силен вятър"), "Силен вятър")
        XCTAssertEqual(WeatherWords.alertTitle("Yellow wind warning"), "Предупреждение за времето")
    }

    /// The temperature chart's scale (#713): fitted to its hours like the
    /// pressure chart's, and the dashed 0° line, with 0° on the scale, only
    /// when the hours come within about 2° of 0°, from either side.
    func testTheFrostLineIsDrawnOnlyNearZero() {
        // A warm spell: fitted, no line, and 0° off the scale.
        XCTAssertFalse(WeatherWords.nearsFrost([8, 11, 14]))
        XCTAssertEqual(WeatherWords.temperatureDomain([8, 11, 14]), 6...16)
        XCTAssertFalse(WeatherWords.temperatureDomain([8, 11, 14]).contains(0))
        // A night down to 1°: the line, and 0° with the same room under it.
        XCTAssertTrue(WeatherWords.nearsFrost([1, 5, 9]))
        XCTAssertEqual(WeatherWords.temperatureDomain([1, 5, 9]), -2...11)
        // The margin's edge: 2° is near, 2,5° is not.
        XCTAssertTrue(WeatherWords.nearsFrost([2, 10]))
        XCTAssertEqual(WeatherWords.temperatureDomain([2, 10]), -2...12)
        XCTAssertFalse(WeatherWords.nearsFrost([2.5, 10]))
        XCTAssertEqual(WeatherWords.temperatureDomain([2.5, 10]), 0.5...12)
        // Under zero: crossing it, staying just under it, and a hard freeze
        // far from it, which keeps its own scale.
        XCTAssertTrue(WeatherWords.nearsFrost([-3, 5]))
        XCTAssertEqual(WeatherWords.temperatureDomain([-3, 5]), -5...7)
        XCTAssertTrue(WeatherWords.nearsFrost([-8, -1.5]))
        XCTAssertEqual(WeatherWords.temperatureDomain([-8, -1.5]), -10...2)
        XCTAssertFalse(WeatherWords.nearsFrost([-10, -5]))
        XCTAssertEqual(WeatherWords.temperatureDomain([-10, -5]), -12...(-3))
        XCTAssertFalse(WeatherWords.nearsFrost([]), "no hours, no line")
    }

    /// The chart's VoiceOver sentence, in the pressure chart's words: the
    /// first hour, the last, then the lowest, with a real minus.
    func testTheTemperatureChartIsSaidInOneSentence() {
        let frost = WeatherWords.temperatureSummary(Self.hours([12, 4, -2.4, 3]))
        XCTAssertEqual(frost, "Температура през следващите 4 часа: от 12° до 3°, най-ниско \u{2212}2°.")
        let nearZero = WeatherWords.temperatureSummary(Self.hours([-0.4, 6, 2]))
        XCTAssertEqual(nearZero, "Температура през следващите 3 часа: от 0° до 2°, най-ниско 0°.")
        // «най-ниско» has a hyphen of its own, so only a sign before a digit
        // counts; the frost sentence is the positive control.
        let sign = "[-\u{2212}][0-9]"
        XCTAssertNotNil(frost.range(of: sign, options: .regularExpression))
        XCTAssertNil(nearZero.range(of: sign, options: .regularExpression), "«−0°» just under freezing")
        XCTAssertEqual(WeatherWords.temperatureSummary([]), "Температура")
        // As long as the forecast is: days once there are three of them.
        XCTAssertTrue(WeatherWords.temperatureSummary(Self.hours(Array(repeating: 5, count: 48))).contains("следващите 48 часа"))
        XCTAssertTrue(WeatherWords.temperatureSummary(Self.hours(Array(repeating: 5, count: 240))).contains("следващите 10 дни"))

        // An exact half is said as «Сега» and «10 дни» show it, half to
        // even: a low of −0,5° is 0° in both places, not 0° there and −1°
        // here. 3,5° going up to 4° shows it is rounding, not cutting off.
        XCTAssertEqual(WeatherWords.temperatureSummary(Self.hours([2.5, -0.5, 3.5])),
                       "Температура през следващите 3 часа: от 2° до 4°, най-ниско 0°.")
        for half in [-2.5, -1.5, -0.5, 0.5, 1.5, 2.5] {
            // The sheet's formatter writes a hyphen; the sentence a real minus.
            let shown = WeatherWords.temperature(half).replacingOccurrences(of: "-", with: "\u{2212}")
            XCTAssertEqual(WeatherWords.temperatureSummary(Self.hours([half])),
                           "Температура през следващите 1 часа: от \(shown) до \(shown), най-ниско \(shown).",
                           "\(half)° is said as the sheet shows it")
        }
    }

    /// The chart's place on the sheet and its wiring, read from the source
    /// (#713), because nothing else would notice it gone or moved: the
    /// tests above call `WeatherWords` only, and A11yShots, which is not in
    /// CI, checks that the chart exists, not where it is. Temperature comes
    /// first, above wind and pressure: the owner's order (2026-12-03).
    func testTheTemperatureChartLeadsTheSheetsCharts() throws {
        let sheet = try source("Agrent/Weather/WeatherSheet.swift")
        XCTAssertTrue(sheet.contains("struct WeatherSheet: View"), "positive control: the sheet is read")
        let temperature = try XCTUnwrap(sheet.range(of: "temperatureChart(report.hours, past: report.past)"),
                                        "the sheet draws no temperature chart")
        let wind = try XCTUnwrap(sheet.range(of: "windChart(Array(report.hours"))
        let pressure = try XCTUnwrap(sheet.range(of: "pressureChart(Array(report.hours"))
        XCTAssertLessThan(temperature.lowerBound, wind.lowerBound,
                          "wind is above temperature again; the owner put temperature first")
        XCTAssertLessThan(wind.lowerBound, pressure.lowerBound, "pressure is above wind")

        // The chart's own body: from its declaration to the wind chart's.
        let start = try XCTUnwrap(sheet.range(of: "private func temperatureChart("))
        let end = try XCTUnwrap(sheet.range(of: "private func windChart(", range: start.upperBound..<sheet.endIndex))
        let chart = sheet[start.upperBound..<end.lowerBound]
        XCTAssertTrue(chart.contains("SectionTitle(\"Температура по часове\")"),
                      "positive control: this is the temperature chart's body")
        XCTAssertTrue(chart.contains("TemperatureChart(hours: hours, past: past)"),
                      "the sheet no longer draws the shared temperature chart")

        // The shared chart (`TemperatureChart`, 2026-12-03), which «Дом»
        // draws as well.
        let shared = try source("Agrent/Weather/TemperatureChart.swift")
        XCTAssertTrue(shared.contains("struct TemperatureChart: View"), "positive control: the chart is read")
        for wiring in ["WeatherWords.nearsFrost(values)", "WeatherWords.temperatureDomain(values)",
                       "label: WeatherWords.temperatureSummary(hours)"] {
            XCTAssertTrue(shared.contains(wiring), "the temperature chart no longer uses \(wiring)")
        }
    }

    /// «Дом»'s weather card shows the same hours (owner, 2026-12-03),
    /// through the same chart, under «Сега» and above the days.
    func testHomeShowsTheTemperatureCurve() throws {
        let card = try source("Agrent/Dashboard/DashboardGlance.swift")
        let start = try XCTUnwrap(card.range(of: "struct WeatherCard: View"), "positive control: the card is read")
        let end = try XCTUnwrap(card.range(of: "struct CropPriceTiles: View", range: start.upperBound..<card.endIndex))
        let body = card[start.upperBound..<end.lowerBound]
        let now = try XCTUnwrap(body.range(of: ".accessibilityLabel(nowSpoken)"))
        let curve = try XCTUnwrap(body.range(of: "TemperatureChart(hours: report.hours, past: report.past"),
                                  "«Дом»'s weather card draws no temperature curve")
        let days = try XCTUnwrap(body.range(of: "ForEach(report.days)"))
        XCTAssertLessThan(now.lowerBound, curve.lowerBound, "the curve is above «Сега»")
        XCTAssertLessThan(curve.lowerBound, days.lowerBound, "the curve is below the days")
        // Every day, scrolled sideways (owner, 2026-12-06, #733), not seven
        // squeezed into the width.
        let scroll = try XCTUnwrap(body.range(of: "ScrollView(.horizontal"), "the days do not scroll")
        XCTAssertLessThan(scroll.lowerBound, days.lowerBound)
        XCTAssertFalse(body.contains("report.days.prefix("), "every day the forecast has")
    }

    /// Under the curve nothing opens (#733): the card on «Дом» takes no
    /// tap of its own, and the data sources link answers only on its words.
    func testNothingUnderTheCurveOpensAPage() throws {
        let dashboard = try source("Agrent/Dashboard/DashboardView.swift")
        let start = try XCTUnwrap(dashboard.range(of: "private var weatherSection: some View {"),
                                  "positive control: the weather block is read")
        let end = try XCTUnwrap(dashboard.range(of: "private var priceSection", range: start.upperBound..<dashboard.endIndex))
        let block = dashboard[start.upperBound..<end.lowerBound]
        XCTAssertTrue(block.contains("WeatherCard(report: report"), "positive control: the card")
        XCTAssertFalse(block.contains(".opens(openWeather"), "the card takes a tap of its own again")
        let attribution = try source("Agrent/Weather/WeatherAttribution.swift")
        let link = try XCTUnwrap(attribution.range(of: "Link(\"Източници на данните\""), "positive control: the link")
        XCTAssertTrue(attribution[link.upperBound...].prefix(600).contains(".buttonStyle(.borderless)"),
                      "a lone link in a List row answers a tap anywhere in the row")
    }

    /// WeatherKit's units are its own to choose; an hour is always °C, m/s,
    /// degrees and hPa, whatever came in (#713).
    func testAnHourIsMappedIntoTheAppsUnits() throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let hour = AppleWeatherSource.hour(
            date: date, temperature: Measurement(value: 28.4, unit: .fahrenheit),
            wind: Measurement(value: 36, unit: .kilometersPerHour),
            gust: Measurement(value: 54, unit: .kilometersPerHour),
            windFrom: Measurement(value: .pi, unit: .radians),
            pressure: Measurement(value: 29.92, unit: .inchesOfMercury), precipitationChance: 0.4,
            precipitation: Measurement(value: 0.12, unit: .centimeters))
        XCTAssertEqual(hour.date, date)
        XCTAssertEqual(hour.temperatureC, -2, accuracy: 0.001, "28,4 °F is a frost, not a mild 28°")
        XCTAssertEqual(hour.windMS, 10, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(hour.gustMS), 15, accuracy: 0.001)
        XCTAssertEqual(hour.windFromDegrees, 180, accuracy: 0.001)
        XCTAssertEqual(hour.pressureHPa, 1013.2, accuracy: 0.1)
        XCTAssertEqual(hour.precipitationChance, 0.4)
        XCTAssertEqual(hour.precipitationMM, 1.2, accuracy: 0.001, "0,12 cm is 1,2 mm")

        let calm = AppleWeatherSource.hour(
            date: date, temperature: Measurement(value: 7, unit: .celsius),
            wind: Measurement(value: 2, unit: .metersPerSecond), gust: nil,
            windFrom: Measurement(value: 90, unit: .degrees),
            pressure: Measurement(value: 1020, unit: .hectopascals), precipitationChance: 0,
            precipitation: Measurement(value: 0, unit: .millimeters))
        XCTAssertEqual(calm.temperatureC, 7, accuracy: 0.001, "°C stays °C")
        XCTAssertNil(calm.gustMS, "no gust is not a gust of 0")
    }

    /// The seam's fixture under A11yShots, Apple's service otherwise; and
    /// the fixture is a low coming in, so the screenshot shows what the
    /// sheet is for.
    func testTheFixtureIsALowComingIn() async throws {
        let report = try await FixtureWeatherSource().report(latitude: 43.4, longitude: 24.6)
        XCTAssertEqual(report.now.pressureTrend, .falling)
        XCTAssertEqual(report.hours.count, 240)
        XCTAssertEqual(report.days.count, 10)
        XCTAssertTrue(WeatherWords.isSharpFall(try XCTUnwrap(WeatherWords.pressureChange(report.hours))))
        XCTAssertEqual(report.now.sky, Sky(kind: .rain, isNight: false))
        XCTAssertTrue(WeatherSources.current is AppleWeatherSource, "a unit test run is not under the seam")
    }

    /// The fixture's frost night (#713): the chart draws its 0° line, starts
    /// where «Сега» is, and «10 дни» agrees with every hour it shows, so
    /// no screenshot has −2° on the chart beside a 4° low in the list. The
    /// days are checked against the hours, not against fixed numbers: which
    /// day the night falls on depends on the hour the run starts.
    func testTheFixturesFrostNightAgreesWithItsDays() async throws {
        let report = try await FixtureWeatherSource().report(latitude: 43.4, longitude: 24.6)
        let temperatures = report.hours.map(\.temperatureC)
        let coldest = try XCTUnwrap(temperatures.min())
        XCTAssertLessThan(coldest, 0, "no frost for the chart's 0° line")
        XCTAssertTrue(WeatherWords.nearsFrost(temperatures))
        XCTAssertEqual(try XCTUnwrap(temperatures.first), report.now.temperatureC, accuracy: 0.01,
                       "the chart starts where «Сега» is")

        var reached = 0
        for day in report.days {
            let same = report.hours.filter { Calendar.current.isDate($0.date, inSameDayAs: day.date) }
            if !same.isEmpty { reached += 1 }
            for hour in same {
                XCTAssertGreaterThanOrEqual(hour.temperatureC, day.lowC, "an hour under its day's low")
                XCTAssertLessThanOrEqual(hour.temperatureC, day.highC, "an hour over its day's high")
            }
        }
        XCTAssertGreaterThanOrEqual(reached, 2, "positive control: the hours span at least two days")
        XCTAssertTrue(report.days.contains { $0.lowC == coldest }, "«10 дни» does not show the frost night")
    }

    private func source(_ path: String) throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(path), encoding: .utf8)
    }

    private static func hours(_ temperatures: [Double]) -> [WeatherReport.Hour] {
        let start = Date(timeIntervalSince1970: 0)
        return temperatures.enumerated().map { index, temperature in
            WeatherReport.Hour(date: start.addingTimeInterval(Double(index) * 3600), temperatureC: temperature,
                               windMS: 3, gustMS: nil, windFromDegrees: 200, pressureHPa: 1016,
                               precipitationChance: 0, precipitationMM: 0)
        }
    }
}
