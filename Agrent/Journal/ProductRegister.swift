import Observation
import SwiftUI

/// The БАБХ register of authorised products on a spraying's form (agri-saas
/// #4037; owner, 2026-12-27): its names under the field while one is typed, and a
/// warning on «Проверка» of what does not agree. No dose is ever offered.
struct RegisterProduct: Decodable, Equatable, Sendable, Identifiable {
    let name: String
    /// «01234-ПРЗ-1».
    let number: String
    var id: String { name }

    /// From the third letter, and new with every next one. Those that begin with
    /// it, then those with a word that does, then those that hold it.
    static func hints(for typed: String, in products: [RegisterProduct], limit: Int = 8) -> [RegisterProduct] {
        let key = key(typed)
        guard key.count >= 3 else { return [] }
        func rank(_ name: String) -> Int? {
            if self.key(name).hasPrefix(key) { return 0 }
            let words = name.split(separator: " ")
            if words.indices.contains(where: { self.key(words[$0...].joined()).hasPrefix(key) }) { return 1 }
            return self.key(name).contains(key) ? 2 : nil
        }
        return products
            .compactMap { product in rank(product.name).map { (rank: $0, product: product) } }
            .sorted { ($0.rank, $0.product.name) < ($1.rank, $1.product.name) }
            .prefix(limit).map(\.product)
    }

    /// Without its case, its spaces and the Latin letters typed for Cyrillic ones,
    /// as the server compares (`productKey`).
    static func key(_ name: String) -> String {
        String(name.uppercased().filter { $0.isLetter || $0.isNumber }.map { lookalikes[$0] ?? $0 })
    }

    private static let lookalikes: [Character: Character] = [
        "A": "А", "B": "В", "C": "С", "E": "Е", "H": "Н", "K": "К", "M": "М", "O": "О", "P": "Р", "T": "Т", "X": "Х", "Y": "У",
    ]
}

/// The register's names, read once and kept: a field has no signal.
@MainActor
@Observable
final class RegisterProductsStore {
    private(set) var products: [RegisterProduct] = []

    struct Answer: Decodable, Equatable, Sendable { let products: [RegisterProduct] }

    func load() async {
        guard products.isEmpty else { return }
        await CachedResource.loadShowingCacheFirst(ProductRegisterAPI.productsPath) { data in
            try await APIClient.shared.decode(data, as: Answer.self)
        } publish: { [weak self] in
            // Without it the field works as it always has.
            if let answer = $0.value { self?.products = answer.products }
        }
    }
}

enum ProductRegisterAPI {
    static var productsPath: String { "\(FarmPath.root)/journal/register-products" }
    static var checkPath: String { "\(FarmPath.root)/journal/register-check" }
}

/// One row of names under the field. It never wraps: more scroll sideways.
struct RegisterHintsRow: View {
    let hints: [RegisterProduct]
    let onPick: (RegisterProduct) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(hints) { product in
                    Button(product.name) { onPick(product) }
                        .buttonStyle(.bordered)
                        .lineLimit(1)
                        .accessibilityHint("Попълва продукта и разрешението му от регистъра на БАБХ")
                }
            }
        }
        .scrollIndicators(.hidden)
        .accessibilityIdentifier("treatment.registerHints")
    }
}

/// What of a spraying does not agree with the register.
struct RegisterCheck: Decodable, Equatable, Sendable {
    /// `YYYY-MM-DD`, the day of the register. nil: nothing was checked.
    let registerOf: String?
    let findings: [Finding]

    struct Finding: Decodable, Equatable, Sendable {
        let code: String
        var number: String? = nil
        var crop: String? = nil
        var crops: [String]? = nil
        var limit: Double? = nil
        /// `Unit.key`, the unit `limit` is in.
        var unit: String? = nil
        var days: Int? = nil
    }

    /// The website's sentences. One this build does not know is left out, never shown as a code.
    func lines(doseUnit: String?) -> [String] { Self.sentences(findings, doseUnit: doseUnit) }

    private static let unitSymbols = [
        "l-per-ha": "л/ха", "ml-per-ha": "мл/ха", "kg-per-ha": "кг/ха", "g-per-ha": "г/ха",
        "l-per-dca": "л/дка", "ml-per-dca": "мл/дка", "kg-per-dca": "кг/дка", "g-per-dca": "г/дка",
    ]

    /// `doseUnit`: the form's own word for the unit; without it, the server's key is read.
    static func sentences(_ findings: [Finding], doseUnit: String? = nil) -> [String] {
        findings.compactMap { finding in
            switch finding.code {
            case "NUMBER_NOT_FOUND":
                finding.number.map { "№ \($0) не е сред разрешените продукти. Проверете номера." }
            case "NOT_ACTIVE":
                "Разрешението на продукта не е активно."
            case "OTHER_CROPS":
                finding.crop.flatMap { crop in finding.crops.map {
                    "Продуктът е разрешен за: \($0.joined(separator: ", ")). Културата „\(crop)“ не е сред тях."
                } }
            case "DOSE_ABOVE", "DOSE_BELOW":
                finding.limit.flatMap { limit in (doseUnit ?? finding.unit.flatMap { unitSymbols[$0] }).map { unit in
                    "\(finding.code == "DOSE_ABOVE" ? "Най-високата" : "Най-ниската") разрешена доза за културата е \(Num.text(limit)) \(unit)."
                } }
            case "PERIOD_SHORTER":
                finding.days.map { "Карантинният срок за културата е \(Plural.bg($0, "ден", "дни"))." }
            default: nil
            }
        }
    }

    var asOf: String {
        let day = registerOf.flatMap(BgDate.parseISODay).map(BgDate.fullEndingSentence) ?? ""
        return "По регистъра от \(day) Записът може да се направи и така."
    }
}

/// The spraying to compare, or nil when there is nothing to ask.
struct SprayInRegister: Hashable, Sendable {
    let path: String

    /// `itemID`: a product the farm has, whose number the server knows.
    init?(itemID: String?, product: String, number: String?, crop: String?, dose: Decimal, unitKey: String?, periodDays: Int?) {
        guard !product.isEmpty, let crop, !crop.isEmpty else { return nil }
        var query = itemID.map { "itemId=\(URLEscape.queryValue($0))" } ?? "product=\(URLEscape.queryValue(product))"
        query += "&crop=\(URLEscape.queryValue(crop))"
        if itemID == nil, let number, !number.isEmpty { query += "&number=\(URLEscape.queryValue(number))" }
        if dose > 0, let unitKey { query += "&dose=\(dose.description)&unit=\(URLEscape.queryValue(unitKey))" }
        if let periodDays { query += "&periodDays=\(periodDays)" }
        path = ProductRegisterAPI.checkPath + "?" + query
    }
}

/// The warning on «Проверка». Nothing when all agrees or the register is not
/// clear: a row that always says something is not read.
struct RegisterCheckSection: View {
    let check: RegisterCheck?
    let doseUnit: String?

    var body: some View {
        if let check, check.registerOf != nil, case let lines = check.lines(doseUnit: doseUnit), !lines.isEmpty {
            Section {
                ForEach(lines, id: \.self) { line in
                    Label(line, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Palette.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                SectionHeader("Регистър на БАБХ")
            } footer: {
                SectionFooter(check.asOf)
            }
        }
    }
}
