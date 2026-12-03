import Foundation

/// «Разходи» on «Начало» (#715, owner 2026-12-03): this campaign's costs —
/// the total in EUR and per дка, by month and by type.
///
/// ── Nothing new is read ──
///
/// The figures are «Разходи»'s own: `GET /grain/costs/summary`, exact integer
/// cents per (type, month, currency), cut to the campaign here and handed to
/// `CostBreakdown`, which folds the euro's spellings, orders the types and
/// keeps every other currency apart exactly as it does on «Калкулатор». The
/// area is «Калкулатор»'s too: the land its crops occupy, the «Площ» of
/// «Общо за стопанството» (`FarmFigures.areaDca`). Both are read through
/// their own stores, so the two screens share one cache entry each.
///
/// ── The campaign, by month ──
///
/// 1 October to 30 September (`FarmRecordAPI.Campaign`, as «Дневник на
/// стопанството» bounds it). Its edges fall on month edges, so the summary's
/// `YYYY-MM` buckets cut it exactly: no cost is split between two campaigns
/// and none is counted twice. The server buckets an expense's DAY, which it
/// stores as that day's UTC midnight, so a cost of 1 October is October's
/// in either zone.
///
/// ── EUR only ──
///
/// The app is EUR-only (owner, 2026-11-06), the graphs draw EUR, and the
/// total is the EUR total. An older row in another currency is never added
/// in: the block names the currencies it left out (`otherCurrencies`), as
/// «Разходи» does under its graphs.
struct CampaignCosts: Equatable {
    let campaign: FarmRecordAPI.Campaign
    /// The campaign's part of the summary, as «Разходи» draws it.
    let breakdown: CostBreakdown
    /// The calculator's land in дка: nil while it is not known (not read
    /// yet, or the read failed), 0 for a farm with no crops on it.
    let areaDca: Double?

    init(summary: CostSummary, areaDca: Double?, campaign: FarmRecordAPI.Campaign) {
        self.campaign = campaign
        breakdown = CostBreakdown(summary: summary.within(campaign), entries: [])
        self.areaDca = areaDca
    }

    /// The campaign's costs in EUR.
    var euro: CostBreakdown.Total {
        breakdown.totals.first { $0.currency == CostBreakdown.chartCurrency }
            ?? CostBreakdown.Total(currency: CostBreakdown.chartCurrency, minor: 0)
    }

    /// EUR per дка of the calculator's land; nil without land to divide by.
    var perDca: Double? {
        guard let areaDca, areaDca > 0 else { return nil }
        return euro.double / areaDca
    }

    /// The land is known and there is none: say why there is no figure per
    /// дка, rather than leave a gap where one is expected.
    var hasNoLand: Bool { areaDca.map { $0 <= 0 } ?? false }

    /// Nothing recorded in the campaign, in any currency.
    var isEmpty: Bool { breakdown.groups.isEmpty }

    /// The types in EUR, biggest first: the by-type graph's bars, and the
    /// colours' order in both graphs.
    var typeBars: [CostTypeTotalsChart.Bar] {
        breakdown.groups.filter { $0.chartAmount > 0 }.map { .init(category: $0.category, amount: $0.chartAmount) }
    }

    var order: [CostCategory] { breakdown.groups.map(\.category) }

    /// The campaign's twelve months at the phone's midnight, the calendar
    /// `CostBreakdown.month` draws the bars in: the by-month graph's span, so
    /// a month with no costs is a gap rather than missing from the axis.
    func months(in calendar: Calendar = .current) -> ClosedRange<Date>? {
        guard let start = calendar.date(from: DateComponents(year: campaign.startYear, month: 10, day: 1)),
              let end = calendar.date(from: DateComponents(year: campaign.startYear + 1, month: 10, day: 1))
        else { return nil }
        return start...end
    }
}

extension FarmRecordAPI.Campaign {
    /// The campaign a summary month (`YYYY-MM`) falls in: from October a
    /// month is the campaign starting that autumn. nil for anything else.
    static func of(month key: String) -> Self? {
        let parts = key.split(separator: "-")
        guard parts.count == 2, parts[0].count == 4, parts[1].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), (1...12).contains(month)
        else { return nil }
        return Self(startYear: month >= 10 ? year : year - 1)
    }
}

extension CostSummary {
    /// The part of the summary inside one campaign.
    ///
    /// The per-type totals are summed again from the campaign's months: the
    /// server's own `byType` covers every day, and the months are its exact
    /// partition, so the sums agree to the cent with what the server would
    /// send for the same window. The currency is kept as written, as
    /// `CostBreakdown` expects to fold it itself.
    func within(_ campaign: FarmRecordAPI.Campaign) -> CostSummary {
        let months = byTypeAndMonth.filter { FarmRecordAPI.Campaign.of(month: $0.month) == campaign }
        var sums: [TypeKey: Sum] = [:]
        var order: [TypeKey] = []
        for row in months {
            let key = TypeKey(category: row.category, currency: row.currency)
            if sums[key] == nil { order.append(key) }
            sums[key, default: Sum()].minor += row.totalMinor
            sums[key, default: Sum()].count += row.count
        }
        let types = order.compactMap { key in
            sums[key].map { TypeTotal(category: key.category, currency: key.currency, totalMinor: $0.minor, count: $0.count) }
        }
        return CostSummary(byType: types, byTypeAndMonth: months)
    }

    private struct TypeKey: Hashable {
        let category: CostCategory
        let currency: String
    }

    private struct Sum {
        var minor = 0
        var count = 0
    }
}

/// What the block says besides its figures.
enum CampaignCostsWords {
    /// «20,19 EUR на дка», as the agronomic calendar writes its МЗХ costs.
    static func perDca(_ value: Double) -> String {
        "\(Money.text(value, CostBreakdown.chartCurrency)) на дка"
    }

    static let noLand = "Няма засети площи, затова няма сума на дка."

    static func empty(_ campaign: FarmRecordAPI.Campaign) -> String {
        "Няма разходи за кампания \(campaign.startYear)–\(campaign.startYear + 1)."
    }

    /// «Без разходите в BGN.» — the currencies the EUR figures leave out.
    static func without(_ currencies: [String]) -> String? {
        currencies.isEmpty ? nil : "Без разходите в \(currencies.joined(separator: " и "))."
    }
}
