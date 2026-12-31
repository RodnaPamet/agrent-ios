import Foundation

/// A block's weather, as the «Времето» sheet shows it (#551, owner
/// 2026-11-06): the app's own values, not WeatherKit's types, so the sheet
/// can be drawn from a fixture and tested without asking Apple.
///
/// ── Why wind and pressure lead «Сега» ──
///
/// The owner asked for "the winds and the cyclones dynamics". WeatherKit has
/// no map and no storm tracks, so a passing low shows the way a barometer
/// shows it: pressure falling over the coming hours, and the wind backing
/// and rising with it. So «Сега» puts the wind (m/s, the unit a sprayer's
/// label uses), the pressure and where it is heading first.
///
/// ── Why temperature opens the 48-hour charts ──
///
/// The owner asked for an hourly temperature chart ABOVE the wind and
/// pressure ones (2026-12-03, #713). That order is his, not an oversight:
/// do not move wind back to the top of the charts. «Сега» keeps its order.
struct WeatherReport: Equatable, Sendable {
    struct Now: Equatable, Sendable {
        let temperatureC: Double
        let windMS: Double
        let gustMS: Double?
        /// Where the wind comes FROM, degrees clockwise from north.
        let windFromDegrees: Double
        let pressureHPa: Double
        let pressureTrend: PressureTrend
        /// 0…1.
        let humidity: Double
        /// WeatherKit's SF Symbol for the conditions («cloud.rain»), for
        /// Табло's card (#671). A `var` with a default so older call sites
        /// and fixtures need not name it.
        var symbolName: String? = nil
        /// Whether the sun is up there now, for the page's sky; nil when the
        /// source does not say.
        var isDaylight: Bool? = nil

        var sky: Sky { Sky(symbolName: symbolName, isDaylight: isDaylight) }
    }

    struct Hour: Equatable, Sendable, Identifiable {
        let date: Date
        /// °C, from WeatherKit's `HourWeather.temperature` (#713). Required,
        /// not a defaulted `var` like `symbolName`: a value nobody filled in
        /// would read 0°, the very line the chart marks as frost.
        let temperatureC: Double
        let windMS: Double
        let gustMS: Double?
        let windFromDegrees: Double
        let pressureHPa: Double
        /// 0…1.
        let precipitationChance: Double
        /// Millimetres in the hour that starts at `date`. Required, as the
        /// temperature is: a value nobody filled in would read as a dry hour.
        let precipitationMM: Double
        var id: Date { date }
    }

    struct Day: Equatable, Sendable, Identifiable {
        let date: Date
        let highC: Double
        let lowC: Double
        let windMS: Double
        let windFromDegrees: Double
        /// 0…1.
        let precipitationChance: Double
        /// The day's conditions as an SF Symbol (#671).
        var symbolName: String? = nil
        var id: Date { date }
    }

    struct Alert: Equatable, Sendable, Identifiable {
        let summary: String
        let severity: String
        let source: String
        let detailsURL: URL?
        var id: String { summary + source }
    }

    enum PressureTrend: Equatable, Sendable { case rising, falling, steady, unknown }

    /// What the service requires shown beside its data: its mark and a link
    /// to its sources.
    struct Attribution: Equatable, Sendable {
        let markLightURL: URL?
        let markDarkURL: URL?
        let legalPageURL: URL?
        let serviceName: String
    }

    let now: Now
    let hours: [Hour]
    /// The week before `hours`, up to its first (owner, 2026-12-31). Empty
    /// when it did not come: the forecast stands without it.
    var past: [Hour] = []
    let days: [Day]
    let alerts: [Alert]
    let attribution: Attribution?
}

extension [WeatherReport.Hour] {
    /// The hours from the first of these to `date`: how wide the past is.
    func units(until date: Date?) -> Double {
        guard let first = first?.date, let date else { return 0 }
        return Swift.max(date.timeIntervalSince(first) / 3600, 0)
    }
}

/// The sheet's words and numbers, in Bulgarian, pure, so tests pin them.
enum WeatherWords {
    /// «СЗ», where the wind comes from, in eight points: С, СИ, И, ЮИ, Ю,
    /// ЮЗ, З, СЗ. WeatherKit's own compass is English («NW»).
    static func compass(_ degrees: Double) -> String {
        let points = ["С", "СИ", "И", "ЮИ", "Ю", "ЮЗ", "З", "СЗ"]
        let normalised = (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return points[Int((normalised + 22.5) / 45) % 8]
    }

    /// The same, said: «северозапад».
    static func compassSpoken(_ degrees: Double) -> String {
        let names = ["север", "североизток", "изток", "югоизток", "юг", "югозапад", "запад", "северозапад"]
        let normalised = (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return names[Int((normalised + 22.5) / 45) % 8]
    }

    /// «4,2 м/с».
    static func speed(_ ms: Double) -> String { "\(number(ms, places: 1)) м/с" }

    /// «1013 hPa».
    static func pressure(_ hPa: Double) -> String { "\(number(hPa, places: 0)) hPa" }

    /// «12°», «-3°». Never «-0°»: a reading just under freezing rounds to
    /// 0, and the formatter keeps the sign of what it rounded, so -0,4 came
    /// out «-0°». The rounding is the formatter's own (half to even), done
    /// first only to see the zero.
    static func temperature(_ c: Double) -> String {
        let whole = c.rounded(.toNearestOrEven)
        return "\(number(whole == 0 ? 0 : whole, places: 0))°"
    }

    /// «40 %».
    static func percent(_ fraction: Double) -> String { "\(number(fraction * 100, places: 0)) %" }

    /// Where the pressure is heading, and what that usually means here.
    static func trend(_ trend: WeatherReport.PressureTrend) -> String? {
        switch trend {
        case .falling: "Налягането пада — обикновено идва ниско налягане (циклон): повече вятър, облаци и валежи."
        case .rising: "Налягането расте — обикновено идва високо налягане (антициклон): по-тихо и по-сухо време."
        case .steady: "Налягането е стабилно."
        case .unknown: nil
        }
    }

    /// The change over the next `hours`: «−6 hPa за 24 ч», nil when the
    /// forecast is shorter.
    static func pressureChange(_ hours: [WeatherReport.Hour], over span: Int = 24) -> Double? {
        guard let first = hours.first, hours.count > span else { return nil }
        return hours[span].pressureHPa - first.pressureHPa
    }

    /// «−6 hPa за 24 ч» / «+3 hPa за 24 ч».
    static func changeText(_ change: Double, over span: Int = 24) -> String {
        let sign = change > 0 ? "+" : change < 0 ? "−" : "±"
        return "\(sign)\(number(abs(change), places: 0)) hPa за \(span) ч"
    }

    /// A fall this fast is a deepening low, said plainly: 3 hPa in three
    /// hours is the meteorologists' «rapid», and 6 in 24 already brings a
    /// windy change.
    static func isSharpFall(_ change: Double) -> Bool { change <= -6 }

    // MARK: - The temperature chart (#713)

    /// How near 0° the hours must come for the chart to draw its frost
    /// line: within about 2° (owner's default, 2026-12-03).
    static let frostMargin: Double = 2

    /// Whether the hours come within `frostMargin` of 0°, from above or from
    /// below, or cross it. Only then does the chart draw the dashed 0° line.
    /// A warm spell, or a hard freeze that stays far under 0°, keeps a scale
    /// fitted to itself and no line, the way the pressure chart is fitted.
    static func nearsFrost(_ temperatures: [Double]) -> Bool {
        guard let low = temperatures.min(), let high = temperatures.max() else { return false }
        return low <= frostMargin && high >= -frostMargin
    }

    /// The chart's Y scale, fitted with 2° of room either side, as the
    /// pressure chart is: from zero, a summer day of 18–32° would use only
    /// the top half of the chart. When the frost line is drawn the scale
    /// takes 0° in as well, with the same room, so the line never lies on
    /// the chart's edge.
    static func temperatureDomain(_ temperatures: [Double]) -> ClosedRange<Double> {
        guard var low = temperatures.min(), var high = temperatures.max() else { return -2...2 }
        if nearsFrost(temperatures) {
            low = min(low, 0)
            high = max(high, 0)
        }
        return (low - 2)...(high + 2)
    }

    /// «10 дни», «48 часа»: how far a chart's hours reach, for its sentence.
    static func span(_ hours: [WeatherReport.Hour]) -> String {
        hours.count >= 72 ? "\(Int((Double(hours.count) / 24).rounded())) дни" : "\(hours.count) часа"
    }

    /// The hours a sliding chart marks: every sixth on the clock, so midnight
    /// is one of them and can say which day begins.
    static func axisHours(_ hours: [WeatherReport.Hour], calendar: Calendar = .current) -> [Date] {
        hours.map(\.date).filter { calendar.component(.hour, from: $0) % 6 == 0 }
    }

    /// A mark under an hourly chart. Midnight says the day it begins: by its
    /// name ahead, by its date in the week that was, which had a Thursday too.
    static func mark(_ date: Date, past: Bool) -> String {
        guard startsDay(date) else { return BgDate.hourMark(date) }
        return past ? BgDate.dayMonthShort(date) : BgDate.weekdayShort(date)
    }

    /// The held hour: «чт, 14 ч» ahead, «24 декември, 14 ч» behind.
    static func hour(_ date: Date, past: Bool) -> String {
        past ? "\(BgDate.dayMonth(date)), \(BgDate.hourMark(date))" : BgDate.weekdayHour(date)
    }

    /// «Вятър през изминалите 7 дни: от 1 до 9 м/с.» A past chart, said.
    static func pastSummary(_ what: String, _ values: [Double], _ words: (Double) -> String) -> String {
        guard let low = values.min(), let high = values.max() else { return what }
        return A11y.sentence(["\(what) през изминалите 7 дни: от \(words(low)) до \(words(high))"])
    }

    /// Whether a day begins at this mark.
    static func startsDay(_ date: Date, calendar: Calendar = .current) -> Bool {
        calendar.component(.hour, from: date) == 0
    }

    /// First hour to the end of the last: one scale for the temperature and
    /// the rain, so the same hour stands at the same place on both.
    /// The past ends at `end`, where the forecast begins.
    static func hourSpan(_ hours: [WeatherReport.Hour], upTo end: Date? = nil) -> ClosedRange<Date> {
        guard let first = hours.first?.date, let last = hours.last?.date else { return .distantPast ... .distantFuture }
        return first...max(end ?? last.addingTimeInterval(3600), first)
    }

    /// «Температура през следващите 10 дни: от 12° до 3°, най-ниско −2°.»
    /// The chart for VoiceOver, in the pressure chart's words: the first
    /// hour, the last, then the lowest. The degrees are written as the
    /// parcel's «Риск» sentence writes them (`DailyWeatherWords.degrees`): a
    /// real minus, and never «−0°». They are rounded as `temperature` rounds
    /// «Сега» and «10 дни» on the same sheet (`spokenDegrees`).
    static func temperatureSummary(_ hours: [WeatherReport.Hour]) -> String {
        guard let first = hours.first, let last = hours.last,
              let lowest = hours.map(\.temperatureC).min() else { return "Температура" }
        return A11y.sentence([
            "Температура през следващите \(span(hours)): от \(spokenDegrees(first.temperatureC)) до \(spokenDegrees(last.temperatureC))",
            "най-ниско \(spokenDegrees(lowest))",
        ])
    }

    /// `DailyWeatherWords.degrees` after `temperature`'s rounding, half to
    /// even. `degrees` alone rounds a half away from zero, so a 48-hour low
    /// of exactly −0,5° was «0°» in «10 дни» and «−1°» in this sentence: one
    /// above freezing and one below, at the line this chart is for.
    static func spokenDegrees(_ c: Double) -> String {
        DailyWeatherWords.degrees(c.rounded(.toNearestOrEven))
    }

    // MARK: - The rain chart

    /// «0,8 мм».
    static func rain(_ mm: Double) -> String { "\(number(mm, places: 1)) мм" }

    /// Whether any hour has rain that would not be written «0 мм».
    static func isWet(_ hours: [WeatherReport.Hour]) -> Bool {
        hours.contains { $0.precipitationMM >= 0.05 }
    }

    /// From zero to the wettest hour, and never under 1 mm: fitted to
    /// itself, a drizzle of 0,1 mm would fill the chart like a downpour.
    static func rainDomain(_ hours: [WeatherReport.Hour]) -> ClosedRange<Double> {
        0...max(hours.map(\.precipitationMM).max() ?? 0, 1)
    }

    /// «Валежи през следващите 10 дни: общо 6,5 мм, най-много 1,2 мм в сб,
    /// 15 ч.» With no rain it says so, and how likely some still is: an hour
    /// can carry a chance and no amount. A chance under 10 % is not said.
    static func rainSummary(_ hours: [WeatherReport.Hour]) -> String {
        guard isWet(hours), let wettest = hours.max(by: { $0.precipitationMM < $1.precipitationMM }) else {
            let chance = hours.map(\.precipitationChance).max() ?? 0
            return A11y.sentence([
                "Без очаквани валежи през следващите \(span(hours))",
                chance >= 0.1 ? "вероятност до \(percent(chance))" : nil,
            ])
        }
        let total = hours.reduce(0) { $0 + $1.precipitationMM }
        return A11y.sentence([
            "Валежи през следващите \(span(hours)): общо \(rain(total))",
            "най-много \(rain(wettest.precipitationMM)) в \(BgDate.weekdayHour(wettest.date))",
        ])
    }

    /// «Валежи през изминалите 7 дни: общо 4,8 мм.»
    static func pastRain(_ hours: [WeatherReport.Hour]) -> String {
        let total = hours.reduce(0) { $0 + $1.precipitationMM }
        return A11y.sentence([isWet(hours) ? "Валежи през изминалите 7 дни: общо \(rain(total))" : "Без валежи през изминалите 7 дни"])
    }

    /// An alert's own words when they are Bulgarian, the owner's rule for
    /// any prose from elsewhere (2026-10-13); a plain title when they are
    /// not, with its source and link beside it.
    static func alertTitle(_ summary: String) -> String {
        var cyrillic = 0, latin = 0
        for scalar in summary.unicodeScalars where scalar.properties.isAlphabetic {
            switch scalar.value {
            case 0x0400...0x04FF: cyrillic += 1
            case 0x0041...0x005A, 0x0061...0x007A: latin += 1
            default: break
            }
        }
        return cyrillic > latin ? summary : "Предупреждение за времето"
    }

    /// Bulgarian digits: the comma, and no grouping, so «1013 hPa» does not
    /// read «1 013».
    static func number(_ value: Double, places: Int) -> String {
        value.formatted(.number.precision(.fractionLength(0...places)).grouping(.never).locale(BgDate.locale))
    }
}
