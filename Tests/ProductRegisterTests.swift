import XCTest
@testable import Agrent

/// The БАБХ register on a spraying's form (agri-saas #4037). Every product here is invented.
@MainActor
final class ProductRegisterTests: XCTestCase {
    private let products = ["АКРОПОЛ 50", "МЕГА АКРО", "ПАКРОН", "АКВАТЕСТ", "БЕТА"].map { RegisterProduct(name: $0, number: "9-ПРЗ-1") }
    private func names(_ typed: String) -> [String] { RegisterProduct.hints(for: typed, in: products).map(\.name) }

    func testItBeginsAtTheThirdLetterAndNarrowsWithEveryNext() {
        XCTAssertEqual(names("ак"), [])
        XCTAssertEqual(names("акр"), ["АКРОПОЛ 50", "МЕГА АКРО", "ПАКРОН"], "begins with it, then a word does, then holds it")
        XCTAssertEqual(names("акроп"), ["АКРОПОЛ 50"])
        XCTAssertEqual(names("акропо5"), [])
        XCTAssertEqual(names("  "), [])
    }

    /// Half a name is often typed on the Latin keyboard.
    func testLatinLettersThatLookTheSameFindIt() {
        XCTAssertEqual(names("AKP"), ["АКРОПОЛ 50", "МЕГА АКРО", "ПАКРОН"])
        XCTAssertEqual(RegisterProduct.hints(for: "тест", in: (0..<20).map { RegisterProduct(name: "ТЕСТ \($0)", number: "") }).count, 8)
    }

    private func lines(_ findings: String) async throws -> [String] {
        try await APIClient.shared.decode(Data(#"{"registerOf":"2026-12-27","findings":[\#(findings)],"unclear":[]}"#.utf8), as: RegisterCheck.self).lines(doseUnit: "мл/дка")
    }

    func testEachFindingIsASentenceAndAnUnknownOneIsLeftOut() async throws {
        let said = try await lines(#"{"code":"DOSE_ABOVE","limit":50,"unit":"ml-per-dca"},{"code":"DOSE_BELOW","limit":12.5,"unit":"x"},{"code":"OTHER_CROPS","crop":"пшеница","crops":["лозя","домати"]},{"code":"PERIOD_SHORTER","days":28},{"code":"NUMBER_NOT_FOUND","number":"9999"},{"code":"NOT_ACTIVE"},{"code":"SOMETHING_NEW"}"#)
        XCTAssertEqual(said.count, 6)
        XCTAssertEqual(said[0], "Най-високата разрешена доза за културата е 50 мл/дка.")
        XCTAssertTrue(said[1].hasPrefix("Най-ниската разрешена доза"))
        XCTAssertEqual(said[2], "Продуктът е разрешен за: лозя, домати. Културата „пшеница“ не е сред тях.")
        for sentence in said { XCTAssertTrue(UserMessage.isBulgarianSentence(sentence), sentence) }
    }

    func testTheRegistersDayClosesItsSentenceOnce() async throws {
        let check = try await APIClient.shared.decode(Data(#"{"registerOf":"2026-12-27","findings":[]}"#.utf8), as: RegisterCheck.self)
        XCTAssertFalse(check.asOf.contains(".."), check.asOf)
        XCTAssertTrue(check.asOf.hasSuffix("Записът може да се направи и така."))
    }

    func testAFarmsOwnProductIsAskedByItsId() throws {
        let own = try XCTUnwrap(SprayInRegister(itemID: "i1", product: "Проба", number: "1", crop: "Wheat", dose: 80, unitKey: "ml-per-dca", periodDays: 14))
        XCTAssertTrue(own.path.hasSuffix("/journal/register-check?itemId=i1&crop=Wheat&dose=80&unit=ml-per-dca&periodDays=14"), own.path)
        let typed = try XCTUnwrap(SprayInRegister(itemID: nil, product: "Проба", number: "9001-ПРЗ", crop: "Wheat", dose: 0, unitKey: nil, periodDays: nil))
        XCTAssertTrue(typed.path.contains("?product=") && typed.path.contains("&number=9001"), typed.path)
        XCTAssertFalse(typed.path.contains("dose="))
        XCTAssertNil(SprayInRegister(itemID: "i1", product: "Проба", number: nil, crop: nil, dose: 80, unitKey: nil, periodDays: nil), "no crop, nothing to compare")
    }
}
