import XCTest
@testable import Agrent

/// «Използвано от склада» (#906; agri-saas #3888), as the server sends it.
final class StockUseTests: XCTestCase {
    private let json = #"""
    {"total":420.5,"currency":"EUR",
     "byCategory":[{"category":"FERTILIZER","amount":300},{"category":"SOMETHING_NEW","amount":120.5}],
     "byCrop":[{"commodity":"wheat","amount":400},{"commodity":null,"amount":20.5}],
     "unpriced":{"count":4,"products":["А","Б","В","Г"],"lots":[]},
     "withoutParcel":0,
     "replacedByTyped":[{"commodity":"wheat","category":"FERTILIZER","amount":50}],
     "otherCurrencies":[],"capped":false}
    """#

    private func use() async throws -> StockUse {
        try await APIClient.shared.decode(Data(json.utf8), as: StockUse.self)
    }

    func testWhatNoCropCarriesAndWhatACostReplacedAreApart() async throws {
        let use = try await use()
        XCTAssertEqual(use.withoutCrop, 20.5)
        XCTAssertEqual(use.byCategory.map(\.category), [.fertilizer, .unknown], "a new kind costs no figure")
        XCTAssertEqual(use.replaced(for: "wheat").map(\.amount), [50])
        XCTAssertTrue(use.replaced(for: "maize").isEmpty)
        XCTAssertFalse(use.isEmpty)
    }

    func testProductsWithNoPriceAreNamedAndNotCounted() async throws {
        let text = StockUseFold.unpricedText(try await use().unpriced)
        XCTAssertTrue(text.hasPrefix("Без цена: А, Б, В и други."), text)
        XCTAssertTrue(UserMessage.isBulgarianSentence(text))
    }
}
