import Foundation

/// «Полета по землища» (agrent-ios #807; owner 2026-12-20/21):
/// `GET /api/t/{slug}/reports/fields-by-district?year=` (agri-saas #3689) —
/// the farm's fields by землище for one harvest year, and the sown area per
/// year. Read, never written: the crops come from each field's «История».
enum FieldsReportAPI {
    static func path(year: Int?) -> String {
        let base = "\(FarmPath.root)/reports/fields-by-district"
        return year.map { "\(base)?year=\($0)" } ?? base
    }

    static func load(year: Int?) async throws -> FieldsByDistrict {
        try await APIClient.shared.get(path(year: year), as: FieldsByDistrict.self)
    }
}

/// The report. Read leniently: an odd field or землище costs itself, not the
/// screen.
struct FieldsByDistrict: Decodable, Equatable, Sendable {
    struct Field: Decodable, Equatable, Sendable, Identifiable {
        let id: String
        let locationId: String
        let name: String
        let displayName: String?
        let areaHa: Double?
        let locality: String?
        let crops: [String]
        /// `season` — the year's «История» record; `current` — today's crop,
        /// for the current year with no record; nil — no crop known.
        let cropSource: String?

        /// The field's own name first, as the field list shows it.
        var title: String { displayName?.recorded ?? name }
    }

    struct District: Decodable, Equatable, Sendable, Identifiable {
        let ekatte: String?
        let name: String?
        let areaHa: Double
        let fields: [Field]

        var id: String { ekatte ?? name ?? "" }

        /// «Синтетично (99871)», «Землище 99871», or «Без землище».
        var title: String {
            if let name = name?.recorded { return name }
            if let ekatte { return "Землище \(ekatte)" }
            return "Без землище"
        }

        private enum Keys: String, CodingKey { case ekatte, name, areaHa, fields }

        init(ekatte: String?, name: String?, areaHa: Double, fields: [Field]) {
            self.ekatte = ekatte
            self.name = name
            self.areaHa = areaHa
            self.fields = fields
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            ekatte = try? c.decodeIfPresent(String.self, forKey: .ekatte)
            name = try? c.decodeIfPresent(String.self, forKey: .name)
            areaHa = (try? c.decodeIfPresent(Double.self, forKey: .areaHa)) ?? 0
            fields = ((try? c.decodeIfPresent([Lenient<Field>].self, forKey: .fields)) ?? []).compactMap(\.value)
        }
    }

    struct YearArea: Decodable, Equatable, Sendable, Identifiable {
        struct Crop: Decodable, Equatable, Sendable {
            let crop: String
            let areaHa: Double
        }
        let year: Int
        let areaHa: Double
        let crops: [Crop]
        var id: Int { year }
    }

    let year: Int
    let currentYear: Int
    let years: [Int]
    let districts: [District]
    let areasByYear: [YearArea]
    let truncated: Bool

    private enum Keys: String, CodingKey { case year, currentYear, years, districts, areasByYear, truncated }

    init(year: Int, currentYear: Int, years: [Int], districts: [District], areasByYear: [YearArea],
         truncated: Bool = false) {
        self.year = year
        self.currentYear = currentYear
        self.years = years
        self.districts = districts
        self.areasByYear = areasByYear
        self.truncated = truncated
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        year = try c.decode(Int.self, forKey: .year)
        currentYear = (try? c.decodeIfPresent(Int.self, forKey: .currentYear)) ?? year
        years = (try? c.decodeIfPresent([Int].self, forKey: .years)) ?? [year]
        districts = ((try? c.decodeIfPresent([Lenient<District>].self, forKey: .districts)) ?? []).compactMap(\.value)
        areasByYear = ((try? c.decodeIfPresent([Lenient<YearArea>].self, forKey: .areasByYear)) ?? []).compactMap(\.value)
        truncated = (try? c.decodeIfPresent(Bool.self, forKey: .truncated)) ?? false
    }
}

/// One element, or nothing when it does not read.
private struct Lenient<T: Decodable & Sendable>: Decodable, Sendable {
    let value: T?
    init(from decoder: any Decoder) throws { value = try? T(from: decoder) }
}
