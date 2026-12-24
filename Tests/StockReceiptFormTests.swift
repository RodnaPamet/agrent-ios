import XCTest
@testable import Agrent

/// Synthetic products and units, as the wire sends them.
enum StockFixtures {
    static func unit(_ key: String, symbol: String? = nil, measure: String = "WEIGHT") -> Agrent.Unit {
        decode(#"{"id":"u_\#(key)","key":"\#(key)","name":"\#(key)","symbol":"\#(symbol ?? key)","measure":"\#(measure)"}"#)
    }

    static let kg = unit("kg"), g = unit("g"), t = unit("t")
    static let l = unit("l", symbol: "L", measure: "VOLUME"), ml = unit("ml", symbol: "mL", measure: "VOLUME")
    static let each = unit("each", symbol: "ea", measure: "COUNT")
    static let ha = unit("ha", measure: "AREA")
    static let rate = unit("kg-per-dca", symbol: "kg/dca", measure: "RATE")
    static let units = [ha, each, rate, l, ml, kg, g, t]

    static func item(_ id: String, _ name: String, category: String = "SEED", unit: Agrent.Unit = kg,
                     own: Bool = true, minimum: String? = nil) -> InputItem {
        // `/items` sends the unit without its name.
        decode("""
        {"id":"\(id)","name":"\(name)","category":"\(category)","createdByUserId":\(own ? "\"u\"" : "null"),
         "reorderLevel":\(minimum.map { "\"\($0)\"" } ?? "null"),
         "defaultUnit":{"id":"\(unit.id)","key":"\(unit.key)","symbol":"\(unit.symbol)","measure":"\(unit.measure ?? "")"}}
        """)
    }

    static let belite = item("i_belite", "Белите")
    static let nitrate = item("i_nitrate", "Амониева селитра", category: "FERTILIZER")
    static let herbicide = item("i_herb", "Проба 15 ВП", category: "PESTICIDE", unit: l)
    static let seeded = item("i_seeded", "Generic белите", own: false)
    static let items = [belite, nitrate, herbicide, seeded]

    static func lot(_ id: String, _ item: InputItem, _ quantity: Decimal, code: String = "L", unit: Agrent.Unit? = nil,
                    price: Decimal? = nil, low: Bool = false, received: String? = nil) -> InventoryLot {
        let unit = unit ?? item.defaultUnit!
        return InventoryLot(id: id, lotCode: code, item: .init(id: item.id, name: item.name, category: item.category),
                            unit: .init(id: unit.id, symbol: unit.symbol), quantityOnHand: quantity,
                            receivedAt: received, unitCostAmount: price, lowStock: low)
    }

    private static func decode<T: Decodable>(_ json: String) -> T {
        // A fixture that does not read is a broken test, said at once.
        try! JSONDecoder().decode(T.self, from: Data(json.utf8))
    }
}

/// Which product a said name means (#905).
final class ProductMatchTests: XCTestCase {
    private typealias F = StockFixtures

    func testTheSameNameIsChosenWhateverItsCaseAndSpaces() {
        for said in ["белите", "Белите", " БЕЛИТЕ ", "бе лите"] {
            XCTAssertEqual(ProductMatch.of(said, in: F.items), .exact(F.belite), said)
        }
        XCTAssertEqual(ProductMatch.of("амониеваселитра", in: F.items), .exact(F.nitrate))
    }

    /// Near is offered, never chosen.
    func testANearNameIsOnlyOffered() {
        for said in ["селитра", "амониева селитра 34", "бели"] {
            guard case .close(let near) = ProductMatch.of(said, in: F.items) else {
                XCTFail("«\(said)» is not offered a near name"); continue
            }
            XCTAssertFalse(near.isEmpty)
        }
    }

    func testANameNobodyHasIsNew() {
        XCTAssertEqual(ProductMatch.of("дизел", in: F.items), .none)
        XCTAssertEqual(ProductMatch.of("", in: F.items), .none)
    }

    /// A number in a name is that number: «Проба 25» is not «Проба 15».
    func testAnotherNumberIsNotTheSameProduct() {
        if case .exact = ProductMatch.of("Проба 25 ВП", in: F.items) { XCTFail("25 was read as 15") }
    }

    /// The seeded placeholders are in nobody's shed.
    func testSeededRowsAreNeverOffered() {
        XCTAssertEqual(ProductMatch.of("Generic белите", in: [F.seeded]), .none)
        XCTAssertFalse(ProductMatch.suggestions("", in: F.items).contains(F.seeded))
        XCTAssertEqual(ProductMatch.suggestions("", in: F.items).count, 3, "positive control")
    }

    /// Two products the rule cannot tell apart are the person's to choose.
    func testTwoOfTheSameNameAreOffered() {
        let twin = F.item("i_twin", "Бе лите")
        guard case .close(let both) = ProductMatch.of("белите", in: [F.belite, twin]) else {
            return XCTFail("one of two was chosen silently")
        }
        XCTAssertEqual(Set(both.map(\.id)), ["i_belite", "i_twin"])
    }
}

/// The units a delivery can be typed in.
final class StockUnitsTests: XCTestCase {
    private typealias F = StockFixtures

    func testOnlyTheProductsMeasure() {
        XCTAssertEqual(StockUnits.fitting(F.kg, among: F.units).map(\.key), ["g", "kg", "t"])
        XCTAssertEqual(StockUnits.fitting(F.l, among: F.units).map(\.key), ["ml", "l"])
        XCTAssertEqual(StockUnits.fitting(F.each, among: F.units).map(\.key), ["each"])
        XCTAssertEqual(StockUnits.fitting(F.rate, among: F.units).map(\.key), ["kg-per-dca"], "converts to nothing")
        XCTAssertEqual(StockUnits.forNewProduct(F.units).map(\.key), ["g", "kg", "t", "ml", "l", "each"])
    }

    func testTheWordsAreBulgarian() {
        XCTAssertEqual(StockUnits.word(F.l), "л")
        XCTAssertEqual(StockUnits.word("mL"), "мл")
        XCTAssertEqual(StockUnits.word("ea"), "бр.")
        XCTAssertEqual(StockUnits.word("bu"), "bu", "an unknown unit is shown as it came")
    }

    func testAMissingPriceIsNeverZero() {
        XCTAssertEqual(StockText.price(nil, per: "кг"), "без цена")
        XCTAssertEqual(StockText.price(0, per: "кг"), "0,00 EUR за кг")
        XCTAssertEqual(StockText.price(Decimal(string: "0.4125"), per: "кг"), "0,4125 EUR за кг")
    }
}

/// «Нова доставка»: what is filled in, asked for and sent.
@MainActor
final class StockReceiptFormTests: XCTestCase {
    private typealias F = StockFixtures

    private static let answer = StockReceiptAnswer(
        item: .init(name: "Белите", unit: .init(key: "kg")),
        onHandBefore: WireDecimal(120), onHandAfter: WireDecimal(220), costEntryId: nil)

    /// Each attempt's body and key, and what to answer it with.
    private actor Server {
        private(set) var bodies: [StockReceiptBody] = []
        private(set) var keys: [String] = []
        private var outcomes: [Result<StockReceiptAnswer?, any Error>]
        init(_ outcomes: [Result<StockReceiptAnswer?, any Error>]) { self.outcomes = outcomes }
        func take(_ body: StockReceiptBody, _ key: String) throws -> StockReceiptAnswer? {
            bodies.append(body)
            keys.append(key)
            return try outcomes.removeFirst().get()
        }
    }

    private func said(_ json: String) throws -> AssistantProposal.StockReceiptFields {
        try JSONDecoder().decode(AssistantProposal.StockReceiptFields.self, from: Data(json.utf8))
    }

    private func form(_ server: Server, _ json: String = #"{"productName":"белите","quantity":100,"unitLabel":"kg"}"#)
        throws -> StockReceiptForm {
        let form = StockReceiptForm(proposed: try said(json), nonce: "turn") { try await server.take($0, $1) }
        form.meet(F.items, units: F.units)
        return form
    }

    // MARK: - From the conversation

    /// The farmer's own sentence, through to the request and the answer.
    func testAHundredKilosOfBelite() async throws {
        let server = Server([.success(Self.answer)])
        let form = try form(server)
        XCTAssertEqual(form.draft.product, .existing(F.belite))
        XCTAssertNil(form.problem(among: F.items))
        let saved = await form.save(costsAvailable: true)
        XCTAssertTrue(saved)
        let sent = await server.bodies
        let body = try XCTUnwrap(sent.first)
        XCTAssertEqual(body.itemId, "i_belite")
        XCTAssertNil(body.newItem)
        XCTAssertEqual(body.quantity, 100)
        XCTAssertEqual(body.unitId, "u_kg")
        XCTAssertEqual(body.receivedAt, BgDate.isoDay(Date()))
        XCTAssertNil(body.unitCostAmount, "no price was said, so none is sent")
        XCTAssertNil(body.totalCostAmount)
        XCTAssertNil(body.recordPurchase)
        XCTAssertEqual(form.saved?.answer?.beforeText, "120 кг")
        XCTAssertEqual(form.saved?.answer?.afterText, "220 кг")
    }

    /// What is nil is left out: the server refuses `itemId: null` beside a
    /// new product as it refuses both.
    func testNothingEmptyIsSent() throws {
        var draft = StockReceiptDraft()
        draft.choose(F.belite, units: F.units)
        draft.quantityText = "12,5"
        let json = try XCTUnwrap(JSONSerialization.jsonObject(
            with: JSONEncoder().encode(XCTUnwrap(draft.body(costsAvailable: true)))) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["itemId", "quantity", "unitId", "receivedAt"])
        XCTAssertEqual((json["quantity"] as? NSNumber)?.doubleValue, 12.5, "a decimal comma")
    }

    func testANearNameChoosesNothing() throws {
        let form = try form(Server([]), #"{"productName":"селитра","quantity":100,"unitLabel":"kg"}"#)
        XCTAssertEqual(form.draft.product, .none)
        XCTAssertTrue(form.onlyNear)
        XCTAssertEqual(form.problem(among: F.items), "Изберете продукт.")
        form.draft.choose(F.nitrate, units: F.units)
        XCTAssertNil(form.problem(among: F.items))
        XCTAssertEqual(form.draft.unit?.key, "kg", "the said unit survives the choice")
    }

    func testAnUnknownNameFillsANewProduct() throws {
        let form = try form(Server([]), #"{"productName":"Дизел","category":"FUEL","quantity":500,"unitLabel":"l"}"#)
        XCTAssertEqual(form.draft.product, .new)
        XCTAssertEqual(form.draft.category, .fuel)
        XCTAssertEqual(form.draft.unit?.key, "l")
        let body = try XCTUnwrap(form.draft.body(costsAvailable: true))
        XCTAssertNil(body.itemId)
        XCTAssertEqual(body.newItem, .init(name: "Дизел", category: "FUEL", defaultUnitId: "u_l"))
    }

    /// The list arrives twice (kept, then the server's). The second must not
    /// choose over the person.
    func testTheWordsAreMatchedOnce() throws {
        let form = try form(Server([]))
        form.draft.choose(F.nitrate, units: F.units)
        form.meet(F.items, units: F.units)
        XCTAssertEqual(form.draft.product, .existing(F.nitrate))
    }

    /// Litres said, kilograms kept: shown, nothing converted, nothing sent.
    func testAUnitThatDoesNotFitIsThePersons() throws {
        let form = try form(Server([]), #"{"productName":"белите","quantity":100,"unitLabel":"l"}"#)
        XCTAssertEqual(form.draft.product, .existing(F.belite))
        XCTAssertNil(form.draft.unit)
        XCTAssertEqual(form.draft.quantityText, "100", "the figure stays as said")
        let words = try XCTUnwrap(form.draft.misfitText)
        XCTAssertTrue(words.contains("„л“") && words.contains("кг"), words)
        XCTAssertEqual(form.problem(among: F.items), "Изберете мярка.")
        form.draft.unit = F.kg
        XCTAssertNil(form.draft.misfitText)
        XCTAssertNil(form.problem(among: F.items))
    }

    // MARK: - The rules

    func testAPesticideAsksForItsNumberAndDays() {
        var draft = StockReceiptDraft()
        draft.name = "Синтетичен препарат"
        draft.makeNew(units: F.units)
        draft.quantityText = "5"
        XCTAssertEqual(draft.problem(), "Изберете вид на продукта.")
        draft.category = .pesticide
        XCTAssertEqual(draft.problem(), "Въведете номера на разрешението на препарата.")
        draft.registrationText = "00-ПРЗ"
        XCTAssertEqual(draft.problem(), "Въведете карантинния срок в дни.")
        draft.quarantineText = "0"
        XCTAssertNil(draft.problem())
        XCTAssertEqual(draft.body(costsAvailable: false)?.newItem?.quarantinePeriodDays, 0)
    }

    func testTheRefusalsInWords() {
        var draft = StockReceiptDraft()
        draft.choose(F.belite, units: F.units)
        XCTAssertEqual(draft.problem(), "Въведете количество.")
        for wrong in ["0", "-3", "сто"] {
            draft.quantityText = wrong
            XCTAssertNotNil(draft.problem(), wrong)
            XCTAssertNil(draft.body(costsAvailable: true), wrong)
        }
        draft.quantityText = "1"
        draft.day = Date().addingTimeInterval(3 * 86_400)
        XCTAssertEqual(draft.problem(), "Датата не може да е в бъдещето.")
    }

    /// The purchase: offered with a price, on until switched off, and never
    /// without the costs.
    func testThePurchase() {
        var draft = StockReceiptDraft()
        draft.choose(F.belite, units: F.units)
        draft.quantityText = "100"
        XCTAssertFalse(draft.offersPurchase(costsAvailable: true), "no price, no purchase")
        draft.priceText = "0,85"
        XCTAssertTrue(draft.offersPurchase(costsAvailable: true))
        XCTAssertEqual(draft.body(costsAvailable: true)?.recordPurchase, true)
        XCTAssertEqual(draft.body(costsAvailable: true)?.unitCostAmount, Decimal(string: "0.85"))
        XCTAssertNil(draft.body(costsAvailable: false)?.recordPurchase)
        draft.priceKind = .total
        XCTAssertNil(draft.body(costsAvailable: true)?.unitCostAmount, "one price, never both")
        XCTAssertEqual(draft.body(costsAvailable: true)?.totalCostAmount, Decimal(string: "0.85"))
        draft.recordsPurchase = false
        XCTAssertNil(draft.body(costsAvailable: true)?.recordPurchase)
        draft.recordsPurchase = true
        draft.priceText = "0"
        XCTAssertNil(draft.body(costsAvailable: true)?.recordPurchase, "free is not a purchase")
        XCTAssertEqual(draft.body(costsAvailable: true)?.totalCostAmount, 0, "but it is a price")
    }

    /// Typed as new, and already the farm's.
    func testANewProductTheFarmHasIsStopped() throws {
        let form = StockReceiptForm()
        form.draft.name = "бе лите"
        form.draft.makeNew(units: F.units)
        form.draft.category = .seed
        form.draft.quantityText = "1"
        XCTAssertEqual(form.problem(among: F.items), "Вече имате продукт с това име. Изберете него.")
        XCTAssertNil(form.problem(among: []), "positive control")
    }

    // MARK: - A lost answer

    /// The answer was lost: the retry is the SAME request with the SAME key,
    /// so the server answers with the first delivery and makes no second.
    func testARetryAfterALostAnswerIsTheSameDelivery() async throws {
        let server = Server([.failure(URLError(.networkConnectionLost)), .success(Self.answer)])
        let form = try form(server)
        let first = await form.save(costsAvailable: true)
        XCTAssertFalse(first)
        XCTAssertTrue(try XCTUnwrap(form.failure).isUnknown)
        XCTAssertTrue(form.locked, "fields that are already sent must not change")
        // Whatever reached the draft, what was sent is what goes again.
        form.draft.quantityText = "999"
        let second = await form.save(costsAvailable: false)
        XCTAssertTrue(second)
        let (bodies, keys) = (await server.bodies, await server.keys)
        XCTAssertEqual(bodies.count, 2)
        XCTAssertEqual(bodies[0], bodies[1])
        XCTAssertEqual(keys[0], keys[1])
    }

    /// The sheet was closed on a lost answer and opened again from the same
    /// button: the same turn, so the same key.
    func testTheSameTurnIsTheSameDelivery() async throws {
        let server = Server([.failure(URLError(.timedOut)), .success(Self.answer)])
        _ = await (try form(server)).save(costsAvailable: true)
        _ = await (try form(server)).save(costsAvailable: true)
        let keys = await server.keys
        XCTAssertEqual(keys.count, 2)
        XCTAssertEqual(keys[0], keys[1])
    }

    /// The server said no: the fields open, and a corrected delivery is
    /// another request.
    func testARefusalOpensTheFields() async throws {
        let refusal = APIClient.APIError.http(status: 409, code: "LOT_CODE_ALREADY_EXISTS", message: nil)
        let server = Server([.failure(refusal), .success(Self.answer)])
        let form = try form(server)
        _ = await form.save(costsAvailable: true)
        XCTAssertFalse(form.locked)
        XCTAssertEqual(form.failure?.isUnknown, false)
        XCTAssertTrue(UserMessage.isBulgarianSentence(form.failure?.message ?? ""), form.failure?.message ?? "")
        form.draft.quantityText = "101"
        _ = await form.save(costsAvailable: true)
        let keys = await server.keys
        XCTAssertNotEqual(keys[0], keys[1])
    }

    /// Once an answer was lost, no signal on the retry settles nothing.
    func testNoSignalAfterALostAnswerIsStillUnknown() {
        let lost = StockWriteFailure(URLError(.timedOut), after: nil)
        XCTAssertTrue(lost.isUnknown)
        XCTAssertTrue(StockWriteFailure(URLError(.notConnectedToInternet), after: lost).isUnknown)
        XCTAssertFalse(StockWriteFailure(URLError(.notConnectedToInternet), after: nil).isUnknown, "positive control")
    }

    /// Saved, and a second tap sends nothing.
    func testASavedDeliveryIsNotSentAgain() async throws {
        let server = Server([.success(Self.answer)])
        let form = try form(server)
        _ = await form.save(costsAvailable: true)
        let again = await form.save(costsAvailable: true)
        XCTAssertFalse(again)
        let count = await server.keys.count
        XCTAssertEqual(count, 1)
    }

    /// Saved with an answer nobody could read is still saved.
    func testAnUnreadAnswerIsStillSaved() async throws {
        let form = try form(Server([.success(nil)]))
        let saved = await form.save(costsAvailable: true)
        XCTAssertTrue(saved)
        XCTAssertNotNil(form.saved)
        XCTAssertNil(form.saved?.answer)
    }
}
