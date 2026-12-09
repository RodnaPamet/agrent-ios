import XCTest
@testable import Agrent

// agri-saas #3474 (owner, 2026-12-09): a parcel's owners — companies by name,
// private owners as a count, the farm's lessor. Synthetic numbers only.

@MainActor
final class ParcelOwnersTests: XCTestCase {

    private func owners(_ state: ParcelOwnersAPI.Owners.State, companies: Int = 1, privateOwners: Int = 0) -> ParcelOwnersAPI.Owners {
        ParcelOwnersAPI.Owners(
            cadastralId: "00000.13.2", state: state,
            companies: (0..<companies).map { .init(name: "Община \($0)", eik: "00002466\($0)", rightType: "собственост", subjectKind: "Община") },
            privateOwners: privateOwners, sourceDate: nil, lease: nil, retryAfterSeconds: state == .pending ? 5 : nil)
    }

    private final class Reads { var count = 0 }

    func testThePathIsTheFarmsAndEscaped() {
        XCTAssertTrue(ParcelOwnersAPI.path("00000.13.2").hasSuffix("/cadastre/parcels/00000.13.2/owners"))
    }

    func testAPendingAnswerIsAskedAgainUntilReady() async {
        let reads = Reads()
        let store = ParcelOwnersStore(cadastralId: "00000.13.2", read: { _ in
            reads.count += 1
            return reads.count < 3 ? self.owners(.pending, companies: 0) : self.owners(.ready)
        }, pause: { _ in })
        await store.load()
        XCTAssertEqual(reads.count, 3)
        XCTAssertEqual(store.owners.value?.state, .ready)
    }

    func testItStopsAskingAfterTheBudget() async {
        let reads = Reads()
        let store = ParcelOwnersStore(cadastralId: "00000.13.2", read: { _ in
            reads.count += 1
            return self.owners(.pending, companies: 0)
        }, pause: { _ in })
        await store.load()
        XCTAssertEqual(reads.count, ParcelOwnersStore.retryBudget + 1)
        XCTAssertEqual(store.owners.value?.state, .pending, "says it is still fetching, not that there is nobody")
    }

    func testAReadyAnswerIsNotAskedAgain() async {
        let reads = Reads()
        let store = ParcelOwnersStore(cadastralId: "00000.13.2", read: { _ in
            reads.count += 1
            return self.owners(.ready)
        }, pause: { _ in })
        await store.load()
        XCTAssertEqual(reads.count, 1)
    }

    func testTheAnswerDecodesFromTheServersShape() async throws {
        let json = #"{"cadastralId":"00000.13.2","state":"ready","companies":[{"name":"Община Примерна","eik":"000024663","rightType":"собственост","subjectKind":"Община"}],"privateOwners":2,"sourceDate":"2026-11-01T00:00:00.000Z","lease":{"lessorName":"Наемодател","lessorEik":null,"endDate":null},"retryAfterSeconds":null}"#
        let owners = try await APIClient.shared.decode(Data(json.utf8), as: ParcelOwnersAPI.Owners.self)
        XCTAssertEqual(owners.privateOwners, 2)
        XCTAssertEqual(owners.companies.first?.eik, "000024663")
        XCTAssertEqual(owners.lease?.lessorName, "Наемодател")
        let unknown = #"{"cadastralId":"x","state":"later","companies":[],"privateOwners":0,"sourceDate":null,"lease":null,"retryAfterSeconds":null}"#
        let later = try await APIClient.shared.decode(Data(unknown.utf8), as: ParcelOwnersAPI.Owners.self)
        XCTAssertEqual(later.state, .unknown)
    }

    func testTheWordsArePlainBulgarian() {
        XCTAssertEqual(ParcelOwnersText.privateOwners(1), "Частно лице")
        XCTAssertEqual(ParcelOwnersText.privateOwners(3), "3 частни лица")
        for text in [ParcelOwnersText.title, ParcelOwnersText.pending, ParcelOwnersText.privateNote, ParcelOwnersText.none,
                     ParcelOwnersText.openRegister, ParcelOwnersText.copied] {
            XCTAssertNil(text.range(of: "[A-Za-z]", options: .regularExpression), text)
        }
    }

    func testTheStripAsksForTheRankedTen() {
        let path = TrendsAPI.topNewsPath(tags: ["wheat", "barley"])
        XCTAssertTrue(path.contains("sort=important"))
        XCTAssertTrue(path.contains("limit=\(NewsStripRules.count)"))
        XCTAssertTrue(path.contains("tags=barley,wheat"), "sorted, as the server keys its cache")
        XCTAssertFalse(TrendsAPI.topNewsPath(tags: []).contains("tags="))
    }
}
