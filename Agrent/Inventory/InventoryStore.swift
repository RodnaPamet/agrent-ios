import Foundation
import Observation

/// «Склад»: every lot of the farm, by product (#905). Cache first, as the
/// other lists.
///
/// ── All the pages, or it says so ──
///
/// The server sends at most a hundred lots at a time, and a total worked out
/// from half of them is a wrong total. So the pages are read to the end
/// before anything is added up, and when one of them cannot be read the page
/// says the list is not whole (`incomplete`). So it does when a row in one
/// of them could not be read (`InventoryLotsPage.hasUnreadable`).
@MainActor
@Observable
final class InventoryStore {
    struct Stock: Equatable, Sendable {
        var lots: [InventoryLot]
        /// Some lots are missing: the totals are of what is here.
        var incomplete = false
        /// Each product's own minimum, from the catalogue; without one, only
        /// what a lot says about itself (`StockProduct.low`).
        var minimums: [String: StockProduct.Minimum] = [:]

        var products: [StockProduct] { StockProduct.group(lots, minimums: minimums) }
    }

    private(set) var stock: LoadState<Stock> = .loading

    struct Reads: Sendable {
        var kept: @Sendable (_ cursor: String?) async -> (value: InventoryLotsPage, fetchedAt: Date)? = { cursor in
            await CachedResource.kept(InventoryAPI.lotsPath(cursor: cursor)) { try await InventoryAPI.decodeLots(from: $0) }
        }
        var page: @Sendable (_ cursor: String?) async -> LoadState<InventoryLotsPage> = { cursor in
            await CachedResource.load(InventoryAPI.lotsPath(cursor: cursor)) { try await InventoryAPI.decodeLots(from: $0) }
        }
        var items: @Sendable () async -> [InputItem] = {
            await CachedResource.load(LocationsAPI.itemsPath) { try await LocationsAPI.decodeItems(from: $0) }.value ?? []
        }
    }

    private let reads: Reads
    /// Only the latest load may publish: a pull that finishes after a newer
    /// one would put the older stock back.
    @ObservationIgnored private var generation = 0

    init(reads: Reads = Reads()) { self.reads = reads }

    /// A stop for a server that never says it is the last page: 50 × 100.
    nonisolated static let maxPages = 50

    func load(showCachedFirst: Bool = true) async {
        generation += 1
        let mine = generation
        if showCachedFirst, stock.value == nil, let (kept, since) = await Self.kept(reads), mine == generation {
            stock = .loaded(kept, .stale(since: since))
        }
        async let catalogue = reads.items()
        let read = await Self.walk(reads)
        guard mine == generation else { return }
        switch read {
        case .failure(let refusal):
            stock = .failed(refusal.message)
        case .success(let (lots, incomplete, freshness)):
            // The lots now, the minimums when they come: the catalogue only
            // adds «под минимума».
            let known = stock.value?.minimums ?? [:]
            stock = .loaded(Stock(lots: lots, incomplete: incomplete, minimums: known), freshness)
            let minimums = Self.minimums(await catalogue)
            guard mine == generation, !minimums.isEmpty, var value = stock.value else { return }
            value.minimums = minimums
            stock = .loaded(value, freshness)
        }
    }

    func product(_ id: String) -> StockProduct? { stock.value?.products.first { $0.id == id } }

    private struct Refusal: Error { let message: String }

    private nonisolated static func walk(_ reads: Reads) async -> Result<([InventoryLot], Bool, Freshness), Refusal> {
        var lots: [InventoryLot] = []
        var seen: Set<String> = []
        var freshness = Freshness.fresh
        var cursor: String?
        var unreadable = false
        for _ in 0..<maxPages {
            switch await reads.page(cursor) {
            case .loading:
                return .success((lots, true, freshness))
            case .failed(let message):
                if cursor == nil { return .failure(Refusal(message: message)) }
                return .success((lots, true, freshness))
            case .loaded(let page, let age):
                if case .stale = age { freshness = age }
                lots += page.items.filter { seen.insert($0.id).inserted }
                unreadable = unreadable || page.hasUnreadable
                guard let next = page.next else {
                    return .success((lots, unreadable || page.pageInfo.hasNextPage, freshness))
                }
                // The same page over again: no way forward from here.
                if next == cursor { return .success((lots, true, freshness)) }
                cursor = next
            }
        }
        return .success((lots, true, freshness))
    }

    private nonisolated static func kept(_ reads: Reads) async -> (Stock, Date)? {
        guard let first = await reads.kept(nil) else { return nil }
        var stock = Stock(lots: first.value.items, incomplete: first.value.hasUnreadable)
        var seen = Set(stock.lots.map(\.id))
        var next = first.value.next
        var pages = 1
        while let cursor = next {
            guard pages < maxPages, let page = await reads.kept(cursor), page.value.next != cursor else {
                stock.incomplete = true
                break
            }
            stock.lots += page.value.items.filter { seen.insert($0.id).inserted }
            if page.value.hasUnreadable { stock.incomplete = true }
            next = page.value.next
            pages += 1
        }
        return (stock, first.fetchedAt)
    }

    nonisolated static func minimums(_ items: [InputItem]) -> [String: StockProduct.Minimum] {
        Dictionary(items.compactMap { item in
            guard let level = item.reorderLevel, level.value > 0, let unit = item.defaultUnit else { return nil }
            return (item.id, StockProduct.Minimum(quantity: level.value, unitID: unit.id))
        }, uniquingKeysWith: { first, _ in first })
    }
}

/// The farm's products and units, for «Нова доставка».
///
/// The kept copy fills the list at once, but `settled` waits for the
/// server: a product added on the web this morning is not on the phone yet,
/// and words matched against yesterday's list would make it a second time.
@MainActor
@Observable
final class StockCatalogue {
    private(set) var items: LoadState<[InputItem]> = .loading
    private(set) var units: LoadState<[Unit]> = .loading
    /// Both lists have been asked for and are as good as they will get.
    private(set) var settled = false

    struct Reads: Sendable {
        var items: @Sendable (@escaping @MainActor @Sendable (LoadState<[InputItem]>) -> Void) async -> Void = { publish in
            await CachedResource.loadShowingCacheFirst(LocationsAPI.itemsPath) {
                try await LocationsAPI.decodeItems(from: $0)
            } publish: { publish($0) }
        }
        var units: @Sendable (@escaping @MainActor @Sendable (LoadState<[Unit]>) -> Void) async -> Void = { publish in
            await CachedResource.loadShowingCacheFirst(InventoryAPI.unitsPath) {
                try await LocationsAPI.decodeUnits(from: $0)
            } publish: { publish($0) }
        }
    }

    private let reads: Reads

    init(reads: Reads = Reads()) { self.reads = reads }

    func load() async {
        settled = false
        async let products: Void = reads.items { [weak self] in self?.items = $0 }
        async let measures: Void = reads.units { [weak self] in self?.units = $0 }
        _ = await (products, measures)
        settled = items.value != nil && units.value != nil
    }

    var failure: String? { items.failureText ?? units.failureText }
}
