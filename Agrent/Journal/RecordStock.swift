import SwiftUI

/// What the store did for a diary record (#906; agri-saas #3889), read with
/// the record's progress: what came off it, and what is missing.
struct RecordStock: Decodable, Equatable, Sendable {
    struct Unit: Decodable, Equatable, Sendable {
        let key: String
        let symbol: String

        var word: String {
            let word = StockUnits.word(key)
            return word == key ? symbol : word
        }
    }
    struct Used: Decodable, Equatable, Sendable {
        let quantity: Double
        let unit: Unit
    }
    struct Lot: Decodable, Equatable, Sendable {
        let lotCode: String
        let quantity: Double
        let unit: Unit
        /// The delivery has a price, and so the use has a cost.
        let priced: Bool
    }

    let status: String
    let used: Used?
    let lots: [Lot]
    /// With `SHORT`: how far below zero the product is now.
    let shortBy: Double?

    /// One line per lot it came from.
    var taken: [String] {
        lots.map { "\(Self.amount($0.quantity, $0.unit)) от партида \($0.lotCode)" }
    }

    /// Why less came off than was used, or nothing. nil when all is well, when
    /// the farm does not deduct, and for a word this build does not know: the
    /// screen would have nothing true to say.
    var problem: String? { Self.problem(status, shortBy: shortBy, unit: used?.unit) }

    /// The same words before it is saved (`StockUsePreview`) and after.
    static func problem(_ status: String, shortBy: Double?, unit: Unit?) -> String? {
        switch status {
        case "SHORT":
            guard let shortBy, let unit else { return "В склада не достига от този продукт." }
            return "В склада не достигат \(amount(shortBy, unit)). Запишете доставката, ако липсва."
        case "NO_STOCK": return "Този продукт го няма в склада."
        case "UNIT_MISMATCH": return "Мярката не съвпада с тази в склада."
        case "NO_QUANTITY": return "Няма доза или площ, затова складът не се промени."
        case "FAILED": return "Складът не беше намален. Коригирайте записа, за да опита отново."
        case "BEFORE_START": return "Работата е преди началния ден на склада."
        default: return nil
        }
    }

    var hasUnpricedLot: Bool { lots.contains { !$0.priced } }
    var saysSomething: Bool { !lots.isEmpty || problem != nil }

    static func amount(_ value: Double, _ unit: Unit) -> String {
        StockText.number(Decimal(value)) + StockText.space + unit.word
    }
}

/// «Склад» on a diary record's page.
struct RecordStockSection: View {
    let stock: RecordStock

    var body: some View {
        FormSection("Склад") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(stock.taken, id: \.self) { Text($0) }
                if let problem = stock.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Palette.warning)
                }
                if stock.hasUnpricedLot {
                    Text("Партидата няма цена, затова не влиза в разхода.").font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
