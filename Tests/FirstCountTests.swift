import XCTest
@testable import Agrent

/// «Преброяване» (#906; agri-saas #3889). Nothing here reaches a server.
@MainActor
final class FirstCountTests: XCTestCase {
    private func view(usedToday: Bool = false, days: String = #"["2026-12-25","2026-12-26"]"#) async throws -> StockCountView {
        let json = #"""
        {"stockUseFrom":null,"days":\#(days),"usedToday":\#(usedToday),"products":[
          {"itemId":"a","name":"Селитра","category":"FERTILIZER","unit":{"id":"u","key":"kg","symbol":"kg"},"onHand":120,"hasLots":true},
          {"itemId":"b","name":"Препарат","category":"PESTICIDE","unit":{"id":"l","key":"l","symbol":"L"},"onHand":0,"hasLots":false}]}
        """#
        return try await APIClient.shared.decode(Data(json.utf8), as: StockCountView.self)
    }

    private actor Server {
        private(set) var sent: [StockCountBody] = []
        private var endings: [Result<StockCountResult, any Error>]
        init(_ endings: [Result<StockCountResult, any Error>]) { self.endings = endings }
        func take(_ body: StockCountBody) throws -> StockCountResult {
            sent.append(body)
            return try endings.removeFirst().get()
        }
    }

    /// What is on the shelf after today's work starts tomorrow.
    func testItOpensOnTheDayTheDiarySays() async throws {
        let morning = FirstCount(try await view())
        XCTAssertEqual(morning.from, "2026-12-25")
        XCTAssertFalse(morning.isAfterWork)
        let evening = FirstCount(try await view(usedToday: true))
        XCTAssertEqual(evening.from, "2026-12-26")
        XCTAssertTrue(evening.isAfterWork)
        let only = FirstCount(try await view(days: #"["2026-12-26"]"#))
        XCTAssertTrue(only.isAfterWork)
    }

    /// An empty field leaves its product as it is, and nought is a count.
    func testOnlyWhatWasCountedIsSent() async throws {
        let count = FirstCount(try await view())
        XCTAssertNil(count.body)
        count["a"].quantity = "0"
        XCTAssertEqual(count.body, StockCountBody(from: "2026-12-25", lines: [.init(itemId: "a", quantity: 0)]))
        count["b"].quantity = "2,5"
        count["b"].price = "14"
        XCTAssertEqual(count.body?.lines.last, .init(itemId: "b", quantity: 2.5, unitCostAmount: 14))
    }

    /// A price only for a first lot, and a figure that does not read stops it.
    func testAFigureThatDoesNotReadIsNotSent() async throws {
        let view = try await view()
        let count = FirstCount(view)
        count["a"].quantity = "5"
        count["a"].price = "9"
        XCTAssertFalse(count.asksPrice(view.products[0]))
        XCTAssertNil(count.body?.lines.first?.unitCostAmount)
        count["b"].quantity = "много"
        XCTAssertNotNil(count.problem(view.products[1]))
        XCTAssertNil(count.body)
    }

    func testAnotherProductCanBeCountedOnce() async throws {
        let count = FirstCount(try await view())
        let item = try XCTUnwrap(StockFixtures.items.first)
        XCTAssertTrue(count.others([item]).contains(item))
        count.add(item)
        count.add(item)
        XCTAssertEqual(count.products.filter { $0.id == item.id }.count, 1)
        XCTAssertTrue(count.others([item]).isEmpty)
    }

    /// The same count twice changes nothing, so a lost answer is asked for again.
    func testALostAnswerIsAskedForAgain() async throws {
        let saved = StockCountResult(stockUseFrom: "2026-12-25", products: [.init(itemId: "a")], settledUses: 2)
        let server = Server([.failure(URLError(.timedOut)), .success(saved)])
        let count = FirstCount(try await view(), delays: [], changed: {}, send: { try await server.take($0) })
        count["a"].quantity = "100"
        let first = await count.save()
        XCTAssertNil(first)
        XCTAssertEqual(count.failure?.isUnknown, true)
        let second = await count.save()
        XCTAssertEqual(second, saved)
        let sent = await server.sent
        XCTAssertEqual(sent[0], sent[1])
    }

    func testTheResultIsSaidInBulgarian() {
        for uses in [0, 1, 3] {
            let text = FirstCount.text(.init(stockUseFrom: "2026-12-25", products: [.init(itemId: "a")], settledUses: uses))
            XCTAssertTrue(UserMessage.isBulgarianSentence(text), text)
        }
    }
}
