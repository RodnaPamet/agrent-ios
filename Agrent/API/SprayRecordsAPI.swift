import Foundation

/// «Дневник (Excel)»: the year's sprayings as Regulation (EU) 2023/564 asks
/// for them, electronic and readable by a computer (agri-saas #4141, owner
/// 2027-01-01). The server counts them, says what is missing from which, and
/// makes the file: one row for each product and field. The diary's PDF stays.
enum SprayRecordsAPI {
    static func path(_ year: Int) -> String { "\(FarmPath.root)/reports/spray-records?year=\(year)" }
    static func filePath(_ year: Int) -> String { path(year) + "&format=csv" }

    struct Summary: Decodable, Equatable, Sendable {
        let year: Int
        let records: Int
        let incomplete: [Incomplete]
    }

    struct Incomplete: Decodable, Equatable, Sendable {
        /// The farm's day, `2026-12-11`.
        let day: String
        let productName: String
        let field: String?
        /// Codes; one a later server adds is left out of the words.
        let missing: [String]
    }

    /// This year and the two before it. In January the one that ended comes
    /// first: its records are due by the 31st.
    static func years(now: Date = Date(), calendar: Calendar = FarmRecordAPI.farmCalendar) -> (offered: [Int], first: Int) {
        let parts = calendar.dateComponents([.year, .month], from: now)
        let year = parts.year ?? 2027
        return ([year, year - 1, year - 2], parts.month == 1 ? year - 1 : year)
    }

    static func summary(_ year: Int) async throws -> Summary {
        try await APIClient.shared.get(path(year), as: Summary.self)
    }

    enum Failure: Error { case notAFile }

    /// The file, for the share sheet. Removed with the packs (`ExportsAPI.removeKept`).
    static func download(_ year: Int) async throws -> URL {
        let (data, served) = try await APIClient.shared.getForDocument(filePath(year))
        return try ExportsAPI.keepFile(checked(data), named: served ?? "dnevnik-\(year).csv")
    }

    /// One spraying's rows of that file (agri-saas #4146), from its entry.
    static func treatmentPath(_ handle: String) -> String {
        "\(FarmPath.root)/journal/treatments/\(URLEscape.segment(handle))/spray-record"
    }

    static func download(treatment handle: String) async throws -> URL {
        let (data, served) = try await APIClient.shared.getForDocument(treatmentPath(handle))
        return try ExportsAPI.keepFile(checked(data), named: served ?? "dnevnik.csv")
    }

    /// The mark every file of the server's begins with, which tells Excel the
    /// text is UTF-8. Without it, this is a proxy's page and not the records.
    static func checked(_ data: Data) throws -> Data {
        guard data.starts(with: [0xEF, 0xBB, 0xBF]) else { throw Failure.notAFile }
        return data
    }
}
