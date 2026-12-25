import XCTest
@testable import Agrent

/// A table on the phone (#934; agri-saas #3899). Nothing here reaches a server.
@MainActor
final class TableImportTests: XCTestCase {
    nonisolated private static func row(_ line: Int, hint: String = "null", problems: String = "[]", saves: Bool = true) -> String {
        let save = saves ? #"{"key":"k\#(line)","row":{"amount":\#(line).5,"incurredOn":"2026-06-05"}}"# : "null"
        return #"{"line":\#(line),"values":{"day":"2026-06-05","amount":\#(line).5,"category":"FUEL"},"problems":\#(problems),"hint":\#(hint),"save":\#(save)}"#
    }

    nonisolated private static func table(_ rows: [String], asks: String = "[]") async throws -> TableRead {
        let json = #"""
        {"kind":"costs","headings":["Дата","Сума","Вид"],"columns":{"day":0,"amount":1,"category":2},"missing":[],
         "asks":\#(asks),"dayOrder":null,"rows":[\#(rows.joined(separator: ","))],
         "leftOut":{"totalRows":1,"personalColumns":0,"personalCells":0}}
        """#
        return try await APIClient.shared.decode(Data(json.utf8), as: TableRead.self)
    }

    private actor Server {
        private(set) var choices: [TableChoices] = []
        private(set) var sent: [[String]] = []
        private var endings: [Result<String, any Error>]
        init(_ endings: [Result<String, any Error>] = []) { self.endings = endings }
        func asked(_ said: TableChoices) { choices.append(said) }
        func take(_ rows: [TableRead.Row.Save]) throws -> [SavedTableRow] {
            sent.append(rows.map(\.key))
            let result = try endings.removeFirst().get()
            return rows.map { SavedTableRow(key: $0.key, result: result, code: result == "refused" ? "LOT_CODE_ALREADY_EXISTS" : nil) }
        }
    }

    private let file = DocumentUpload(data: Data("a;b".utf8), fileName: "разходи.csv", mimeType: "text/csv", suggestedName: "разходи")

    private func form(_ table: TableRead, _ server: Server) -> TableImport {
        TableImport(file, delays: [], read: { _, choices in
            await server.asked(choices)
            return table
        }, save: { _, rows in try await server.take(rows) }, changed: { _ in })
    }

    /// One in the costs already is off until the person says otherwise, and a
    /// row with a problem is never sent.
    func testOnlyTheRowsThatAreOnAreSaved() async throws {
        let server = Server([.success("saved")])
        let form = form(try await Self.table([
            Self.row(2), Self.row(3, hint: #""IN_COSTS""#), Self.row(4, problems: #"["AMOUNT_MISSING"]"#, saves: false),
        ]), server)
        await form.read()
        XCTAssertEqual(form.waiting.map(\.line), [2])
        let done = await form.save()
        XCTAssertTrue(done)
        let sent = await server.sent
        XCTAssertEqual(sent, [["k2"]])
        form.toggle(try XCTUnwrap(form.table?.rows[1]))
        XCTAssertEqual(form.waiting.map(\.line), [3])
    }

    /// 25 at a time; after a lost answer the same rows again, never a saved one.
    func testALostAnswerSendsTheRestAgain() async throws {
        let server = Server([.success("saved"), .failure(URLError(.timedOut)), .success("already")])
        let form = form(try await Self.table((2..<32).map { Self.row($0) }), server)
        await form.read()
        let first = await form.save()
        XCTAssertFalse(first)
        XCTAssertEqual(form.failure, TableText.stopped)
        XCTAssertEqual(form.savedCount, 25)
        let second = await form.save()
        XCTAssertTrue(second)
        let sent = await server.sent
        XCTAssertEqual(sent.map(\.count), [25, 5, 5])
        XCTAssertEqual(sent[1], sent[2])
    }

    /// Read another way, a saved row would be another record.
    func testTheColumnsAreFixedOnceARowIsSaved() async throws {
        let server = Server([.success("refused")])
        let form = form(try await Self.table([Self.row(2)], asks: #"["DAY_ORDER"]"#), server)
        await form.read()
        await form.choose { $0.dayOrder = "DMY" }
        await form.choose(column: 0, for: "amount")
        var asked = await server.choices
        XCTAssertEqual(asked.last?.dayOrder, "DMY")
        XCTAssertEqual(asked.last?.columns, ["amount": 0, "category": 2], "the column left the day")
        _ = await form.save()
        XCTAssertEqual(form.waiting.count, 1, "a refused row can be tried again")
        await form.choose { $0.dayOrder = "MDY" }
        asked = await server.choices
        XCTAssertEqual(asked.count, 3)
    }

    /// The row goes back as it came: a rounded figure would be another one.
    func testARowIsSentBackAsItCame() async throws {
        let table = try await Self.table([Self.row(2)])
        let save = try XCTUnwrap(table.rows.first?.save)
        let back = try JSONDecoder().decode(TableRead.Row.Save.self, from: JSONEncoder().encode(save))
        XCTAssertEqual(back, save)
    }

    func testEveryWordIsBulgarian() async throws {
        for code in ["PRODUCT_MISSING", "DAY_ORDER_UNCLEAR", "SOMETHING_NEW"] {
            XCTAssertTrue(UserMessage.isBulgarianSentence(TableText.problem(code)), code)
        }
        XCTAssertEqual(TableText.value(.string("2026-06-05"), of: "day"), BgDate.parseISODay("2026-06-05").map(BgDate.full))
        XCTAssertEqual(TableText.value(.string("FUEL"), of: "category"), "Горива")
        for kind in TableRead.Kind.allCases { XCTAssertTrue(kind.fields.allSatisfy { TableText.field($0) != $0 }) }
    }
}
