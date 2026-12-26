import XCTest
@testable import Agrent

/// ZarnoBorsa.com prices (#627): its Bulgarian EXW first while it is current,
/// then a typed price (owner, 2026-12-26), then the feeds; named as the source,
/// with a link, as its terms ask.
final class ZarnoBorsaSourceTests: XCTestCase {

    private let today = ISO8601DateFormatter().date(from: "2026-11-16T09:00:00Z")!

    private func series(_ source: String, region: String = "BG", stage: String?, unit: String = "EUR/t",
                        lastObserved: String, sourceUrl: String? = nil) throws -> PriceSeries {
        let url = sourceUrl.map { ",\"sourceUrl\":\"\($0)\"" } ?? ""
        let json = """
        {"source":"\(source)","region":"\(region)","stage":\(stage.map { "\"\($0)\"" } ?? "null"),
         "unit":"\(unit)","currency":"EUR","label":null,"lastObservedAt":"\(lastObserved)",
         "points":[{"date":"\(lastObserved)","price":188.65}]\(url)}
        """
        return try JSONDecoder().decode(PriceSeries.self, from: Data(json.utf8))
    }

    func testZarnoBorsaLeadsWhileItIsCurrent() throws {
        let ec = try series("ec-agrifood", stage: "National Average - Not Specified", lastObserved: "2026-11-14")
        let exw = try series("zarnoborsa", stage: "EXW", lastObserved: "2026-11-13")
        let fob = try series("zarnoborsa", stage: "FOB", lastObserved: "2026-11-14")
        let typed = try series("platform", stage: nil, lastObserved: "2026-11-01")
        XCTAssertEqual([ec, fob, exw].lead(asOf: today)?.id, exw.id, "EXW Bulgaria over a fresher EC average and FOB")
        XCTAssertEqual([ec, typed, exw].lead(asOf: today)?.id, exw.id, "before a typed price")
        XCTAssertEqual([ec, fob].lead(asOf: today)?.id, ec.id, "FOB alone does not displace the national average")
        let romania = try series("zarnoborsa", region: "RO", stage: "EXW", lastObserved: "2026-11-14")
        XCTAssertEqual([ec, romania].lead(asOf: today)?.id, ec.id, "only Bulgaria's EXW leads")
    }

    func testItIsNamedAndLinked() throws {
        let exw = try series("zarnoborsa", stage: "EXW", lastObserved: "2026-11-14")
        XCTAssertEqual(SeriesSource.parts(of: exw), ["ZarnoBorsa.com", SeriesVocabulary.region("BG"), "EXW"])
        XCTAssertEqual(exw.attributionURL?.absoluteString, "https://zarnoborsa.com", "the home page when no link is sent")
        let linked = try series("zarnoborsa", stage: "FOB", lastObserved: "2026-11-14",
                                sourceUrl: "https://zarnoborsa.com/markets/fob")
        XCTAssertEqual(linked.attributionURL?.absoluteString, "https://zarnoborsa.com/markets/fob")
        let ec = try series("ec-agrifood", stage: nil, lastObserved: "2026-11-14")
        XCTAssertNil(ec.attributionURL, "positive control: the feeds carry no link")
        XCTAssertEqual(SeriesSource.zarnoborsaLink, "Източник: ZarnoBorsa.com")
    }

    /// FOB is one line under an EXW headline, and only there (owner,
    /// 2026-11-16: «Second price line»).
    func testFOBIsOneLineUnderTheEXWHeadlineOnly() throws {
        let exw = try series("zarnoborsa", stage: "EXW", lastObserved: "2026-11-14")
        let fob = try series("zarnoborsa", stage: "FOB", lastObserved: "2026-11-13")
        let old = try series("zarnoborsa", stage: "EXW", lastObserved: "2026-11-01")
        let ec = try series("ec-agrifood", stage: "National average", lastObserved: "2026-10-19")
        let typed = try series("platform", stage: nil, lastObserved: "2026-11-15")
        XCTAssertEqual([ec, fob, exw].fobBeside([ec, fob, exw].lead(asOf: today))?.id, fob.id)
        XCTAssertNil([ec, fob].fobBeside([ec, fob].lead(asOf: today)), "no FOB line under the EC average")
        XCTAssertNil([typed, old, fob].fobBeside([typed, old, fob].lead(asOf: today)), "nor under a typed price")
        let point = try XCTUnwrap(fob.points.first)
        let words = TrendsWords.fob(fob, point)
        XCTAssertEqual(words.shown, "FOB България: 188,65 €/т · 13 ноември")
        XCTAssertFalse(words.spoken.contains("·"))
    }

    /// МЗХ's weekly purchase price (agrent-ios#635, agri-saas#3137): after a
    /// typed price and ZarnoBorsa's EXW, ahead of the EC average; named
    /// «МЗХ / САПИ», «евро на тон» from the bare `t` unit.
    func testMZHPurchasePriceLeadsAfterZarnoBorsa() throws {
        let mzh = try series("mzh", stage: "PURCHASE", unit: "t", lastObserved: "2026-11-02")
        let exw = try series("zarnoborsa", stage: "EXW", lastObserved: "2026-11-14")
        let ec = try series("ec-agrifood", stage: "National average", lastObserved: "2026-11-10")
        let typed = try series("platform", stage: nil, lastObserved: "2026-11-15")
        XCTAssertEqual([ec, mzh].lead(asOf: today)?.id, mzh.id, "МЗХ over a fresher EC average")
        XCTAssertEqual([ec, mzh, exw].lead(asOf: today)?.id, exw.id, "ZarnoBorsa EXW still first")
        XCTAssertEqual([ec, mzh, typed].lead(asOf: today)?.id, typed.id, "a typed price before МЗХ")
        XCTAssertEqual(SeriesSource.parts(of: mzh), ["МЗХ / САПИ", "Средна изкупна цена"])
        XCTAssertEqual(SeriesSource.attribution(of: mzh), "Източник: МЗХ / САПИ")
        XCTAssertNil(mzh.attributionURL, "no link unless the server sends one")
        XCTAssertNil(SeriesSource.attribution(of: ec), "positive control: the feeds carry none")
        XCTAssertEqual(SeriesVocabulary.priceUnit(unit: mzh.unit, currency: mzh.currency), "евро на тон")
        XCTAssertNil([ec, mzh].fobBeside(mzh), "no FOB line under МЗХ")
    }

    /// The table agri-saas runs over its calculator and its screens
    /// (`tests/unit/market/price-choice.test.ts`), in both row orders.
    func testTheChoiceIsTheWebsForTheSamePrices() throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-26T09:00:00Z"))
        let national = "National Average - Not Specified"
        func zb(_ day: String) throws -> PriceSeries { try series("zarnoborsa", stage: "EXW", lastObserved: day) }
        func fob(_ day: String) throws -> PriceSeries { try series("zarnoborsa", stage: "FOB", lastObserved: day) }
        func typed(_ day: String) throws -> PriceSeries { try series("platform", stage: nil, lastObserved: day) }
        func mzh(_ day: String) throws -> PriceSeries { try series("mzh", stage: "PURCHASE", unit: "t", lastObserved: day) }
        func ec(_ day: String, _ stage: String? = nil) throws -> PriceSeries {
            try series("ec-agrifood", stage: stage ?? national, lastObserved: day)
        }
        let cases: [(String, [PriceSeries], PriceSeries?)] = [
            ("ZarnoBorsa a week old, before a typed price",
             [try typed("2026-12-26"), try mzh("2026-12-23"), try zb("2026-12-19")], try zb("2026-12-19")),
            ("ZarnoBorsa eight days old stands aside for the typed one",
             [try zb("2026-12-18"), try typed("2026-11-01"), try mzh("2026-12-23")], try typed("2026-11-01")),
            ("nothing typed: МЗХ before EC",
             [try zb("2026-11-18"), try ec("2026-12-20"), try mzh("2026-12-16")], try mzh("2026-12-16")),
            ("a current EC before an old МЗХ", [try mzh("2026-12-02"), try ec("2026-12-07")], try ec("2026-12-07")),
            ("everything old: the newest",
             [try zb("2026-11-18"), try mzh("2026-12-02"), try ec("2026-11-30")], try mzh("2026-12-02")),
            ("the port price is nobody's farm price", [try fob("2026-12-25"), try typed("2026-12-20")], try typed("2026-12-20")),
            ("the national average before a delivery point",
             [try ec("2026-12-21", "Varna"), try ec("2026-12-14")], try ec("2026-12-14")),
            ("only prices abroad: none", [try series("ec-agrifood", region: "RO", stage: national, lastObserved: "2026-12-20")], nil),
            ("not per tonne: none",
             [try series("ec-agrifood", stage: national, unit: "USd/bu", lastObserved: "2026-12-20")], nil),
        ]
        for (name, rows, want) in cases {
            for order in [rows, rows.reversed()] {
                let chosen = PriceChoice.choose(order, asOf: now)
                XCTAssertEqual(chosen?.id, want?.id, name)
                XCTAssertEqual(chosen?.lastObservedAt, want?.lastObservedAt, name)
            }
        }
    }
}
