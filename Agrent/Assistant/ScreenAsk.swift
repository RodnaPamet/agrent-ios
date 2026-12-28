import Foundation
import Observation

/// The filters the assistant opened a screen with (#909): «покажи
/// просрочените задачи» opens «Задачи» on the overdue ones.
///
/// A list is a tab's own state, so the router cannot hand it a filter: the
/// words wait here, are taken once by the screen they are for, and end with
/// the farm and the session (`SessionReset`). `TrendsFocus` does the same for
/// a crop's price.
///
/// What a screen cannot filter by is said beside the page's button
/// (`leavesOut`), never dropped in silence: a list that looks filtered and is
/// not is a wrong answer.
@Observable
@MainActor
final class ScreenAsk {
    static let shared = ScreenAsk()

    struct Asked: Equatable, Sendable {
        let surface: AppSurface
        let params: [String: String]
    }

    private(set) var pending: Asked?

    /// Kept only when there is something to filter by: «отвори дневника»
    /// leaves the diary as the person had it.
    func request(_ params: [String: String], on surface: AppSurface) {
        let known = params.filter { Self.filters[surface]?.contains($0.key) == true }
        // «Тенденции» turns to a crop by itself, as from a price on «Дом».
        if surface == .trends {
            if let crop = known["crop"].flatMap(ChartableCommodity.init(rawValue:)) { TrendsFocus.shared.request(crop) }
            return
        }
        pending = known.isEmpty ? nil : Asked(surface: surface, params: known)
    }

    /// The filters asked for on this screen, once.
    func take(for surface: AppSurface) -> [String: String]? {
        guard let asked = pending, asked.surface == surface else { return nil }
        pending = nil
        return asked.params
    }

    func reset() {
        pending = nil
    }

    /// What each screen can filter by, in the server's names.
    nonisolated static let filters: [AppSurface: Set<String>] = [
        .journal: ["recordType", "crop", "from", "to"],
        .tasks: ["taskStatus", "due"],
        .calculator: ["costCategory"],
        .exchange: ["crop", "region"],
        .trends: ["crop"],
        .news: ["words"],
    ]

    /// Some of the page's filters are ones this screen does not have. A
    /// record's own page is not a list: its words found the record.
    ///
    /// A mechanisator's one screen shows all of their tasks and filters by
    /// nothing (#915): it says so itself when it was asked to.
    nonisolated static func leavesOut(_ target: AssistantScreenTarget, onOneScreen: Bool = false) -> Bool {
        guard target.id == nil, !target.params.isEmpty else { return false }
        if onOneScreen { return true }
        guard case .surface(let surface)? = target.opening else { return true }
        return !Set(target.params.keys).isSubset(of: filters[surface] ?? [])
    }
}

extension JournalFilter {
    /// The diary's filter for what was asked.
    ///
    /// `crops` are the farm's own spellings, which is what the server
    /// compares with: the assistant names a crop by its catalogue slug. A
    /// crop no parcel has is asked for as it is, and finds nothing; nil
    /// `crops` (they could not all be read) leaves the crop out instead,
    /// because "no records" would be a guess.
    ///
    /// A period with one side ends today, or begins before any record.
    init(asked: [String: String], crops: [Crop]?, now: Date = Date(), calendar: Calendar = .current) {
        self.init(now: now, calendar: calendar)
        let from = asked["from"].flatMap { Self.day($0, calendar) }, to = asked["to"].flatMap { Self.day($0, calendar) }
        if from != nil || to != nil {
            let today = calendar.startOfDay(for: now)
            period = .custom
            customFrom = from ?? min(to ?? today, calendar.date(from: DateComponents(year: 2000, month: 1, day: 1)) ?? today)
            customTo = to ?? max(from ?? today, today)
        }
        type = asked["recordType"].flatMap(LogEntryType.init(rawValue:)).flatMap { $0 == .unknown ? nil : $0 }
        if let slug = asked["crop"], let label = CommodityName.canonical(slug), let crops {
            crop = crops.first { $0.label == label } ?? Crop(label: label, values: [slug])
        }
    }

    /// «2026-11-01» as that day here; nil for a day that is none.
    private static func day(_ key: String, _ calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let day = DateComponents(calendar: calendar, year: parts[0], month: parts[1], day: parts[2])
        return day.isValidDate ? day.date : nil
    }
}
