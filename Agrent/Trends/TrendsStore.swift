import Foundation
import Observation
import SwiftUI

@Observable
@MainActor
final class TrendsStore {
    private(set) var prices: LoadState<PricesResponse> = .loading
    /// Every price of the commodity, for what the curve is slid back over
    /// (`PriceCurve`). Empty until it comes: the period stands without it.
    private(set) var history: [PriceSeries] = []

    /// A `ChartableCommodity`, never a raw slug string.
    ///
    /// The CI guard flags any file touching `.commodity` that does not
    /// name `CommodityName`, because the failure it exists to catch is a
    /// new screen writing `Text(row.commodity)` and shipping the server's
    /// English. That cannot happen here — this is an enum, and its only
    /// rendering is `ChartableCommodity.label`, which resolves through
    /// `CommodityName.canonical`. Recorded rather than worked around: the
    /// guard is right to make someone say why.
    var commodity: ChartableCommodity = .wheat
    var range: PriceRange = .default

    func loadPrices() async {
        if prices.value == nil { prices = .loading }
        let path = TrendsAPI.pricesPath(commodity, range: range)
        async let longer: Void = loadHistory()
        await CachedResource.loadShowingCacheFirst(path) { data in
            try await APIClient.shared.decode(data, as: PricesResponse.self)
        } publish: { [weak self] in self?.prices = $0 }
        await longer
    }

    /// On its own: a failure leaves a curve that does not slide, and says
    /// nothing over a price that is there.
    private func loadHistory() async {
        let asked = commodity
        guard range != .all, history.isEmpty else { return }
        await CachedResource.loadShowingCacheFirst(TrendsAPI.pricesPath(asked, range: .all)) { data in
            try await APIClient.shared.decode(data, as: PricesResponse.self)
        } publish: { [weak self] state in
            guard let self, self.commodity == asked, let answer = state.value else { return }
            self.history = answer.series
        }
    }

    func select(_ commodity: ChartableCommodity) async {
        guard commodity != self.commodity else { return }
        self.commodity = commodity
        prices = .loading
        history = []
        await loadPrices()
    }

    func select(_ range: PriceRange) async {
        guard range != self.range else { return }
        self.range = range
        await loadPrices()
    }

    #if DEBUG
    /// Lets a test put a captured production payload into the store without
    /// a network round trip. The selection rule is the thing under test and
    /// it is worth exercising against real series rather than a fixture
    /// written to agree with it.
    func setPricesForTesting(_ response: PricesResponse, history: [PriceSeries] = []) {
        prices = .loaded(response, .fresh)
        self.history = history
    }
    #endif

    /// THE series: its price above the chart, its line, its one info row
    /// (#409). The rest of the payload is not on this screen — the owner's
    /// choice, as on the web: the delivery points disagree by tens of euros
    /// and the national average answers "what is it worth".
    var lead: PriceSeries? { prices.value?.lead }

    /// The lead's points in date order, the ones the chart draws.
    var leadPoints: [(day: Date, price: Double)] {
        (lead?.points ?? []).compactMap { point in point.day.map { (day: $0, price: point.price) } }
            .sorted { $0.day < $1.day }
    }

    /// The curve and what it can be slid back over.
    var curve: PriceCurve? {
        lead.flatMap { PriceCurve(lead: $0, among: range == .all ? prices.value?.series ?? [] : history, range: range) }
    }

    /// How the lead moved across the range on screen, or nil with fewer than
    /// two points.
    var change: PeriodChange? { lead.flatMap(PeriodChange.init) }

    /// Days between the lead's last observation and the payload's own build
    /// time — both server values. See `Staleness`.
    var staleDays: Int? { prices.value?.leadStaleDays }

    /// ZarnoBorsa's FOB under an EXW headline, and its latest price
    /// (owner, 2026-11-16).
    var fobLatest: (series: PriceSeries, point: PricePoint)? {
        guard let fob = prices.value?.fob,
              let point = fob.points.max(by: { ($0.day ?? .distantPast) < ($1.day ?? .distantPast) }) else { return nil }
        return (fob, point)
    }

    /// The most recent price in the lead, with its day.
    var latest: PricePoint? {
        lead?.points.max { ($0.day ?? .distantPast) < ($1.day ?? .distantPast) }
    }
}
