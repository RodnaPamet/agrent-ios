import Foundation

/// What the sky is doing now, for the weather page's background and its one
/// word under the temperature (owner, 2026-12-26: «make the background what
/// the current weather is … like the apple weather page»).
///
/// Read from the forecast's SF Symbol, which the report already carries, so a
/// fixture and a test need no WeatherKit type. A symbol this list does not
/// know is a cloudy sky: the plainest one, and never a promise of sun.
struct Sky: Equatable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case clear, partlyCloudy, cloudy, fog, rain, snow, storm
    }

    let kind: Kind
    let isNight: Bool

    init(kind: Kind, isNight: Bool) {
        self.kind = kind
        self.isNight = isNight
    }

    /// `isDaylight` is the report's own answer. Without one, a moon in the
    /// symbol says night; a plain cloud says nothing, and is drawn as day.
    init(symbolName: String?, isDaylight: Bool?) {
        let symbol = symbolName ?? "cloud"
        kind = Self.kind(symbol)
        isNight = isDaylight.map { !$0 } ?? symbol.contains("moon")
    }

    /// The worst weather in the symbol wins: «cloud.sun.rain» is rain, and
    /// «cloud.bolt.rain» is a storm.
    static func kind(_ symbol: String) -> Kind {
        let parts = Set(symbol.split(separator: ".").map(String.init))
        func has(_ names: String...) -> Bool { !parts.isDisjoint(with: names) }
        if has("bolt", "tornado", "hurricane", "tropicalstorm") { return .storm }
        if has("snow", "snowflake", "sleet", "hail") { return .snow }
        if has("rain", "drizzle", "heavyrain") { return .rain }
        if has("fog", "haze", "smoke", "dust") { return .fog }
        if has("cloud") { return has("sun", "moon") ? .partlyCloudy : .cloudy }
        if has("sun", "moon", "wind", "thermometer") { return .clear }
        return .cloudy
    }

    /// One or two words, as the page says them under the temperature.
    var words: String {
        switch kind {
        case .clear: isNight ? "Ясна нощ" : "Ясно"
        case .partlyCloudy: "Разкъсана облачност"
        case .cloudy: "Облачно"
        case .fog: "Мъгла"
        case .rain: "Дъжд"
        case .snow: "Сняг"
        case .storm: "Гръмотевична буря"
        }
    }
}
