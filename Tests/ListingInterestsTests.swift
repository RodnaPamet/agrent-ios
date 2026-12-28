import XCTest
@testable import Agrent

/// The interests on your own listing's screen, and «Приеми» / «Отхвърли»
/// (#1002). Nothing here reaches the server: both the read and the answer are
/// injected, and the first real press is the owner's.
@MainActor
final class ListingInterestsTests: XCTestCase {

    private final class Seen: @unchecked Sendable {
        var sent: [String] = []
        var reads = 0
    }

    /// The farm's own list with one listing, its first interest in `status`.
    private func listings(_ status: String = "PENDING", contact: String? = nil) throws -> [OwnExchangeListing] {
        let shared = contact == nil ? "null" : #""2026-12-28T09:00:00.000Z""#
        let person = contact.map { #""\#($0)""# } ?? "null"
        return try decoded(#"""
        [{"id":"lst_other","side":"SELL","kind":"CULTURE","commodity":"barley","status":"ACTIVE",
          "createdAt":"2026-12-01T09:00:00.000Z","isOwn":true,"inquiries":[]},
         {"id":"lst_synthetic","side":"SELL","kind":"CULTURE","commodity":"wheat","status":"ACTIVE",
          "createdAt":"2026-12-01T09:00:00.000Z","isOwn":true,"inquiries":[
           {"id":"inq_a","message":"Измислено съобщение.","quantityTonnes":"12.5","status":"\#(status)",
            "createdAt":"2026-12-27T09:00:00.000Z","counterpartyContact":\#(person),"contactSharedAt":\#(shared)},
           {"id":"inq_b","message":"Второ измислено.","quantityTonnes":null,"status":"PENDING",
            "createdAt":"2026-12-27T10:00:00.000Z","counterpartyContact":null,"contactSharedAt":null}]}]
        """#)
    }

    private func decoded(_ json: String) throws -> [OwnExchangeListing] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            return try Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        }
        return try decoder.decode([OwnExchangeListing].self, from: Data(json.utf8))
    }

    private func refusal(_ status: Int, _ code: String?) -> APIClient.APIError {
        .http(status: status, code: code, message: nil, params: nil, retryAfterSeconds: nil)
    }

    // MARK: - Which answers are offered

    func testTheAnswersFollowTheServersRules() {
        XCTAssertEqual(InterestAnswer.offered(.pending, listing: .active, mayWrite: true), [.accept, .decline])
        for closed in [ExchangeListingStatus.expired, .withdrawn, .fulfilled, .unknown] {
            XCTAssertEqual(InterestAnswer.offered(.pending, listing: closed, mayWrite: true), [.decline], "\(closed)")
        }
        for answered in [ExchangeInquiryStatus.accepted, .declined, .unknown] {
            XCTAssertEqual(InterestAnswer.offered(answered, listing: .active, mayWrite: true), [], "\(answered)")
        }
        XCTAssertEqual(InterestAnswer.offered(.pending, listing: .active, mayWrite: false), [], "a reader only reads")
    }

    /// Accepting says before the tap that contacts are shared, and each
    /// question names the other side by what this listing is.
    func testTheQuestionsSayWhatHappens() {
        XCTAssertEqual(InterestAnswer.accept.confirmMessage(side: .sell),
                       "С приемането споделяте контакта от тази обява с купувача, а неговия — с Вас. "
                       + "Това не може да се отмени.")
        XCTAssertTrue(InterestAnswer.accept.confirmMessage(side: .buy).contains("с продавача"))
        XCTAssertTrue(InterestAnswer.decline.confirmMessage(side: .sell).hasPrefix("Купувачът ще бъде уведомен"))
        XCTAssertTrue(InterestAnswer.decline.confirmMessage(side: .buy).hasPrefix("Продавачът ще бъде уведомен"))
        for answer in InterestAnswer.allCases {
            XCTAssertEqual(answer.spokenNames.first, answer.title, "Voice Control: the Bulgarian name first")
            for text in [answer.done, answer.confirmMessage(side: .sell), answer.confirmMessage(side: .buy)] {
                XCTAssertTrue(UserMessage.isBulgarianSentence(text), text)
            }
        }
        for text in [InterestText.empty, InterestText.unread, InterestText.unknown,
                     InterestText.contactMissing(side: .sell), InterestText.contactMissing(side: .buy),
                     UserMessage.bulgarian["INQUIRY_NOT_FOUND"] ?? ""] {
            XCTAssertTrue(UserMessage.isBulgarianSentence(text), text)
        }
    }

    // MARK: - The wire

    func testTheRequestIsTheServersAction() throws {
        XCTAssertTrue(ExchangeAPI.inquiryPath("inq_a").hasSuffix("/exchange/inquiries/inq_a"))
        let accept = try JSONEncoder().encode(["action": InterestAnswer.accept])
        XCTAssertEqual(String(decoding: accept, as: UTF8.self), #"{"action":"ACCEPTED"}"#)
        let decline = try JSONEncoder().encode(["action": InterestAnswer.decline])
        XCTAssertEqual(String(decoding: decline, as: UTF8.self), #"{"action":"DECLINED"}"#)
    }

    /// The contact comes only with the server's consent, and is read then.
    func testTheContactIsReadOnlyOnceShared() throws {
        let waiting = try XCTUnwrap(listings()[1].inquiries.first)
        XCTAssertNil(waiting.counterpartyContact)
        XCTAssertFalse(waiting.contactShared)
        XCTAssertEqual(waiting.quantityTonnes, "12.5")
        let shared = try XCTUnwrap(listings("ACCEPTED", contact: "+359 000 000 000")[1].inquiries.first)
        XCTAssertEqual(shared.counterpartyContact, "+359 000 000 000")
        XCTAssertTrue(shared.contactShared)
    }

    // MARK: - Reading them

    func testOnlyThisListingsInterestsAreShown() async throws {
        let rows = try listings()
        let interests = ListingInterests(read: { rows }, send: { _, _ in })
        let ok = await interests.load(listingID: "lst_synthetic")
        XCTAssertTrue(ok)
        XCTAssertEqual(interests.found?.map(\.id), ["inq_a", "inq_b"])
        // One that is not in the farm's list is «not read», never «none».
        let missing = ListingInterests(read: { rows }, send: { _, _ in })
        let read = await missing.load(listingID: "lst_missing")
        XCTAssertFalse(read)
        XCTAssertNil(missing.found)
        XCTAssertEqual(missing.readFailure, InterestText.unread)
    }

    // MARK: - Answering

    /// The answer goes once, and the list read after it brings the contact.
    func testAcceptingSendsOnceAndShowsTheContact() async throws {
        let seen = Seen()
        let before = try listings(), after = try listings("ACCEPTED", contact: "+359 000 000 000")
        let interests = ListingInterests(read: {
            seen.reads += 1
            return seen.sent.isEmpty ? before : after
        }, send: { id, answer in seen.sent.append("\(id) \(answer.rawValue)") })
        await interests.load(listingID: "lst_synthetic")
        await interests.answer(.accept, to: "inq_a", listingID: "lst_synthetic")
        XCTAssertEqual(seen.sent, ["inq_a ACCEPTED"])
        XCTAssertEqual(seen.reads, 2)
        XCTAssertEqual(interests.found?.map(\.status), [.accepted, .pending], "only the one answered")
        XCTAssertEqual(interests.found?.first?.counterpartyContact, "+359 000 000 000")
        XCTAssertEqual(interests.done, "Заявката е приета.")
        XCTAssertNil(interests.failure)
        XCTAssertNil(interests.sending)
    }

    /// Taken by the server while the read after it fails: the row says so
    /// and offers no second answer.
    func testATakenAnswerShowsEvenWhenTheListCannotBeReadAgain() async throws {
        let seen = Seen()
        let rows = try listings()
        let interests = ListingInterests(read: {
            guard seen.sent.isEmpty else { throw URLError(.notConnectedToInternet) }
            return rows
        }, send: { id, _ in seen.sent.append(id) })
        await interests.load(listingID: "lst_synthetic")
        await interests.answer(.decline, to: "inq_a", listingID: "lst_synthetic")
        XCTAssertEqual(interests.found?.first?.status, .declined)
        XCTAssertEqual(interests.done, "Заявката е отхвърлена.")
        XCTAssertNil(interests.failure)
        XCTAssertNotNil(interests.readFailure, "said under the row, with «Опитай пак»")
    }

    /// A lost answer is decided by the list: there it was taken after all.
    func testALostAnswerIsDecidedByTheList() async throws {
        let seen = Seen()
        let before = try listings(), after = try listings("DECLINED")
        let taken = ListingInterests(read: { seen.sent.isEmpty ? before : after }, send: { id, _ in
            seen.sent.append(id)
            throw URLError(.timedOut)
        })
        await taken.load(listingID: "lst_synthetic")
        await taken.answer(.decline, to: "inq_a", listingID: "lst_synthetic")
        XCTAssertEqual(taken.done, "Заявката е отхвърлена.")
        XCTAssertNil(taken.failure)

        // …and with no list either, nothing is claimed.
        let lost = Seen()
        let unknown = ListingInterests(read: {
            guard lost.sent.isEmpty else { throw URLError(.timedOut) }
            return before
        }, send: { id, _ in
            lost.sent.append(id)
            throw URLError(.timedOut)
        })
        await unknown.load(listingID: "lst_synthetic")
        await unknown.answer(.accept, to: "inq_a", listingID: "lst_synthetic")
        XCTAssertNil(unknown.done)
        XCTAssertEqual(unknown.failure, .init(interestID: "inq_a", text: InterestText.unknown))

        // «Опитай пак» reads the list, and «не знаем» is no longer true.
        lost.sent = []
        let known = await unknown.load(listingID: "lst_synthetic")
        XCTAssertTrue(known)
        XCTAssertNil(unknown.failure)
    }

    /// Answered meanwhile on the web: the refusal is said under its own row,
    /// which now shows the real answer.
    func testARefusalSaysWhyAndShowsWhatIsTrue() async throws {
        let seen = Seen()
        let before = try listings(), after = try listings("DECLINED")
        let refused = refusal(400, "INQUIRY_NOT_PENDING")
        let interests = ListingInterests(read: { seen.sent.isEmpty ? before : after }, send: { id, _ in
            seen.sent.append(id)
            throw refused
        })
        await interests.load(listingID: "lst_synthetic")
        await interests.answer(.accept, to: "inq_a", listingID: "lst_synthetic")
        XCTAssertNil(interests.done)
        XCTAssertEqual(interests.failure, .init(interestID: "inq_a",
                                                text: UserMessage.bulgarian["INQUIRY_NOT_PENDING"] ?? ""))
        XCTAssertEqual(interests.found?.first?.status, .declined)
    }

    // MARK: - The screen

    /// No answer without its question, only on your own listing, and nothing
    /// of it kept on the phone. Read from the source, as a dialog has no
    /// runtime hook.
    func testTheScreenAsksFirstAndKeepsNothing() throws {
        func source(_ path: String) throws -> String {
            SignOutHygieneTests.code(try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent(path), encoding: .utf8))
        }
        let text = try source("Agrent/Exchange/ListingInterests.swift")
        let dialog = try XCTUnwrap(text.range(of: ".confirmationDialog(answer.confirmTitle"), "positive control")
        let press = "interests.answer(answer, to: interestID"
        XCTAssertFalse(text[..<dialog.lowerBound].contains(press), "answered without asking")
        XCTAssertEqual(text[dialog.upperBound...].components(separatedBy: press).count, 2)
        XCTAssertFalse(text.contains("ResponseCache"), "other people's messages reached the disk")
        XCTAssertFalse(text.contains("CachedResource"), "other people's messages reached the disk")

        let screen = try source("Agrent/Exchange/ListingDetailView.swift")
        let own = try XCTUnwrap(screen.range(of: "if shown.isOwn {\n                    ListingInterestsSections("))
        let region = try XCTUnwrap(screen.range(of: "if let region = shown.region"), "positive control")
        XCTAssertLessThan(own.lowerBound, region.lowerBound, "the alert opens here: near the top")
        XCTAssertTrue(screen.contains("guard listing.isOwn, scenePhase == .active, interests.sending == nil else"))
        XCTAssertTrue(screen.contains("await interests.load(listingID: listing.id)"))
        XCTAssertTrue(screen.contains(".task(id: InterestsRead(status: custody.status, isActive: scenePhase == .active))"),
                      "an alert tapped with the offer open leads here again")
        // An accepted interest whose contact could not be read can be read again.
        XCTAssertTrue(text.contains("if found.isEmpty || interests.readFailure != nil {"))
    }
}
