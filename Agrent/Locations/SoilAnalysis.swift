import Foundation

/// «Почвен анализ»: a laboratory's report on one parcel (agri-saas #4012).
///
/// The farm's own figures, as the report gives them and in its units: nothing
/// is converted and nothing is advised from them. The soil the parcel's card
/// estimates from public maps is another thing.
struct SoilAnalysis: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    /// «2026-09-14», the day of the sample.
    let sampledOn: String
    let notes: String?
    let report: SoilReport

    private enum CodingKeys: String, CodingKey { case id, sampledOn, notes }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        sampledOn = try c.decode(String.self, forKey: .sampledOn)
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        // Its fields stand beside these, not under a name of their own.
        report = try SoilReport(from: decoder)
    }

    var day: Date? { BgDate.parseInstantOrDay(sampledOn) }
    var title: String { day.map(BgDate.full) ?? sampledOn }
}

/// What the laboratory says, without whose record it is: a saved analysis has
/// it, and so has a paper that has just been read.
struct SoilReport: Decodable, Equatable, Sendable {
    let laboratory: String?
    let depthFromCm: Int?
    let depthToCm: Int?
    let phWater: WireDecimal?
    let phKcl: WireDecimal?
    let humusPct: WireDecimal?
    let mineralNitrogen: WireDecimal?
    let totalNitrogenPct: WireDecimal?
    let phosphorus: WireDecimal?
    let phosphorusUnit: String?
    let potassium: WireDecimal?
    let potassiumUnit: String?

    /// What is measured, in the order a report has it and the website shows it.
    enum Value: String, CaseIterable, Sendable {
        case phWater, phKcl, humusPct, mineralNitrogen, totalNitrogenPct, phosphorus, potassium

        var label: String {
            switch self {
            case .phWater: "pH във вода"
            case .phKcl: "pH в KCl"
            case .humusPct: "Хумус, %"
            case .mineralNitrogen: "Минерален азот, mg/kg"
            case .totalNitrogenPct: "Общ азот, %"
            case .phosphorus: "Фосфор"
            case .potassium: "Калий"
            }
        }

        /// VoiceOver spells a formula letter by letter, or skips it.
        var spoken: String {
            switch self {
            case .phWater: "пе ха във вода"
            case .phKcl: "пе ха в калиев хлорид"
            case .humusPct: "Хумус, процента"
            case .mineralNitrogen: "Минерален азот, милиграма на килограм"
            case .totalNitrogenPct: "Общ азот, процента"
            case .phosphorus: "Фосфор"
            case .potassium: "Калий"
            }
        }

        /// What can be a measurement of a field: the server's own bounds.
        var bounds: ClosedRange<Decimal> {
            switch self {
            case .phWater, .phKcl: 2...12
            case .humusPct: 0...100
            case .mineralNitrogen: 0...5000
            case .totalNitrogenPct: 0...10
            case .phosphorus, .potassium: 0...20000
            }
        }

        /// The units a report may give it in; empty when it has one only.
        var units: [Unit] {
            switch self {
            case .phosphorus: [.p2o5Per100g, .p2o5PerKg, .pPerKg]
            case .potassium: [.k2oPer100g, .k2oPerKg, .kPerKg]
            default: []
            }
        }
    }

    /// Kept beside its number: the same number in another one is another amount.
    enum Unit: String, Sendable {
        case p2o5Per100g = "P2O5_MG_100G", p2o5PerKg = "P2O5_MG_KG", pPerKg = "P_MG_KG"
        case k2oPer100g = "K2O_MG_100G", k2oPerKg = "K2O_MG_KG", kPerKg = "K_MG_KG"

        var label: String {
            switch self {
            case .p2o5Per100g: "P₂O₅, mg/100 g"
            case .p2o5PerKg: "P₂O₅, mg/kg"
            case .pPerKg: "P, mg/kg"
            case .k2oPer100g: "K₂O, mg/100 g"
            case .k2oPerKg: "K₂O, mg/kg"
            case .kPerKg: "K, mg/kg"
            }
        }

        var spoken: String {
            switch self {
            case .p2o5Per100g: "двуфосфорен петоокис, милиграма на 100 грама"
            case .p2o5PerKg: "двуфосфорен петоокис, милиграма на килограм"
            case .pPerKg: "чист фосфор, милиграма на килограм"
            case .k2oPer100g: "двукалиев окис, милиграма на 100 грама"
            case .k2oPerKg: "двукалиев окис, милиграма на килограм"
            case .kPerKg: "чист калий, милиграма на килограм"
            }
        }
    }

    func value(_ value: Value) -> Decimal? {
        switch value {
        case .phWater: phWater?.value
        case .phKcl: phKcl?.value
        case .humusPct: humusPct?.value
        case .mineralNitrogen: mineralNitrogen?.value
        case .totalNitrogenPct: totalNitrogenPct?.value
        case .phosphorus: phosphorus?.value
        case .potassium: potassium?.value
        }
    }

    func unit(of value: Value) -> Unit? {
        switch value {
        case .phosphorus: phosphorusUnit.flatMap(Unit.init(rawValue:))
        case .potassium: potassiumUnit.flatMap(Unit.init(rawValue:))
        default: nil
        }
    }

    /// «Лаборатория · 0–30 см», of what is there.
    var origin: [String] {
        [laboratory?.recorded, depthFromCm.flatMap { from in depthToCm.map { "\(from)–\($0) см" } }].compactMap(\.self)
    }

    struct Figure: Equatable, Identifiable, Sendable {
        let label: String
        let text: String
        let spoken: String
        var id: String { label }
    }

    /// Only what was measured.
    var figures: [Figure] {
        Value.allCases.compactMap { kind in
            guard let number = value(kind) else { return nil }
            let unit = unit(of: kind), text = Self.text(number)
            return Figure(label: unit.map { "\(kind.label) (\($0.label))" } ?? kind.label, text: text,
                          spoken: A11y.sentence([kind.spoken, text, unit?.spoken]))
        }
    }

    /// With a comma and up to three decimals, which is what the server keeps.
    static func text(_ number: Decimal) -> String {
        number.formatted(.number.precision(.fractionLength(0...3)).grouping(.never).locale(BgDate.locale))
    }
}

/// What the form holds, and what it sends.
struct SoilAnalysisDraft: Equatable {
    var day: Date
    var laboratory = ""
    var from = ""
    var to = ""
    var values: [SoilReport.Value: String] = [:]
    var units: [SoilReport.Value: SoilReport.Unit] = [:]
    var notes = ""

    /// The server's bounds for the words.
    static let maxLaboratory = 120, maxNotes = 2000, maxDepth = 300

    init(day: Date = .now) { self.day = day }

    init(_ saved: SoilAnalysis) {
        self.init(day: saved.day ?? .now)
        fill(saved.report)
        notes = saved.notes ?? ""
    }

    /// What a paper says, in the place of what was typed. The note stays: it is
    /// the person's own.
    mutating func fill(_ saved: SoilReport) {
        laboratory = saved.laboratory ?? ""
        from = saved.depthFromCm.map(String.init) ?? ""
        to = saved.depthToCm.map(String.init) ?? ""
        for kind in SoilReport.Value.allCases {
            values[kind] = saved.value(kind).map(SoilReport.text)
            units[kind] = saved.unit(of: kind)
        }
    }

    private func typed(_ kind: SoilReport.Value) -> String {
        (values[kind] ?? "").trimmingCharacters(in: .whitespaces)
    }

    func number(_ kind: SoilReport.Value) -> Decimal? { WireDecimal.typed(typed(kind)) }

    private var isDepthRight: Bool {
        let ends = [from, to].map { $0.trimmingCharacters(in: .whitespaces) }
        if ends.allSatisfy(\.isEmpty) { return true }
        guard let from = Int(ends[0]), let to = Int(ends[1]) else { return false }
        return from >= 0 && from < to && to <= Self.maxDepth
    }

    /// The first thing in the way of «Запази», in the form's order.
    var problem: String? {
        guard isDepthRight else { return "Дълбочината е от и до, в сантиметри, най-много \(Self.maxDepth)." }
        for kind in SoilReport.Value.allCases where !typed(kind).isEmpty {
            guard let number = number(kind), kind.bounds.contains(number) else {
                let bounds = kind.bounds
                return "\(kind.label): число между \(SoilReport.text(bounds.lowerBound)) и \(SoilReport.text(bounds.upperBound))."
            }
            if !kind.units.isEmpty, units[kind] == nil {
                return "\(kind.label): изберете мярката, както е в протокола."
            }
        }
        if SoilReport.Value.allCases.allSatisfy({ typed($0).isEmpty }) { return "Въведете поне една стойност." }
        return nil
    }

    var body: SoilAnalysisBody { SoilAnalysisBody(self) }
}

/// The whole record, with `null` for what is empty: a correction then empties
/// what the person emptied, and a new one says what was not measured.
struct SoilAnalysisBody: Encodable, Equatable, Sendable {
    private let day: String
    private let laboratory: String?
    private let from: Int?
    private let to: Int?
    private let numbers: [SoilReport.Value: Decimal]
    private let units: [SoilReport.Value: SoilReport.Unit]
    private let notes: String?

    init(_ draft: SoilAnalysisDraft) {
        day = BgDate.isoDay(draft.day)
        laboratory = draft.laboratory.trimmingCharacters(in: .whitespacesAndNewlines).recorded
        from = Int(draft.from.trimmingCharacters(in: .whitespaces))
        to = Int(draft.to.trimmingCharacters(in: .whitespaces))
        numbers = Dictionary(uniqueKeysWithValues: SoilReport.Value.allCases.compactMap { kind in
            draft.number(kind).map { (kind, $0) }
        })
        units = draft.units
        notes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines).recorded
    }

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(_ name: String) { stringValue = name }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(day, forKey: Key("sampledOn"))
        try c.encode(laboratory, forKey: Key("laboratory"))
        try c.encode(from, forKey: Key("depthFromCm"))
        try c.encode(to, forKey: Key("depthToCm"))
        for kind in SoilReport.Value.allCases {
            try c.encode(numbers[kind], forKey: Key(kind.rawValue))
            guard !kind.units.isEmpty else { continue }
            try c.encode(numbers[kind] == nil ? nil : units[kind]?.rawValue, forKey: Key("\(kind.rawValue)Unit"))
        }
        try c.encode(notes, forKey: Key("notes"))
    }
}
