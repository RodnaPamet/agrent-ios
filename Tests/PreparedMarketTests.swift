import XCTest
@testable import Agrent

/// The prepared forms that speak to somebody outside the farm (#907). None of
/// these is ever sent from a test: what is checked is what the form opens with.
@MainActor
final class PreparedMarketTests: XCTestCase {
    private func proposal(_ kind: String, _ draft: String) throws -> AssistantProposal {
        try JSONDecoder().decode(AssistantProposal.self, from: Data(#"{"kind":"\#(kind)","draft":\#(draft)}"#.utf8))
    }

    /// The server prepares only what is named here, and reads 2,000 characters.
    func testTheServerIsToldOfEveryOne() throws {
        let header = try XCTUnwrap(AssistantProposal.requestHeader["X-Agrent-Proposals"])
        let named = Set(header.components(separatedBy: ", "))
        for name in ["listing", "insurance", "offer_request", "message", "message.listing", "message.thread",
                     "message.conversation", "message.channel", "change.listing"] {
            XCTAssertTrue(named.contains(name), name)
        }
        XCTAssertLessThan(header.count, 2_000)
    }

    func testAListingOpensWithWhatWasSaid() throws {
        let said = try proposal("listing", #"""
        {"side":"SELL","kind":"CULTURE","commodity":"wheat","quantityTonnes":20.5,"pricePerTonne":190,
         "regionCode":"BG-15","description":"Суха","expiresOn":"2027-01-31"}
        """#)
        guard case .listing(let fields)? = said.draft else { return XCTFail("no draft") }
        XCTAssertEqual(fields.starting, .init(
            side: .sell, kind: .culture, commodity: "wheat", quantityTonnes: Decimal(string: "20.5"), pricePerTonne: 190,
            regionCode: "BG-15", details: "Суха", expiresOn: BgDate.parseISODay("2027-01-31")))
        let card = try XCTUnwrap(PreparedFormCard(said))
        XCTAssertEqual(card.title, "Отвори обявата")
        XCTAssertEqual(card.note, "„продава пшеница, 20,5 т“. Проверете и публикувайте Вие.")
        XCTAssertFalse(PreparedFormCard.isSent(said))
        // One odd value is left to the person; the rest of what was said stays.
        guard case .listing(let odd)? = try proposal("listing", #"{"side":"SELL","quantityTonnes":"много"}"#).draft
        else { return XCTFail("no draft") }
        XCTAssertEqual(odd.starting, .init(side: .sell))
    }

    private let stored = ExchangeListingEdit(
        side: .sell, kind: .culture, commodity: "wheat", quantityTonnes: WireDecimal(20), pricePerTonne: WireDecimal(190),
        regionCode: "BG-15", description: "Суха", sellerDisplayName: nil, publishAsFarm: nil, sellerContact: nil,
        expiresAt: nil, updatedAt: "2026-12-01T00:00:00.000Z")

    func testAListingTakesItsChangesAndSaysEach() throws {
        let filled = NewListingView.filled(stored, with: [
            .init(field: "quantityTonnes", from: .number(20), to: .number(15)),
            .init(field: "pricePerTonne", from: .number(190), to: .empty),
            .init(field: "description", to: .text("Суха, чиста")),
        ])
        XCTAssertEqual(filled.quantity, 15)
        XCTAssertNil(filled.price)
        XCTAssertEqual(filled.details, "Суха, чиста")
        XCTAssertEqual(filled.lines.all.map(\.text),
                       ["Количество: 20 т → 15 т", "Цена: 190 €/т → по договаряне", "Ново описание"])
    }

    /// Chosen by name, and a code the app does not know stays as it is (#957).
    func testTheRegionIsChosenByName() {
        let codes = NewListingView.regionCodes(with: "BG-15")
        XCTAssertEqual(codes.count, 28)
        XCTAssertEqual(codes.first.map(NewListingView.oblast), "Благоевград")
        XCTAssertEqual(NewListingView.oblast("BG-15"), "Плевен")
        XCTAssertEqual(NewListingView.regionCodes(with: "BG-PVN").last, "BG-PVN")
        XCTAssertEqual(NewListingView.regionCodes(with: "").count, 28)
    }

    /// Somebody changed the price since the assistant read it: theirs stays.
    func testAPriceChangedInBetweenIsKeptAndSaid() {
        let filled = NewListingView.filled(stored, with: [.init(field: "pricePerTonne", from: .number(180), to: .number(200))])
        XCTAssertEqual(filled.price, 190)
        XCTAssertEqual(filled.lines.all.map(\.isStale), [true])
    }

    func testAnInsuranceRequestNeedsItsParcel() throws {
        let said = try proposal("insurance", #"""
        {"chosenParcel":{"id":"p1","label":"SYNTH-1"},"productKey":"hail","areaDca":120.5,"sumInsured":15000,
         "instalments":2,"message":"Покрива ли се суша?"}
        """#)
        guard case .insurance(let fields)? = said.draft else { return XCTFail("no draft") }
        XCTAssertEqual(fields.starting, .init(productKey: "hail", question: "Покрива ли се суша?",
                                              areaDca: Decimal(string: "120.5"), sumInsured: 15_000, instalments: 2))
        XCTAssertEqual(PreparedFormCard(said)?.note, "Застраховка за „SYNTH-1“. Проверете и изпратете Вие.")
        XCTAssertTrue(PreparedFormCard.isSent(said))
        XCTAssertNil(PreparedFormCard(try proposal("insurance", #"{"productKey":"hail"}"#)))
        guard case .insurance(let risks)? = try proposal("insurance", #"""
        {"chosenParcel":{"id":"p1","label":"SYNTH-1"},"productKey":"wheat","covers":["storm"]}
        """#).draft else { return XCTFail("no draft") }
        XCTAssertEqual(risks.starting.covers, ["storm"])
        // What the form types is what the calculation reads back.
        XCTAssertEqual(InsurancePremium.moneyCents(NewListingView.fieldText(15_000)), 1_500_000)
        XCTAssertEqual(InsurancePremium.areaDecares(NewListingView.fieldText(Decimal(string: "120.5")!)), 120.5)
    }

    /// The person's question is what they want answered: it goes first, so the
    /// cut at the server's length never takes it.
    func testTheQuestionLeadsTheRequest() {
        let long = String(repeating: "а", count: 1_990)
        let message = FarmRiskStore.leadMessage(nil, area: nil, question: long)
        XCTAssertTrue(message.hasPrefix(long))
        XCTAssertEqual(message.count, 2_000)
        XCTAssertTrue(FarmRiskStore.leadMessage(nil, area: nil).hasPrefix("Запитване за"))
    }

    func testAnOfferRequestNamesItsOfferAndNeverConsents() throws {
        let said = try proposal("offer_request", #"""
        {"message":"Трябват ми 5 тона.","chosenOffer":{"id":"o1","said":"Примерна фирма"},"consent":true}
        """#)
        guard case .offerRequest(let fields)? = said.draft else { return XCTFail("no draft") }
        XCTAssertEqual(fields, .init(offer: .init(id: "o1", said: "Примерна фирма"), message: "Трябват ми 5 тона."))
        XCTAssertNil(PreparedFormCard(try proposal("offer_request", #"{"message":"Трябват ми"}"#)))
    }

    func testAMessageNeedsItsTextItsReaderAndAComposer() throws {
        func draft(_ target: String, text: String = "Здравейте") -> String {
            #"{"target":"\#(target)","text":"\#(text)","recipient":{"id":"r1","said":"Иван Примерен"}}"#
        }
        for target in AssistantProposal.MessageTarget.allCases {
            let said = try proposal("message", draft(target.rawValue))
            XCTAssertEqual(PreparedFormCard(said)?.note, "До „Иван Примерен“. Прочетете го и го изпратете Вие.")
        }
        XCTAssertNil(PreparedFormCard(try proposal("message", draft("sms"))), "a composer this build does not have")
        XCTAssertNil(PreparedFormCard(try proposal("message", draft("thread", text: "  "))))
        XCTAssertNil(PreparedFormCard(try proposal("message", #"{"target":"thread","text":"Здравейте"}"#)))
    }

    /// Laid in once, over nothing the person has typed, and «Изпратено» only
    /// after it went.
    func testTheTextIsLaidInOnce() {
        var sent = 0
        let message = PreparedMessage(text: "Здравейте") { sent += 1 }
        var feedback = WriteFeedback()
        feedback.saved()
        message.heard(feedback)
        XCTAssertEqual(sent, 0, "another conversation's message, before this text was in a composer")
        XCTAssertEqual(message.take(over: ""), "Здравейте")
        XCTAssertNil(message.take(over: ""), "deleted by the person, it does not come back")
        feedback.refused()
        message.heard(feedback)
        XCTAssertEqual(sent, 0)
        feedback.saved()
        message.heard(feedback)
        XCTAssertEqual(sent, 1)
        XCTAssertNil(PreparedMessage(text: "Здравейте") {}.take(over: "Мой текст"))
    }
}
