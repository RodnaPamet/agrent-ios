import XCTest
@testable import Agrent

/// «Склад» (#905): the lots by product, the pages, a count and a price.
@MainActor
final class InventoryTests: XCTestCase {
    private typealias F = StockFixtures

    // MARK: - Products out of lots

    func testLotsOfOneProductAreOneRow() {
        let products = StockProduct.group([
            F.lot("b", F.nitrate, 650, received: "2026-08-03"), F.lot("a", F.nitrate, 900, received: "2026-02-10"),
            F.lot("c", F.belite, 120),
        ])
        XCTAssertEqual(products.map(\.name), ["Амониева селитра", "Белите"])
        XCTAssertEqual(products[0].totalText, "1\u{00A0}550 кг".replacingOccurrences(of: "\u{00A0}", with: Self.group))
        XCTAssertEqual(products[0].lots.map(\.id), ["a", "b"], "what came first is used first")
    }

    /// The locale's own thousands separator, which is not the test's subject.
    private static let group = StockText.number(1550).filter { !$0.isNumber }

    /// Kilograms and tonnes are said side by side, never added up.
    func testNoTotalAcrossUnits() {
        let product = StockProduct.group([F.lot("a", F.belite, 120), F.lot("b", F.belite, 2, unit: F.t)])[0]
        XCTAssertEqual(product.totals.map(\.text), ["120 кг", "2 т"])
    }

    func testUnderTheMinimumIsAboutTheProduct() {
        let lots = [F.lot("a", F.nitrate, 60, low: true), F.lot("b", F.nitrate, 60, low: true)]
        func low(_ minimum: Decimal?) -> Bool {
            StockProduct.group(lots, minimums: minimum.map {
                [F.nitrate.id: .init(quantity: $0, unitID: F.kg.id)]
            } ?? [:])[0].low
        }
        XCTAssertFalse(low(100), "two low lots of 60 are 120")
        XCTAssertTrue(low(121))
        XCTAssertFalse(low(nil), "without the minimum nothing is claimed of two lots")
        XCTAssertTrue(StockProduct.group([lots[0]])[0].low, "one lot is the product")
    }

    func testBelowZeroIsSaid() {
        let product = StockProduct.group([F.lot("a", F.herbicide, Decimal(string: "-3.5")!)])[0]
        XCTAssertTrue(product.negative)
        XCTAssertFalse(StockProduct.group([F.lot("a", F.belite, 0)])[0].negative)
    }

    func testTheSearch() {
        let products = StockProduct.group([F.lot("a", F.nitrate, 1), F.lot("b", F.belite, 1)])
        XCTAssertEqual(StockProduct.search("СЕЛИТРА", in: products).map(\.name), ["Амониева селитра"])
        XCTAssertEqual(StockProduct.search(" ", in: products).count, 2)
        XCTAssertEqual(StockProduct.search("дизел", in: products).count, 0)
    }

    /// Good through its last day.
    func testExpiry() throws {
        let day = try XCTUnwrap(BgDate.parseISODay("2026-08-31"))
        XCTAssertFalse(StockProduct.isExpired(day, today: day))
        XCTAssertTrue(StockProduct.isExpired(day, today: day.addingTimeInterval(86_400)))
    }

    // MARK: - The pages

    private func page(_ lots: [InventoryLot], next: String?) -> InventoryLotsPage {
        InventoryLotsPage(items: lots, pageInfo: .init(nextCursor: next, hasNextPage: next != nil))
    }

    private func reads(_ pages: [String: LoadState<InventoryLotsPage>], items: [InputItem] = []) -> InventoryStore.Reads {
        InventoryStore.Reads(kept: { _ in nil }, page: { pages[$0 ?? ""] ?? .failed("няма") }, items: { items })
    }

    /// A total from half the lots is a wrong total.
    func testEveryPageIsReadBeforeAnythingIsAddedUp() async {
        let store = InventoryStore(reads: reads([
            "": .loaded(page([F.lot("a", F.belite, 100)], next: "two"), .fresh),
            "two": .loaded(page([F.lot("b", F.belite, 20)], next: nil), .fresh),
        ], items: [F.item("i_belite", "Белите", minimum: "150")]))
        await store.load()
        XCTAssertEqual(store.product("i_belite")?.totalText, "120 кг")
        XCTAssertEqual(store.stock.value?.incomplete, false)
        XCTAssertEqual(store.product("i_belite")?.low, true, "120 of 150, from the catalogue's minimum")
    }

    /// A later page that cannot be read is said, not hidden in the total.
    func testAMissingPageIsSaid() async {
        let store = InventoryStore(reads: reads([
            "": .loaded(page([F.lot("a", F.belite, 100)], next: "two"), .fresh),
        ]))
        await store.load()
        XCTAssertEqual(store.stock.value?.lots.count, 1)
        XCTAssertEqual(store.stock.value?.incomplete, true)
    }

    func testAFirstPageRefusedIsTheScreensError() async {
        let store = InventoryStore(reads: reads(["": .failed("Няма връзка.")]))
        await store.load()
        XCTAssertEqual(store.stock.failureText, "Няма връзка.")
    }

    // MARK: - «Преброй»

    private actor Shelf {
        var onHand: Decimal
        private(set) var sent: [(change: InventoryAPI.Adjustment, key: String)] = []
        private(set) var reads = 0
        private var failures: [any Error]
        init(_ onHand: Decimal, failures: [any Error] = []) {
            self.onHand = onHand
            self.failures = failures
        }
        func set(_ value: Decimal) { onHand = value }
        func lot() -> InventoryLot { reads += 1; return F.lot("a", F.belite, onHand) }
        func adjust(_ change: InventoryAPI.Adjustment, _ key: String) throws {
            sent.append((change, key))
            if !failures.isEmpty { throw failures.removeFirst() }
        }
    }

    private func count(_ shelf: Shelf) -> StockCount {
        StockCount(lot: F.lot("a", F.belite, 120), nonce: "n", calls: .init(
            lot: { _ in await shelf.lot() }, adjust: { try await shelf.adjust($1, $2) }))
    }

    /// 120 written, 97,5 counted: −22,5 is sent, not 97,5.
    func testTheDifferenceIsSent() async {
        let shelf = Shelf(120)
        let count = count(shelf)
        count.countedText = "97,5"
        XCTAssertEqual(count.differenceText, "С 22,5 кг по-малко от записаното.")
        let saved = await count.save()
        XCTAssertTrue(saved)
        let sent = await shelf.sent
        XCTAssertEqual(sent.map(\.change.delta), [Decimal(string: "-22.5")!])
        XCTAssertEqual(sent.map(\.change.reason), ["Преброяване"])
        count.countedText = "125"
        XCTAssertEqual(count.differenceText, "С 5 кг повече от записаното.")
    }

    /// Something was taken out while the person was counting: nothing goes
    /// until they have seen the new figure.
    func testAMovedLotIsShownFirst() async {
        let shelf = Shelf(100)
        let count = count(shelf)
        count.countedText = "90"
        let first = await count.save()
        XCTAssertFalse(first)
        XCTAssertTrue(count.moved)
        XCTAssertEqual(count.lot.quantityOnHand, 100)
        var sent = await shelf.sent
        XCTAssertTrue(sent.isEmpty, "a difference from a figure that is no longer true")
        let second = await count.save()
        XCTAssertTrue(second)
        sent = await shelf.sent
        XCTAssertEqual(sent.map(\.change.delta), [-10])
    }

    func testNothingToSend() async {
        let shelf = Shelf(120)
        let count = count(shelf)
        for (typed, problem) in [("", "Въведете колко има."), ("120", "Толкова е и записано. Няма какво да се променя."),
                                 ("-1", "Количеството не може да е под нула.")] {
            count.countedText = typed
            XCTAssertEqual(count.problem, problem)
            let saved = await count.save()
            XCTAssertFalse(saved)
        }
        count.countedText = "0"
        XCTAssertNil(count.problem, "none left is a count")
        count.reason = " "
        XCTAssertEqual(count.problem, "Въведете причина.")
        let reads = await shelf.reads
        XCTAssertEqual(reads, 0)
    }

    /// The answer was lost, and the lot may already carry the change: the
    /// retry is the same difference under the same key, not a new one worked
    /// out from the changed lot.
    func testARetryIsTheSameCount() async {
        let shelf = Shelf(120, failures: [URLError(.networkConnectionLost)])
        let count = count(shelf)
        count.countedText = "100"
        _ = await count.save()
        XCTAssertTrue(count.locked)
        await shelf.set(100)
        let second = await count.save()
        XCTAssertTrue(second)
        let sent = await shelf.sent
        XCTAssertEqual(sent.map(\.change.delta), [-20, -20])
        XCTAssertEqual(Set(sent.map(\.key)).count, 1)
    }

    // MARK: - A price

    func testAPriceAsTyped() {
        XCTAssertEqual(StockPrice.read("1,20", had: nil), .changed(Decimal(string: "1.2")))
        XCTAssertEqual(StockPrice.read("0", had: nil), .changed(0), "free")
        XCTAssertEqual(StockPrice.read("", had: 3), .changed(nil), "taken away")
        XCTAssertEqual(StockPrice.read("", had: nil), .problem("Въведете цена."))
        XCTAssertEqual(StockPrice.read("3", had: 3), .problem("Цената е същата."))
        XCTAssertEqual(StockPrice.read("-1", had: nil), .problem("Цената не може да е под нула."))
    }

    /// A price taken away is `null` on the wire: left out, the server would
    /// keep the old one and say it saved.
    func testAPriceTakenAwayIsSentAsNull() throws {
        let body = try JSONEncoder().encode(InventoryAPI.PriceChange(unitCostAmount: nil))
        XCTAssertEqual(String(decoding: body, as: UTF8.self), #"{"unitCostAmount":null}"#)
    }

    // MARK: - Where it is

    /// The farm's group in the menu, not a mechanisator's, and gone only when
    /// the farm is KNOWN not to have the module.
    func testWhoHasTheScreen() {
        XCTAssertFalse(AppSurface.inventory.isOperatorAllowed)
        XCTAssertEqual(AppSurface.inventory.label, "Склад")
        let modules = FarmModules()
        XCTAssertTrue(modules.offers(FarmModules.inventory), "not known yet is not off")
    }

    /// «Ниски наличности» on «Дом» leads here.
    func testTheDashboardOpensIt() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Agrent/Dashboard/DashboardView.swift"),
                                encoding: .utf8)
        XCTAssertTrue(source.contains("\"Ниски наличности\""), "positive control")
        XCTAssertTrue(source.contains(".inventory"))
    }
}
