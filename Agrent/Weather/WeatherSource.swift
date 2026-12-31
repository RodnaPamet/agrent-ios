import CoreLocation
import Foundation
import WeatherKit

/// Where a block's weather comes from (#551): Apple's WeatherKit, chosen by
/// the owner over a weather map (2026-11-06). A protocol so A11yShots draws
/// the sheet from a fixture and no test ever asks Apple.
protocol WeatherSource: Sendable {
    func report(latitude: Double, longitude: Double) async throws -> WeatherReport
}

enum WeatherSources {
    /// The fixture under the UI test seam; Apple's service otherwise.
    static var current: any WeatherSource {
        #if DEBUG
        if UITestSeam.isActive { return FixtureWeatherSource() }
        #endif
        return AppleWeatherSource()
    }
}

/// WeatherKit, on the device. 500 000 calls a month come with the developer
/// membership; one sheet opening is one call (four data sets in one
/// request), plus the attribution, which WeatherKit caches.
///
/// ── What leaves the phone ──
///
/// The BLOCK's centre, not the device's position: the farm's own map
/// coordinate goes to Apple's weather service, the person's location never
/// does (`PrivacyManifestTests`).
struct AppleWeatherSource: WeatherSource {
    /// All the hours WeatherKit forecasts, ten days (owner, 2026-12-26). The
    /// same one request as the 48 before them.
    static let forecastHours = 240
    /// And the week before now, for the curves to be slid back over (owner,
    /// 2026-12-31). A request of its own, so a week that does not come costs
    /// nobody the forecast.
    static let pastHours = 168

    func report(latitude: Double, longitude: Double) async throws -> WeatherReport {
        let service = WeatherService()
        let place = CLLocation(latitude: latitude, longitude: longitude)
        let start = Date()
        let end = start.addingTimeInterval(Double(Self.forecastHours) * 3600)
        async let week = try? await service.weather(
            for: place, including: .hourly(startDate: start.addingTimeInterval(-Double(Self.pastHours) * 3600), endDate: start))
        let (current, hourly, daily, alerts) = try await service.weather(
            for: place,
            including: .current, .hourly(startDate: start, endDate: end), .daily, .alerts)
        let attribution = try? await service.attribution
        return WeatherReport(
            now: .init(
                temperatureC: current.temperature.converted(to: .celsius).value,
                windMS: current.wind.speed.converted(to: .metersPerSecond).value,
                gustMS: current.wind.gust?.converted(to: .metersPerSecond).value,
                windFromDegrees: current.wind.direction.converted(to: .degrees).value,
                pressureHPa: current.pressure.converted(to: .hectopascals).value,
                pressureTrend: Self.trend(current.pressureTrend),
                humidity: current.humidity,
                symbolName: current.symbolName,
                isDaylight: current.isDaylight),
            hours: hourly.forecast.map(Self.hour),
            past: Self.before(hourly.forecast.first?.date ?? start, in: (await week)?.forecast.map(Self.hour) ?? []),
            days: daily.forecast.map {
                .init(date: $0.date,
                      highC: $0.highTemperature.converted(to: .celsius).value,
                      lowC: $0.lowTemperature.converted(to: .celsius).value,
                      windMS: $0.wind.speed.converted(to: .metersPerSecond).value,
                      windFromDegrees: $0.wind.direction.converted(to: .degrees).value,
                      precipitationChance: $0.precipitationChance,
                      symbolName: $0.symbolName)
            },
            alerts: (alerts ?? []).map {
                .init(summary: $0.summary, severity: Self.severity($0.severity),
                      source: $0.source, detailsURL: $0.detailsURL)
            },
            attribution: attribution.map {
                .init(markLightURL: $0.combinedMarkLightURL, markDarkURL: $0.combinedMarkDarkURL,
                      legalPageURL: $0.legalPageURL, serviceName: $0.serviceName)
            })
    }

    /// The two requests overlap in the hour that runs now: it is the forecast's.
    static func before(_ first: Date, in past: [WeatherReport.Hour]) -> [WeatherReport.Hour] {
        past.filter { $0.date < first }
    }

    private static func hour(_ hour: HourWeather) -> WeatherReport.Hour {
        Self.hour(date: hour.date, temperature: hour.temperature,
                  wind: hour.wind.speed, gust: hour.wind.gust, windFrom: hour.wind.direction,
                  pressure: hour.pressure, precipitationChance: hour.precipitationChance,
                  precipitation: hour.precipitationAmount)
    }

    /// One hour of the forecast in the app's units: °C, m/s, degrees, hPa, mm.
    ///
    /// Apart from `report` so a test can check it without asking Apple.
    /// WeatherKit gives `Measurement`s, and their unit is WeatherKit's choice,
    /// so each one is converted here. `WeatherTests` feeds in °F, km/h,
    /// radians and inHg: a temperature left in °F would draw a 28 °F frost
    /// as a mild 28°. Not a decoded `HourWeather`: WeatherKit's Codable form
    /// carries Apple's private fields, which can change with any iOS.
    static func hour(date: Date, temperature: Measurement<UnitTemperature>,
                     wind: Measurement<UnitSpeed>, gust: Measurement<UnitSpeed>?,
                     windFrom: Measurement<UnitAngle>, pressure: Measurement<UnitPressure>,
                     precipitationChance: Double, precipitation: Measurement<UnitLength>) -> WeatherReport.Hour {
        .init(date: date,
              temperatureC: temperature.converted(to: .celsius).value,
              windMS: wind.converted(to: .metersPerSecond).value,
              gustMS: gust?.converted(to: .metersPerSecond).value,
              windFromDegrees: windFrom.converted(to: .degrees).value,
              pressureHPa: pressure.converted(to: .hectopascals).value,
              precipitationChance: precipitationChance,
              precipitationMM: precipitation.converted(to: .millimeters).value)
    }

    /// The level in Bulgarian; WeatherKit's own `description` is English.
    private static func severity(_ severity: WeatherSeverity) -> String {
        switch severity {
        case .minor: "Слабо"
        case .moderate: "Умерено"
        case .severe: "Сериозно"
        case .extreme: "Изключително опасно"
        default: "Предупреждение"
        }
    }

    private static func trend(_ trend: WeatherKit.PressureTrend) -> WeatherReport.PressureTrend {
        switch trend {
        case .rising: .rising
        case .falling: .falling
        case .steady: .steady
        @unknown default: .unknown
        }
    }
}

#if DEBUG
/// A synthetic report for A11yShots: a low coming in, pressure falling
/// 9 hPa over the day and the wind rising from the south-west, and a clear
/// night behind it that goes down to −2°, so the temperature chart shows its
/// frost line (#713). Invented.
struct FixtureWeatherSource: WeatherSource {
    func report(latitude: Double, longitude: Double) async throws -> WeatherReport {
        let start = Calendar.current.date(bySetting: .minute, value: 0, of: Date()) ?? Date()
        var hours: [WeatherReport.Hour] = []
        for i in 0..<AppleWeatherSource.forecastHours {
            let t = Double(i)
            let rising: Double = min(t, 24)
            let wind: Double = 3 + rising * 0.3
            let gust: Double = 6 + rising * 0.5
            let pressure: Double = 1016 - min(t, 30) * 0.375
            let rain: Double = min(t / 30, 0.9)
            // The low's rain: 16 hours of it, heaviest around hour 15.
            let downpour: Double = 1.6 * exp(-pow((t - 15) / 3, 2))
            let millimetres: Double = (8..<24).contains(i) ? 0.3 + downpour : 0
            // From «Сега»'s 12° down to 3° as the low passes, then the clear
            // night behind it, up to 5° colder around hour 36: −2° at its
            // coldest. By the hour's number, not the clock, like the rest.
            let cooling: Double = 12 - min(t, 30) * 0.3
            let night: Double = 5 * exp(-pow((t - 36) / 4, 2))
            // From the third day on, mild days and cool nights, from the 3°
            // the second one ends on.
            let settled: Double = 3 + 2.5 * (1 - cos(2 * .pi * (t - 47) / 24))
            hours.append(.init(date: start.addingTimeInterval(t * 3600), temperatureC: i < 48 ? cooling - night : settled,
                               windMS: wind, gustMS: gust, windFromDegrees: 200 + t,
                               pressureHPa: pressure, precipitationChance: rain,
                               precipitationMM: millimetres))
        }
        // The week that was: days of 5–11°, a shower on the third day back.
        let past: [WeatherReport.Hour] = (1...AppleWeatherSource.pastHours).reversed().map { back in
            let t = Double(back)
            let swing: Double = cos(2 * .pi * t / 24)
            return .init(date: start.addingTimeInterval(-t * 3600), temperatureC: 8 + 3 * swing,
                         windMS: 3 + swing, gustMS: 6 + 2 * swing, windFromDegrees: 200,
                         pressureHPa: 1016 + 4 * sin(t / 27), precipitationChance: 0,
                         precipitationMM: (60..<66).contains(back) ? 0.8 : 0)
        }
        var days: [WeatherReport.Day] = []
        for i in 0..<10 {
            let date = start.addingTimeInterval(Double(i) * 86_400)
            var high: Double = 14 - Double(i % 3)
            var low: Double = 4 + Double(i % 2)
            // A day the 48 hours reach agrees with them. Which day the frost
            // night lands on depends on the hour the run starts, so fixed
            // lows would put −2° on the chart beside a 4° low in «10 дни».
            // A day the chart holds from 0 ч to 23 ч takes its high and low
            // from those hours; part of a day only stretches its own, since
            // the rest of that day is not on the chart (and Табло's strip,
            // which the App Store shots show, keeps a day's afternoon high).
            let reached = hours.filter { Calendar.current.isDate($0.date, inSameDayAs: date) }
            let values = reached.map(\.temperatureC)
            if let first = reached.first, let last = reached.last, let top = values.max(), let bottom = values.min() {
                let whole = Calendar.current.component(.hour, from: first.date) == 0
                    && Calendar.current.component(.hour, from: last.date) == 23
                high = whole ? top : max(high, top)
                low = whole ? bottom : min(low, bottom)
            }
            let wind: Double = 4 + Double(i % 4)
            days.append(.init(date: date, highC: high, lowC: low,
                              windMS: wind, windFromDegrees: 225, precipitationChance: i == 1 ? 0.8 : 0.2,
                              symbolName: i == 1 ? "cloud.rain" : (i % 3 == 0 ? "sun.max" : "cloud.sun")))
        }
        return WeatherReport(
            now: .init(temperatureC: 12, windMS: 3, gustMS: 6, windFromDegrees: 200,
                       pressureHPa: 1016, pressureTrend: .falling, humidity: 0.72, symbolName: "cloud.rain", isDaylight: true),
            hours: hours, past: past, days: days,
            alerts: [.init(summary: "Силен вятър", severity: "Умерено", source: "Синтетичен източник",
                           detailsURL: nil)],
            attribution: nil)
    }
}
#endif
