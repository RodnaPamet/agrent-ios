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

    /// A farm's public page (#853): the server's `PROFILE` kind, named by the
    /// handle the reporter saw.
    func testAPublicFarmPageIsAProfileNamedByItsHandle() {
        let subject = ReportSubject.profile(handle: "primerna-ferma")
        XCTAssertEqual(subject.kind, "PROFILE")
        XCTAssertEqual(subject.id, "primerna-ferma")
    }

    /// Offered on the page itself, never behind a flag: a notice is a legal
    /// duty (DSA Art 16). Read from the source, as no runtime hook reaches a
    /// toolbar.
    func testThePublicFarmPageOffersAReport() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let page = try String(contentsOf: root.appendingPathComponent("Agrent/PublicFarm/PublicFarmView.swift"),
                              encoding: .utf8)
        XCTAssertTrue(page.contains("struct PublicFarmView"), "positive control: the page moved")
        XCTAssertTrue(page.contains("reporting = .profile(handle: handle)"))
        XCTAssertTrue(page.contains(".sheet(item: $reporting, content: ReportSheet.init)"))
        XCTAssertFalse(page.contains("flags.isOn(SafetyAPI"), "a report is never gated")
    }

    // MARK: - The policy pages in Профил (#853)

    func testThePolicyPagesAreTheWebsPublicPages() {
        XCTAssertEqual(PolicyPage.allCases.map(\.url.absoluteString), [
            "https://app.agrent.bg/privacy",
            "https://app.agrent.bg/terms",
            "https://app.agrent.bg/dsa-contact",
        ])
        for page in PolicyPage.allCases {
            XCTAssertNotNil(page.title.range(of: "\\p{Cyrillic}", options: .regularExpression), page.rawValue)
            XCTAssertEqual(page.spokenNames.first, page.title, "Cyrillic first: \(page.rawValue)")
            XCTAssertTrue(page.spokenNames.count >= 2, page.rawValue)
        }
    }

    func testAMisleadingListingIsOfferedOnAListingOnly() {
        XCTAssertTrue(ReportSubject.listing("l").reasons.contains(.misleadingListing))
        for other in [ReportSubject.exchangeMessage("m"), .directMessage("d"), .channelPost("p"),
                      .profile(handle: "h")] {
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

    /// What App Review is told moderators can do is what the server does
    /// (#899): it has no channel ban, and both copies of the text agree.
    func testTheReviewNotesClaimOnlyWhatModeratorsCanDo() throws {
        let docs = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/app-store")
        let claim = "Moderators can remove a post, a listing, an exchange message or a farm's public page, "
            + "and can suspend or close an account."
        for name in ["review-notes.md", "privacy-and-review.md"] {
            let text = try String(contentsOf: docs.appendingPathComponent(name), encoding: .utf8)
            XCTAssertTrue(text.contains(claim), name)
            XCTAssertFalse(text.contains("ban a user"), name)
        }
    }

    /// App Store Connect's field for the notes takes 4000 bytes; the end of a
    /// longer text would be lost when it is pasted.
    func testTheReviewNotesFitTheirField() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/app-store/review-notes.md")
        let text = try String(contentsOf: file, encoding: .utf8)
        let start = try XCTUnwrap(text.range(of: "<!-- notes -->")).upperBound
        let end = try XCTUnwrap(text.range(of: "<!-- /notes -->")).lowerBound
        let notes = text[start..<end].trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertTrue(notes.contains("USER-GENERATED CONTENT") && notes.contains("THIRD-PARTY DATA"))
        XCTAssertLessThanOrEqual(notes.utf8.count, 4000)
    }

    // MARK: - «Моите сигнали» (agri-saas #3876)

    /// A kind, a reason or a status added later leaves its own line out and
    /// hides neither the report nor the others.
    func testMyReportsAreReadWithWordsNotKnownYet() throws {
        struct Row { let kind, reason, status: String }
        func decoded(_ row: Row) throws -> MyReport {
            let json = #"{"id":"n1","createdAt":0,"subjectKind":"\#(row.kind)","subjectId":"s1","#
                + #""reasonCode":"\#(row.reason)","detail":null,"status":"\#(row.status)"}"#
            return try JSONDecoder().decode(MyReport.self, from: Data(json.utf8))
        }
        let known = try decoded(Row(kind: "CHANNEL_POST", reason: "SPAM", status: "TRIAGED"))
        XCTAssertEqual(known.subject, "Публикация в канал")
        XCTAssertEqual(known.reason, ReportReason.spam.title)
        XCTAssertEqual(known.standing, "Преглежда се")

        let later = try decoded(Row(kind: "LATER", reason: "LATER", status: "LATER"))
        XCTAssertEqual(later.subject, SafetyText.reportTitle)
        XCTAssertNil(later.reason)
        XCTAssertNil(later.standing, "nothing is guessed")
    }

    /// Every kind this app can report comes back with a name.
    func testEveryKindThisAppReportsHasAName() {
        for subject in [ReportSubject.listing("a"), .exchangeMessage("a"), .directMessage("a"), .channelPost("a"),
                        .profile(handle: "a")] {
            XCTAssertNotNil(SafetyText.subjects[subject.kind], subject.kind)
        }
        XCTAssertEqual(Set(SafetyText.statuses.keys), ["RECEIVED", "TRIAGED", "ACTIONED", "REJECTED"])
    }

    /// Never behind the blocking flag, and the sentence after a report names
    /// the row as Профил does.
    func testMyReportsAreAlwaysInProfile() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let profile = try String(contentsOf: root.appendingPathComponent("Agrent/Account/ProfileView.swift"),
                                 encoding: .utf8)
        let row = try XCTUnwrap(profile.range(of: "MyReportsView()"))
        let flag = try XCTUnwrap(profile.range(of: "if flags.isOn(SafetyAPI.blockFlag)"), "positive control")
        XCTAssertLessThan(row.lowerBound, flag.lowerBound)
        XCTAssertTrue(SafetyText.sent.contains("„\(SafetyText.myReports)“"))
    }

    func testAFailedReadOfMyReportsSaysSo() async {
        let store = MyReportsStore(read: { throw Refused() })
        await store.load()
        XCTAssertTrue(store.reports.isFailed)
    }
}
