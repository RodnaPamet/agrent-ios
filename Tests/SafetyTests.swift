import XCTest
@testable import Agrent

// agrent-ios #755 (owner, 2026-12-10): «Сигнализирай» and «Блокирай
// потребителя» for App Store guideline 1.2. Synthetic ids only.

@MainActor
final class SafetyTests: XCTestCase {

    // MARK: - What a notice names

    func testEachSubjectIsItsOwnServerKind() {
        XCTAssertEqual(ReportSubject.listing("l").kind, "LISTING")
        XCTAssertEqual(ReportSubject.exchangeMessage("m").kind, "MESSAGE")
        XCTAssertEqual(ReportSubject.directMessage("d").kind, "DIRECT_MESSAGE")
        XCTAssertEqual(ReportSubject.channelPost("p").kind, "CHANNEL_POST")
        XCTAssertEqual(ReportSubject.channelPost("p").id, "p")
    }

    func testAMisleadingListingIsOfferedOnAListingOnly() {
        XCTAssertTrue(ReportSubject.listing("l").reasons.contains(.misleadingListing))
        for other in [ReportSubject.exchangeMessage("m"), .directMessage("d"), .channelPost("p")] {
            XCTAssertFalse(other.reasons.contains(.misleadingListing), other.kind)
            XCTAssertEqual(other.reasons.count, ReportReason.allCases.count - 1, other.kind)
        }
    }

    func testEveryReasonIsTheServersCodeAndHasBulgarianWords() {
        XCTAssertEqual(Set(ReportReason.allCases.map(\.rawValue)), [
            "ILLEGAL_CONTENT", "SCAM_OR_FRAUD", "SPAM", "HARASSMENT_OR_HATE",
            "MISLEADING_LISTING", "INTELLECTUAL_PROPERTY", "PERSONAL_DATA", "OTHER",
        ])
        for reason in ReportReason.allCases {
            XCTAssertNotNil(reason.title.range(of: "\\p{Cyrillic}", options: .regularExpression), reason.rawValue)
        }
    }

    func testTheReportBodyIsTheSpecsShape() throws {
        let body = SafetyAPI.FileReport(subjectKind: "CHANNEL_POST", subjectId: "p1", reasonCode: "SPAM", detail: nil)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as? [String: Any]
        XCTAssertEqual(json?["subjectKind"] as? String, "CHANNEL_POST")
        XCTAssertEqual(json?["subjectId"] as? String, "p1")
        XCTAssertEqual(json?["reasonCode"] as? String, "SPAM")
    }

    // MARK: - Who can be blocked

    private func wire(initiatedBy: String, senders: [String]) throws -> DirectConversation {
        let messages = senders.enumerated().map { i, sender in
            #"{"id":"m\#(i)","senderUserId":"\#(sender)","body":"Здравейте","createdAt":"2026-12-10T08:00:0\#(i)Z","deletedAt":null}"#
        }.joined(separator: ",")
        let json = #"{"id":"c1","state":"ACCEPTED","initiatedByUserId":"\#(initiatedBy)","olderCursor":null,"messages":[\#(messages)]}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(DirectConversation.Wire.self, from: Data(json.utf8)).resolved(me: "me")
    }

    func testTheOtherPersonIsWhoeverOpenedItWhenThatWasNotMe() throws {
        XCTAssertEqual(try wire(initiatedBy: "them", senders: ["them"]).counterpartUserID, "them")
    }

    func testOnMyOwnConversationItIsWhoeverWroteBack() throws {
        XCTAssertEqual(try wire(initiatedBy: "me", senders: ["me", "them"]).counterpartUserID, "them")
    }

    func testNobodyIsBlockableUntilTheyHaveWritten() throws {
        XCTAssertNil(try wire(initiatedBy: "me", senders: ["me"]).counterpartUserID)
    }

    func testOnlySomeoneElsesLivePostIsReportable() {
        func post(by author: String, deleted: Bool = false) -> ChannelPost {
            ChannelPost(id: "p", authorUserId: author, body: deleted ? "" : "Текст", kind: "POST",
                        createdAt: Date(), deleted: deleted, resolvedAt: nil, replyCount: 0)
        }
        XCTAssertTrue(post(by: "them").isReportable(by: "me"))
        XCTAssertFalse(post(by: "me").isReportable(by: "me"))
        XCTAssertFalse(post(by: "them", deleted: true).isReportable(by: "me"))
        XCTAssertFalse(post(by: "them").isReportable(by: nil))
    }

    // MARK: - «Блокирани потребители»

    func testABlockDecodesWithAndWithoutAPublishedName() async throws {
        let json = #"{"blocks":[{"blockedUserId":"a","createdAt":"2026-12-10T08:00:00.000Z","name":"Петър"},{"blockedUserId":"b","createdAt":"2026-12-09T08:00:00.000Z"}]}"#
        let list = try await APIClient.shared.decode(Data(json.utf8), as: SafetyAPI.BlockList.self)
        XCTAssertEqual(list.blocks.map(\.name), ["Петър", nil])
    }

    private func block(_ id: String) -> PersonBlock {
        PersonBlock(blockedUserId: id, createdAt: Date(timeIntervalSince1970: 0), name: nil)
    }

    private struct Refused: Error {}

    func testAnUnblockedPersonLeavesTheListOnlyOnceTheServerAgrees() async {
        let store = BlockedPeopleStore(read: { [self] in [block("a"), block("b")] }, lift: { _ in })
        await store.load()
        await store.unblock("a")
        XCTAssertEqual(store.blocks, .loaded([block("b")], .fresh))
        XCTAssertNil(store.failure)
    }

    func testAFailedUnblockKeepsThePersonAndSaysSo() async {
        let store = BlockedPeopleStore(read: { [self] in [block("a")] }, lift: { _ in throw Refused() })
        await store.load()
        await store.unblock("a")
        XCTAssertEqual(store.blocks, .loaded([block("a")], .fresh))
        XCTAssertEqual(store.failure, SafetyText.unblockFailed)
    }
}
