import SwiftUI
import XCTest
@testable import Agrent

/// The weather's place, its sliding charts and its sky (owner, 2026-12-26).
@MainActor
final class WeatherPageTests: XCTestCase {

    // MARK: - The places in the dropdown

    private func blocks() throws -> [Location] {
        let json = #"""
        [{"id":"a","name":"Горен","status":"ACTIVE","boundsJson":[24.0,43.0,24.2,43.2]},
         {"id":"b","name":"Долен","status":"ACTIVE","boundsJson":[24.4,43.4,24.6,43.6]},
         {"id":"c","name":"Среден","status":"ACTIVE","boundsJson":[25.0,42.0,25.2,42.2]},
         {"id":"d","name":"Без очертания","status":"ACTIVE"}]
        """#
        return try JSONDecoder().decode([Location].self, from: Data(json.utf8))
    }

    private func report(_ districts: String) throws -> FieldsByDistrict {
        try JSONDecoder().decode(FieldsByDistrict.self, from: Data("{\"year\":2027,\"districts\":[\(districts)]}".utf8))
    }

    private func district(_ ekatte: String?, _ name: String?, _ locations: [String]) -> String {
        func text(_ value: String?) -> String { value.map { "\"\($0)\"" } ?? "null" }
        let fields = locations.enumerated().map {
            "{\"id\":\"f\($0.offset)\",\"locationId\":\"\($0.element)\",\"name\":\"Поле\",\"crops\":[]}"
        }
        return "{\"ekatte\":\(text(ekatte)),\"name\":\(text(name)),\"areaHa\":1,\"fields\":[\(fields.joined(separator: ","))]}"
    }

    func testTheLandsComeFirstThenTheBlocksInNone() throws {
        let read = try report([district("00000", "Синтетично (00000)", ["a", "b"]), district("99999", nil, ["b"]),
                               district(nil, nil, ["c"])].joined(separator: ","))
        let places = WeatherPlace.named(read, blocks: try blocks())
        // The number goes from a name and stays where it is all there is.
        XCTAssertEqual(places.map(\.title), ["Синтетично", "Землище 99999", "Среден"])
        XCTAssertEqual(places.map(\.id), ["district:00000", "district:99999", "block:c"])
        // The centre of the blocks with fields in it.
        XCTAssertEqual(places[0].point.latitude, 43.3, accuracy: 1e-9)
        XCTAssertEqual(places[0].point.longitude, 24.3, accuracy: 1e-9)
        XCTAssertEqual(places[1].point.latitude, 43.5, accuracy: 1e-9)
        XCTAssertFalse(places.contains { $0.point.isPhone })
    }

    /// A role the report is withheld from still has its blocks to pick, and a
    /// block with no outline has no place to forecast for.
    func testWithoutTheReportTheBlocksAreOffered() throws {
        XCTAssertEqual(WeatherPlace.named(nil, blocks: try blocks()).map(\.title), ["Горен", "Долен", "Среден"])
        XCTAssertEqual(WeatherPlace.named(nil, blocks: []), [])
        let nowhere = try report(district("00000", "Синтетично (00000)", ["gone"]))
        XCTAssertEqual(WeatherPlace.named(nowhere, blocks: []), [])
    }

    func testOnlyTheNumberAtTheEndIsCut() {
        XCTAssertEqual(WeatherPlace.shortTitle("Синтетично (00000)"), "Синтетично")
        XCTAssertEqual(WeatherPlace.shortTitle("Горна (Долна)"), "Горна (Долна)")
        XCTAssertEqual(WeatherPlace.shortTitle("(00000)"), "(00000)")
    }

    func testTheDropdownNamesWhatIsChosen() throws {
        let places = WeatherPlace.named(nil, blocks: try blocks())
        func title(_ chosen: String?) -> String {
            WeatherPlacePicker.Choices(here: "Около вас", places: places, chosen: chosen) { _ in }.title
        }
        XCTAssertEqual(title(nil), "Около вас")
        XCTAssertEqual(title("block:b"), "Долен")
        XCTAssertEqual(title("block:gone"), "Около вас")
    }

    /// Kept for each farm, since a землище is one farm's, and gone with the
    /// person.
    func testTheChoiceIsRememberedByFarmUntilSignOut() throws {
        let suite = "weather-place-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let prefs = DashboardPreferences(defaults: defaults)
        XCTAssertNil(prefs.weatherPlace(farm: "one"))
        prefs.setWeatherPlace("district:00000", farm: "one")
        prefs.setWeatherPlace("block:b", farm: "two")
        XCTAssertEqual(DashboardPreferences(defaults: defaults).weatherPlace(farm: "one"), "district:00000")
        XCTAssertEqual(prefs.weatherPlace(farm: "two"), "block:b")
        prefs.setWeatherPlace(nil, farm: "one")
        XCTAssertNil(prefs.weatherPlace(farm: "one"))
        XCTAssertEqual(prefs.weatherPlace(farm: "two"), "block:b")
        prefs.reset()
        XCTAssertNil(prefs.weatherPlace(farm: "two"))
        prefs.setWeatherPlace("block:b", farm: nil)
        XCTAssertNil(prefs.weatherPlace(farm: nil))
    }

    // MARK: - Reading again

    func testHomeIsReadAgainAfterTenMinutesAway() {
        let then = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertFalse(DashboardStore.isStale(then, now: then.addingTimeInterval(9 * 60)))
        XCTAssertTrue(DashboardStore.isStale(then, now: then.addingTimeInterval(11 * 60)))
        XCTAssertFalse(DashboardStore.isStale(nil, now: then), "the first load is the screen's own")
    }

    // MARK: - The sliding charts

    func testTheScaleHasRoundLinesInsideItsBounds() {
        XCTAssertEqual(ChartScale(domain: -4...14).ticks, [0, 5, 10])
        XCTAssertEqual(ChartScale(domain: 0...6.5, most: 4).ticks, [0, 2, 4, 6])
        // 5 would leave the one line at 40.
        XCTAssertEqual(ChartScale(domain: 35.7...44.1, most: 4).ticks, [36, 38, 40, 42, 44])
        XCTAssertEqual(ChartScale(domain: 0...1, most: 4).ticks, [0, 0.5, 1])
        XCTAssertEqual(ChartScale(domain: 0...42, most: 4).ticks, [0, 20, 40])
        XCTAssertEqual(ChartScale(domain: 3...3).ticks, [3])
        for (low, high) in [(-31.5, -12.2), (0.1, 0.9), (-2, 2), (6, 16), (0, 137)] {
            let scale = ChartScale(domain: low...high)
            XCTAssertTrue((2...6).contains(scale.ticks.count), "\(low)…\(high): \(scale.ticks)")
            XCTAssertTrue(scale.ticks.allSatisfy(scale.domain.contains), "\(scale.ticks)")
            XCTAssertFalse(scale.ticks.contains { $0 == 0 && $0.sign == .minus }, "a −0 prints «-0»")
        }
        let scale = ChartScale(domain: 0...10)
        XCTAssertEqual(scale.fromTop(10), 0)
        XCTAssertEqual(scale.fromTop(0), 1)
        XCTAssertEqual(scale.fromTop(7.5), 0.25)
    }

    /// Ten days at 3x, on every phone: a layer wider than 8192 pixels is not
    /// drawn at all.
    func testTheWideChartFitsInALayer() {
        XCTAssertLessThan(Double(AppleWeatherSource.forecastHours) * Double(TemperatureChart.hourWidth) * 3, 8192)
        XCTAssertLessThan(Double(AppleWeatherSource.pastHours) * Double(TemperatureChart.hourWidth) * 3, 8192, "the week that was, a chart of its own")
        XCTAssertLessThan(Double(RainfallAPI.measuredDays + RainfallAPI.forecastDays + 1)
                          * Double(RainfallChart.dayWidth) * 3, 8192)
        // And wider than a phone, or there is nothing to slide.
        XCTAssertGreaterThan(CGFloat(AppleWeatherSource.forecastHours) * TemperatureChart.hourWidth, 1000)
    }

    /// Every sixth hour is marked, so a day's own start is one of them.
    func testMidnightIsMarkedAndSaysTheDay() async throws {
        let report = try await FixtureWeatherSource().report(latitude: 42.5, longitude: 25.1)
        let marks = WeatherWords.axisHours(report.hours)
        XCTAssertEqual(marks.count, 40)
        XCTAssertEqual(marks.filter { WeatherWords.startsDay($0) }.count, 10)
        XCTAssertEqual(WeatherWords.hourSpan(report.hours).lowerBound, report.hours.first?.date)
    }

    /// The card a held finger reads stays in the part of the chart that shows.
    func testTheReadingStaysOnScreen() {
        XCTAssertEqual(ChartScrub.showing(plot: 0...2400, window: 900...1290), 900...1290)
        XCTAssertEqual(ChartScrub.showing(plot: 0...2400, window: -20...370), 0...370)
        XCTAssertEqual(ChartScrub.showing(plot: 0...2400, window: 3000...3390), 0...2400)
    }

    // MARK: - The week that was, and back to now (owner, 2026-12-31)

    func testTheChartRestsAtNow() {
        XCTAssertEqual(SlideHome.rest, 5)
        XCTAssertEqual(SlideHome.offset(home: 1680, content: 4080, viewport: 330), 1680)
        XCTAssertEqual(SlideHome.offset(home: nil, content: 700, viewport: 330), 370, "the rain by the day, at its end")
        XCTAssertEqual(SlideHome.offset(home: 1176, content: 1512, viewport: 360), 1152, "never past the end")
        XCTAssertEqual(SlideHome.offset(home: 0, content: 200, viewport: 330), 0, "nothing to slide")
    }

    func testThePastMeetsTheForecast() async throws {
        let report = try await FixtureWeatherSource().report(latitude: 42.5, longitude: 25.1)
        XCTAssertEqual(report.past.count, 168)
        let now = try XCTUnwrap(report.hours.first?.date)
        XCTAssertEqual(report.past.units(until: now), 168, "as wide as its hours, so an hour is an hour on both sides")
        XCTAssertEqual(WeatherWords.hourSpan(report.past, upTo: now).upperBound, now)
        XCTAssertEqual([WeatherReport.Hour]().units(until: now), 0, "a week that did not come takes no room")
        // The hour that runs now comes with both requests, and is drawn once.
        XCTAssertEqual(AppleWeatherSource.before(now, in: report.past + report.hours).count, 168)
    }

    func testThePastIsSaidByItsDate() throws {
        let calendar = Calendar.current
        let day = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 14)))
        let midnight = calendar.startOfDay(for: day)
        XCTAssertEqual(WeatherWords.hour(day, past: true), "24 декември, 14 ч")
        XCTAssertEqual(WeatherWords.hour(day, past: false), BgDate.weekdayHour(day))
        XCTAssertEqual(WeatherWords.mark(midnight, past: true), BgDate.dayMonthShort(midnight))
        XCTAssertEqual(WeatherWords.mark(midnight, past: false), BgDate.weekdayShort(midnight))
        XCTAssertEqual(WeatherWords.pastSummary("Вятър", [1, 9], WeatherWords.speed), "Вятър през изминалите 7 дни: от 1 м/с до 9 м/с.")
    }

    func testTheWindsScaleTakesTheGustsIn() async throws {
        let report = try await FixtureWeatherSource().report(latitude: 42.5, longitude: 25.1)
        let gust = try XCTUnwrap(report.hours.compactMap(\.gustMS).max())
        XCTAssertGreaterThan(WindChart.domain(report.hours).upperBound, gust)
        XCTAssertEqual(WindChart.domain([]), 0...1)
    }

    /// Our own scroll view: Swift Charts' is covered by the view that reads
    /// a held finger, so a chart that used it would not move.
    func testTheChartsSlideInAScrollViewOfOurOwn() throws {
        for path in ["TemperatureChart", "RainChart", "RainfallChart", "WindChart", "PressureChart"] {
            let text = try source("Agrent/Weather/\(path).swift")
            XCTAssertTrue(text.contains("SlidingChart(units:"), path)
            XCTAssertFalse(text.contains("chartScrollableAxes"), path)
        }
        XCTAssertTrue(try source("Agrent/Weather/SlidingChart.swift").contains("ScrollView(.horizontal"))
    }

    func testTheRainByTheDayIsSaid() async throws {
        let rainfall = try await FixtureRainfallSource().rainfall(latitude: 42.5, longitude: 25.1)
        XCTAssertEqual(RainfallWords.total(rainfall), "43,2 мм за 30 дни")
        XCTAssertEqual(RainfallWords.spoken(rainfall),
                       "Валежи за последните 30 дни 43,2 мм. Прогноза за следващите 7 дни 11,1 мм.")
        XCTAssertTrue(RainfallWords.failed.hasSuffix("."))
    }

    // MARK: - The sky

    func testTheSkyIsReadFromTheSymbol() {
        let expected: [(String, Sky.Kind)] = [
            ("sun.max", .clear), ("moon.stars", .clear), ("wind", .clear),
            ("cloud.sun", .partlyCloudy), ("cloud.moon.fill", .partlyCloudy),
            ("cloud", .cloudy), ("smoke", .fog), ("cloud.fog", .fog), ("sun.haze", .fog),
            ("cloud.drizzle", .rain), ("cloud.heavyrain", .rain), ("cloud.sun.rain", .rain),
            ("cloud.snow", .snow), ("cloud.sleet", .snow), ("wind.snow", .snow), ("cloud.hail", .snow),
            ("cloud.bolt.rain", .storm), ("cloud.sun.bolt", .storm), ("tornado", .storm),
            ("something.new", .cloudy),
        ]
        for (symbol, kind) in expected { XCTAssertEqual(Sky.kind(symbol), kind, symbol) }
        XCTAssertEqual(Set(expected.map(\.1)), Set(Sky.Kind.allCases), "every sky is reached")
        // The report's own answer wins over the drawing in the symbol.
        XCTAssertTrue(Sky(symbolName: "cloud", isDaylight: false).isNight)
        XCTAssertFalse(Sky(symbolName: "moon", isDaylight: true).isNight)
        XCTAssertTrue(Sky(symbolName: "moon", isDaylight: nil).isNight)
        XCTAssertEqual(Sky(symbolName: nil, isDaylight: nil), Sky(kind: .cloudy, isNight: false))
        XCTAssertEqual(Sky(kind: .clear, isNight: true).words, "Ясна нощ")
    }

    /// White on every sky, with the clouds drawn over it, and gold and
    /// secondary text on the cards. The page is always in the dark arm.
    func testEverySkyIsReadable() {
        let dark = UITraitCollection(userInterfaceStyle: .dark)
        let secondary = Self.rgb(UIColor(Palette.secondaryText).resolvedColor(with: dark))
        let page = Self.rgb(UIColor(AgrentColor.bgPage(.dark)))
        let gold = Palette.Gold.textStops(.dark).map { Self.rgb(UIColor($0)) }
        let white = [1.0, 1, 1]
        var skies = 0
        for kind in Sky.Kind.allCases {
            for night in [false, true] {
                let sky = Sky(kind: kind, isNight: night)
                XCTAssertFalse(sky.words.isEmpty)
                for stop in Palette.SkyTones.stops(sky).map({ Self.rgb(UIColor($0)) }) {
                    skies += 1
                    let clouded = Self.mix(stop, white, Palette.SkyTones.cloudOpacity)
                    XCTAssertGreaterThanOrEqual(Self.ratio(white, clouded), 4.5, "\(sky): the words on the sky")
                    let card = Self.mix(clouded, page, Palette.SkyTones.cardOpacity)
                    XCTAssertGreaterThanOrEqual(Self.ratio(secondary, card), 4.5, "\(sky): secondary text")
                    for tone in gold { XCTAssertGreaterThanOrEqual(Self.ratio(tone, card), 4.5, "\(sky): gold") }
                }
            }
        }
        XCTAssertEqual(skies, 42)
        // Positive control: Apple's own light blue fails under white.
        XCTAssertLessThan(Self.ratio(white, [0x6B / 255.0, 0xB5 / 255.0, 0xF0 / 255.0]), 4.5)
    }

    /// The page is dark whatever «Тема» says, or the colours above are not
    /// the ones it draws; and still rain with Reduce Motion.
    func testThePageKeepsItsDarkArmAndHoldsStill() throws {
        let page = try source("Agrent/Weather/WeatherSheet.swift")
        XCTAssertTrue(page.contains(".preferredColorScheme(.dark)"))
        XCTAssertTrue(page.contains("SkyBackground(sky: sky)"))
        let sky = try source("Agrent/Weather/SkyBackground.swift")
        XCTAssertTrue(sky.contains("paused: isStill") && sky.contains("return reduceMotion"))
        XCTAssertTrue(sky.contains(".accessibilityHidden(true)"))
    }

    /// One dropdown over one choice, on both screens.
    func testBothScreensHaveTheDropdown() throws {
        XCTAssertTrue(try source("Agrent/Weather/WeatherSheet.swift").contains("WeatherPlacePicker(choices: choices"))
        let home = try source("Agrent/Dashboard/DashboardView.swift")
        XCTAssertTrue(home.contains("WeatherPlacePicker(choices: places)"))
        XCTAssertTrue(home.contains("HomeWeatherPage(store: store)"), "the page opens with «Дом»'s choice")
        let opened = try source("Agrent/Weather/WeatherPlacePicker.swift")
        XCTAssertTrue(opened.contains("longitude: place.longitude, choices: choices)"))
    }

    // MARK: - helpers

    private func source(_ path: String) throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(path), encoding: .utf8)
    }

    private static func rgb(_ color: UIColor) -> [Double] {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return [r, g, b].map(Double.init)
    }

    private static func mix(_ under: [Double], _ over: [Double], _ opacity: Double) -> [Double] {
        zip(under, over).map { $0 * (1 - opacity) + $1 * opacity }
    }

    private static func ratio(_ a: [Double], _ b: [Double]) -> Double {
        func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        func luminance(_ c: [Double]) -> Double {
            0.2126 * linear(c[0]) + 0.7152 * linear(c[1]) + 0.0722 * linear(c[2])
        }
        let (la, lb) = (luminance(a), luminance(b))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}
