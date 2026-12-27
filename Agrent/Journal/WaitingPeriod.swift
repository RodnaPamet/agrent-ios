import SwiftUI

/// Which sprays stand in the way of a harvest (agri-saas #4036; owner,
/// 2026-12-27): the server's rule over the recorded treatments. A warning, and
/// saving is never stopped for it: the harvest has often happened already.
struct WaitingPeriods: Decodable, Equatable, Sendable {
    /// `YYYY-MM-DD`: the first day every parcel asked about may be harvested, as
    /// far as is recorded. nil when nothing is waiting.
    let harvestFrom: String?
    let waiting: [Spray]
    /// Sprayed lately with no period recorded. Said; it is not permission.
    let unknown: [Spray]

    struct Spray: Decodable, Equatable, Sendable {
        let product: String
        let sprayedOn: String
        let periodDays: Int?
        let harvestFrom: String?
        let parcels: [Field]
    }

    struct Field: Decodable, Equatable, Sendable {
        let id: String
        let name: String
    }

    /// The answers for one harvest asked in parts.
    init(joining parts: [WaitingPeriods]) {
        waiting = parts.flatMap(\.waiting)
        unknown = parts.flatMap(\.unknown)
        harvestFrom = parts.compactMap(\.harvestFrom).max()
    }

    var saysSomething: Bool { !waiting.isEmpty || !unknown.isEmpty }

    var title: String {
        guard let day = Self.dayEnding(harvestFrom) else { return "Няма записан карантинен срок" }
        return "Карантинният срок не е изтекъл. Прибиране от \(day)"
    }

    var lines: [String] { (waiting + unknown).map(Self.line) }

    static let stillSaves = "Записът може да се направи и сега."

    private static func line(_ spray: Spray) -> String {
        let sprayed = "\(spray.product), пръскано на \(day(spray.sprayedOn) ?? spray.sprayedOn)"
        let parcels = "Парцели: \(spray.parcels.map(\.name).joined(separator: ", "))."
        guard let days = spray.periodDays, let from = dayEnding(spray.harvestFrom) else {
            return "\(sprayed), е без записан карантинен срок. Проверете етикета. \(parcels)"
        }
        return "\(sprayed): \(Plural.bg(days, "ден", "дни")) карантинен срок, може да се прибира от \(from) \(parcels)"
    }

    /// Closing its sentence: the year's «г.» is the full stop.
    private static func dayEnding(_ iso: String?) -> String? { iso.flatMap(BgDate.parseISODay).map(BgDate.fullEndingSentence) }
    private static func day(_ iso: String?) -> String? { iso.flatMap(BgDate.parseISODay).map(BgDate.full) }
}

/// The harvest asked about: its parcels and its day.
struct PlannedHarvest: Hashable, Sendable {
    let parcelIDs: [String]
    let day: Date

    init?(parcels: some Collection<String>, day: Date) {
        guard !parcels.isEmpty else { return nil }
        parcelIDs = parcels.sorted()
        self.day = day
    }

    /// The server takes 200 at a time, and a cut would hide a spray.
    static let atOnce = 150

    var paths: [String] {
        stride(from: 0, to: parcelIDs.count, by: Self.atOnce).map { start in
            let part = parcelIDs[start ..< min(start + Self.atOnce, parcelIDs.count)]
            return WaitingPeriodAPI.path + "?parcelIds=\(URLEscape.queryValue(part.joined(separator: ",")))&day=\(BgDate.isoDay(day))"
        }
    }

    /// nil without an answer to every part: a warning half known reads as whole.
    func read() async -> WaitingPeriods? {
        var parts: [WaitingPeriods] = []
        for path in paths {
            guard let part = try? await APIClient.shared.get(path, as: WaitingPeriods.self) else { return nil }
            parts.append(part)
        }
        return WaitingPeriods(joining: parts)
    }
}

enum WaitingPeriodAPI {
    static var path: String { "\(FarmPath.root)/journal/waiting-period" }
}

/// The warning's rows. Nothing without an answer: a record is kept without a
/// signal too, so it is never waited for. The screen reads it: rows that show
/// nothing yet would never start a read of their own.
struct WaitingPeriodSection: View {
    let periods: WaitingPeriods?

    var body: some View {
        if let periods, periods.saysSomething {
            Section {
                Label(periods.title, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Palette.warning)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("waitingPeriod.title")
                ForEach(periods.lines, id: \.self) { line in
                    Text(line).fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                SectionHeader("Карантинен срок")
            } footer: {
                SectionFooter(WaitingPeriods.stillSaves)
            }
        }
    }
}
