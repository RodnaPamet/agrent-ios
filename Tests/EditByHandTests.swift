import XCTest
@testable import Agrent

/// An expense and a product changed by hand (#921): the assistant's own forms,
/// opened with nothing proposed.
final class EditByHandTests: XCTestCase {
    /// The product says which unit its minimum is in; one that does not still
    /// reads.
    func testAProductNamesItsUnit() async throws {
        let whole = Data(#"{"id":"i1","name":"Тест","category":"FERTILIZER","defaultUnitId":"u-kg","reorderLevel":200}"#.utf8)
        let product = try await APIClient.shared.decode(whole, as: ProductDetail.self)
        XCTAssertEqual(product.defaultUnitID, "u-kg")
        let bare = try await APIClient.shared.decode(Data(#"{"id":"i1","name":"Тест"}"#.utf8), as: ProductDetail.self)
        XCTAssertNil(bare.defaultUnitID)
    }

    /// Opened and left alone, there is nothing to save and nothing is said to
    /// have been proposed.
    @MainActor
    func testAFormOpenedByHandStartsAsTheRecordIs() async throws {
        let json = Data(#"{"id":"i1","name":"Тест","reorderLevel":200,"quarantinePeriodDays":30}"#.utf8)
        let product = try await APIClient.shared.decode(json, as: ProductDetail.self)
        var edit = ProductEdit(product, unitSymbol: "kg")
        XCTAssertTrue(edit.patch.isEmpty)
        XCTAssertTrue(edit.proposed.all.isEmpty)
        edit.minimumText = "500"
        XCTAssertFalse(edit.patch.isEmpty)
    }
}
