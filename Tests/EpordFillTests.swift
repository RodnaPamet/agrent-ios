import XCTest
@testable import Agrent

/// What «Попълни» types into ЕПОРД (#780): the values, safely quoted, and
/// never the press of «Запиши» — the notice is the farmer's to send.
final class EpordFillTests: XCTestCase {
    private func notice(products: [EpordAPI.Product]) async throws -> (EpordAPI.Notice, EpordAPI.Block) {
        let json = """
        {"id":"n1","startAt":"2026-12-24T05:00:00.000Z","endAt":"2026-12-24T10:00:00.000Z",
         "window":{"state":"open","opensAt":"2026-12-09T05:00:00.000Z","closesAt":"2026-12-21T05:00:00.000Z"},
         "products":[],"createdAt":"2026-12-20T10:00:00.000Z",
         "blocks":[{"blockId":"00000-13-1","areaDka":107.91,"crops":["Пшеница"],"parcels":[{"id":"p1","name":"SYNTH-1"}],"submittedAt":null}]}
        """
        let base = try await APIClient.shared.decode(Data(json.utf8), as: EpordAPI.Notice.self)
        let n = EpordAPI.Notice(id: base.id, startAt: base.startAt, endAt: base.endAt, window: base.window,
                                products: products, blocks: base.blocks, createdAt: base.createdAt)
        return (n, n.blocks[0])
    }

    func testTheScriptCarriesTheValuesInEpordsFormat() async throws {
        let (n, b) = try await notice(products: [EpordAPI.Product(productName: "Децис 100 ЕК", dosePerDka: 7.5, doseUnit: "мл")])
        let script = EpordFill.script(notice: n, block: b)
        // 05:00Z is 07:00 in Sofia in December.
        XCTAssertTrue(script.contains("\"24.12.2026 07:00\""))
        XCTAssertTrue(script.contains("\"24.12.2026 12:00\""))
        XCTAssertTrue(script.contains("\"107.91\""))
        XCTAssertTrue(script.contains("\"Пшеница\""))
        XCTAssertTrue(script.contains("\"Децис 100 ЕК\""))
        XCTAssertTrue(script.contains("\"7.5\""))
        XCTAssertTrue(script.contains("formcontrolname"), "positive control: the form's controls are addressed")
    }

    func testItNeverPressesSave() async throws {
        let (n, b) = try await notice(products: [EpordAPI.Product(productName: "X", dosePerDka: 1)])
        let script = EpordFill.script(notice: n, block: b)
        XCTAssertFalse(script.contains("Запиши"))
        XCTAssertFalse(script.contains("submit"))
        XCTAssertFalse(script.lowercased().contains("type=\"submit\""))
    }

    func testAProductNameCannotBreakOutOfItsString() async throws {
        let hostile = "A\"); alert(1); (\"\n</script>"
        let (n, b) = try await notice(products: [EpordAPI.Product(productName: hostile, dosePerDka: 1)])
        let script = EpordFill.script(notice: n, block: b)
        XCTAssertTrue(script.contains(EpordFill.literal(hostile)))
        XCTAssertFalse(script.contains("A\"); alert(1)"), "the quote reached the script unescaped")
    }

    /// Only ЕПОРД's own page is filled, and the script checks it first too.
    func testOnlyEpordsPageIsFilled() async throws {
        XCTAssertTrue(EpordFill.mayFill(URL(string: "https://epord.bfsa.bg/events/add")), "positive control")
        for other in ["http://epord.bfsa.bg/", "https://epord.bfsa.bg.example.com/", "https://bfsa.bg/",
                      "https://example.com/?epord.bfsa.bg", "about:blank"] {
            XCTAssertFalse(EpordFill.mayFill(URL(string: other)), other)
        }
        XCTAssertFalse(EpordFill.mayFill(nil))

        let (n, b) = try await notice(products: [])
        let script = EpordFill.script(notice: n, block: b)
        let host = try XCTUnwrap(script.range(of: "location.hostname !== \"epord.bfsa.bg\""))
        let form = try XCTUnwrap(script.range(of: "document.querySelector"), "positive control")
        XCTAssertLessThan(host.lowerBound, form.lowerBound, "the page is touched before it is checked")
    }

    func testNumbers() {
        XCTAssertEqual(EpordFill.number(107.909), "107.91")
        XCTAssertEqual(EpordFill.number(12), "12")
        XCTAssertEqual(EpordFill.number(0.1), "0.1")
        XCTAssertEqual(EpordFill.number(7.5), "7.5")
    }
}
