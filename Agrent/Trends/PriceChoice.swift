import Foundation

/// Which price stands for a crop: the web's rule, line for line (agri-saas
/// `src/lib/market/price-choice.ts`), so the phone, the website and the
/// calculator never quote two prices for one crop on one day.
///
/// The owner's order:
///
/// 1. **ZarnoBorsa's Bulgarian EXW**, while it is at most seven days old
///    (2026-12-26: every page chooses ZarnoBorsa first).
/// 2. **Agrent's typed price**, until it is cleared (the same day: second).
/// 3. **The best feed**: a current price before an old one, then ZarnoBorsa,
///    МЗХ, EC, Alpha Vantage.
///
/// The age is taken against the payload's own `generatedAt`, never the
/// phone's clock: see `Staleness`.
enum PriceChoice {
    /// Days a source's newest price stays current, and its place among the
    /// feeds. ZarnoBorsa quotes every trading day, so a week without a price
    /// is a stopped feed; МЗХ and EC publish weekly and a fortnight behind.
    private static let feeds: [(source: String, days: Int)] = [
        (PriceSeries.zarnoborsaSource, 7), (PriceSeries.mzhSource, 21), (SeriesSource.ecSource, 21), ("alpha-vantage", 7),
    ]

    private static func rank(_ series: PriceSeries) -> Int? { feeds.firstIndex { $0.source == series.source } }

    private static func observed(_ series: PriceSeries) -> String {
        series.lastObservedAt ?? series.points.last?.date ?? ""
    }

    static func isCurrent(_ series: PriceSeries, asOf now: Date) -> Bool {
        guard let rank = rank(series),
              let age = Staleness.days(generatedAt: now, lastObservedAt: observed(series)) else { return false }
        return age <= feeds[rank].days
    }

    /// A Bulgarian price per tonne from a feed. МЗХ's unit may be a bare `t`.
    /// Never ZarnoBorsa's FOB: that is what a buyer pays at Varna.
    private static func isFarmersPrice(_ series: PriceSeries) -> Bool {
        return rank(series) != nil && series.region == "BG" && perTonne(series)
            && (!series.isZarnoBorsa || series.stage == "EXW")
    }

    /// Nil when nothing is typed and no feed quotes the commodity per tonne in
    /// Bulgaria: diesel, urea, a crop only the EU average covers.
    static func choose(_ series: [PriceSeries], asOf now: Date) -> PriceSeries? {
        let withPoints = series.filter { !$0.points.isEmpty }
        let feed = bestFeed(withPoints.filter(isFarmersPrice), asOf: now)
        if let feed, feed.isZarnoBorsa, isCurrent(feed, asOf: now) { return feed }
        return withPoints.first(where: \.isPlatformPrice) ?? feed
    }

    /// The Bulgarian sources a crop's curve goes on with before the one that
    /// leads it has any price: one of each other source, in the order above.
    /// None for diesel, urea, or a price from elsewhere.
    static func older(than lead: PriceSeries, in series: [PriceSeries]) -> [PriceSeries] {
        guard lead.region == "BG", perTonne(lead) else { return [] }
        return feeds.map(\.source).filter { $0 != lead.source }.compactMap { source in
            series.filter { $0.source == source && $0.currency == lead.currency && !$0.points.isEmpty && isFarmersPrice($0) }
                .min { left, right in
                    let ln = standsForTheCountry(left), rn = standsForTheCountry(right)
                    if ln != rn { return ln }
                    if left.points.count != right.points.count { return left.points.count > right.points.count }
                    return left.id < right.id
                }
        }
    }

    private static func perTonne(_ series: PriceSeries) -> Bool {
        series.unit.trimmingCharacters(in: .whitespaces).lowercased().split(separator: "/").last == "t"
    }

    /// The best within each source, then the best of those: as one comparison
    /// the order is not transitive, and the server's row order would decide.
    private static func bestFeed(_ series: [PriceSeries], asOf now: Date) -> PriceSeries? {
        let winners = Dictionary(grouping: series, by: \.source).values.compactMap { rows in
            rows.min { left, right in
                let l = isCurrent(left, asOf: now), r = isCurrent(right, asOf: now)
                if l != r { return l }
                let ln = standsForTheCountry(left), rn = standsForTheCountry(right)
                if ln != rn { return ln }
                if observed(left) != observed(right) { return observed(left) > observed(right) }
                return left.id < right.id
            }
        }
        return winners.min { left, right in
            let l = isCurrent(left, asOf: now), r = isCurrent(right, asOf: now)
            if l != r { return l }
            // Two old prices: the newer, so a feed that stopped does not lead.
            if !l, observed(left) != observed(right) { return observed(left) > observed(right) }
            return (rank(left) ?? .max) < (rank(right) ?? .max)
        }
    }

    /// EC's national average before its delivery points, which disagree by
    /// tens of euros (owner, 2026-10-23). Every other source has one stage.
    private static func standsForTheCountry(_ series: PriceSeries) -> Bool {
        series.source != SeriesSource.ecSource || SeriesSource.isNationalAverage(series)
    }
}
