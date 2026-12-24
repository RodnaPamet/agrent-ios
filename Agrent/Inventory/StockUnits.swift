import Foundation

/// The units stock is counted in, in Bulgarian, and which can be typed for
/// which (#905).
///
/// ── Words, not the server's symbols ──
///
/// The catalogue's symbols are Latin («kg», «L», «ea»), and two reads carry
/// them differently: `/items` sends the unit's KEY and symbol, a lot sends
/// only the symbol. Both are looked up here, and an unknown one is shown as
/// it came — a farm's stock without its unit is worse than one in Latin.
///
/// ── The scales are the server's ──
///
/// `unit-conversion.ts` converts only within a dimension. The phone never
/// converts anything itself: it uses the table to offer only the units the
/// server will accept for a product.
enum StockUnits {
    enum Dimension: Equatable, Sendable { case weight, volume, count, area, length }

    private static let dimensions: [String: Dimension] = [
        "g": .weight, "kg": .weight, "t": .weight,
        "ml": .volume, "l": .volume,
        "each": .count,
        "m2": .area, "ha": .area, "dca": .area, "ac": .area,
        "m": .length, "km": .length,
    ]

    /// By key and by symbol, lowercased: «L» and «mL» are symbols, «ea» is
    /// `each`'s.
    private static let words: [String: String] = [
        "kg": "кг", "g": "г", "t": "т",
        "l": "л", "ml": "мл",
        "each": "бр.", "ea": "бр.",
        "ha": "ха", "dca": "дка", "ac": "акра", "m2": "м²", "m²": "м²",
        "m": "м", "km": "км",
    ]

    /// Smallest first, for a picker.
    private static let order = ["g", "kg", "t", "ml", "l", "each", "m2", "dca", "ha", "ac", "m", "km"]

    static func dimension(of key: String) -> Dimension? { dimensions[key.lowercased()] }

    /// «кг» for a key or a symbol; the word itself when it is unknown.
    static func word(_ keyOrSymbol: String) -> String {
        words[keyOrSymbol.lowercased()] ?? keyOrSymbol
    }

    static func word(_ unit: Unit) -> String {
        words[unit.key.lowercased()] ?? word(unit.symbol)
    }

    /// The units a delivery of a product kept in `unit` can be typed in: the
    /// same dimension, and always its own. A unit the server cannot convert
    /// (л/дка, %) offers itself alone.
    static func fitting(_ unit: Unit, among units: [Unit]) -> [Unit] {
        guard let dimension = dimension(of: unit.key) else { return [unit] }
        var fitting = units.filter { Self.dimension(of: $0.key) == dimension }
        if !fitting.contains(where: { $0.id == unit.id }) { fitting.append(unit) }
        return sorted(fitting)
    }

    /// What a NEW product can be kept in: weight, volume or pieces. A product
    /// in the shed is not kept in hectares.
    static func forNewProduct(_ units: [Unit]) -> [Unit] {
        sorted(units.filter {
            switch dimension(of: $0.key) {
            case .weight, .volume, .count: true
            default: false
            }
        })
    }

    private static func sorted(_ units: [Unit]) -> [Unit] {
        units.sorted { rank($0) < rank($1) }
    }

    private static func rank(_ unit: Unit) -> Int {
        order.firstIndex(of: unit.key.lowercased()) ?? order.count
    }
}

/// A stock figure in words. Quantities have up to four decimals because that
/// is what the column holds: 0,0025 т is 2,5 кг and must not read «0 т».
enum StockText {
    static let noPrice = "без цена"

    static func number(_ value: Decimal) -> String {
        value.formatted(.number.precision(.fractionLength(0...4)).grouping(.automatic).locale(BgDate.locale))
    }

    /// «120 кг».
    static func amount(_ value: Decimal, _ unit: String) -> String { "\(number(value)) \(unit)" }

    /// «0,85 EUR за кг», or «без цена»: a missing price is never 0.
    static func price(_ value: Decimal?, per unit: String) -> String {
        guard let value else { return noPrice }
        let figure = value.formatted(
            .number.precision(.fractionLength(2...4)).grouping(.automatic).locale(BgDate.locale))
        return "\(figure) EUR за \(unit)"
    }
}
