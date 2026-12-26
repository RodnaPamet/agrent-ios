import XCTest
@testable import Agrent

/// The choice per farm (#926). Nothing here reaches the server.
@MainActor
final class FarmNotificationsTests: XCTestCase {
    private typealias API = FarmNotificationsAPI

    private func farm(_ id: String, _ delivery: String) -> API.Farm { .init(farmId: id, farmName: "Ферма \(id)", delivery: delivery) }

    func testTheContract() throws {
        XCTAssertEqual(API.path, "/api/account/notification-preferences")
        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(API.Choice(farmId: "f1", delivery: .daily)))
        XCTAssertEqual(body as? NSDictionary, ["farmId": "f1", "delivery": "DAILY_DIGEST"])
        let read = try JSONDecoder().decode(API.Farm.self, from: Data(
            #"{"farmId":"f1","farmName":"Синтетична","farmSlug":"s","delivery":"WEEKLY"}"#.utf8))
        XCTAssertNil(read.choice, "a choice this build has no name for is not taken for another")
    }

    func testAChoiceIsShownAtOnceAndOnlyForItsFarm() async {
        var sent: [API.Choice] = []
        let store = FarmNotificationsStore(read: { [self.farm("a", "IMMEDIATE"), self.farm("b", "IMMEDIATE")] },
                                           send: { sent.append($0); return self.farm($0.farmId, $0.delivery.rawValue) })
        await store.load()
        await store.choose(.off, for: farm("b", "IMMEDIATE"))
        XCTAssertEqual(store.farms.value?.map(\.delivery), ["IMMEDIATE", "DISABLED"])
        XCTAssertEqual(sent, [.init(farmId: "b", delivery: .off)])
        // The one it already has is not sent again.
        await store.choose(.off, for: farm("b", "DISABLED"))
        XCTAssertEqual(sent.count, 1)
    }

    func testARefusedChoiceIsPutBackAndSaysWhy() async {
        let store = FarmNotificationsStore(read: { [self.farm("a", "DAILY_DIGEST")] }, send: { _ in throw URLError(.notConnectedToInternet) })
        await store.load()
        await store.choose(.off, for: farm("a", "DAILY_DIGEST"))
        XCTAssertEqual(store.farms.value?.map(\.delivery), ["DAILY_DIGEST"])
        XCTAssertEqual(store.failure, UserMessage.text(for: URLError(.notConnectedToInternet)))
        XCTAssertTrue(store.saving.isEmpty)
    }
}
