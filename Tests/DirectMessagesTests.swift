import XCTest
@testable import Agrent

/// Personal messages (#593) against agri-saas P8.2's contract. Fixtures are
/// invented; nothing here sends, opens, answers or marks read.
final class DirectMessagesTests: XCTestCase {

    private func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "json")))
    }

    func testThePaths() {
        XCTAssertEqual(DirectMessagesAPI.inboxPath, "/api/social/inbox?source=dm",
                       "only the personal rows; an unknown source is a 400, never a fallback")
        XCTAssertEqual(DirectMessagesAPI.conversationPath("c1"), "/api/social/conversations/c1")
        XCTAssertEqual(DirectMessagesAPI.conversationPath("c1", before: "a+b="),
                       "/api/social/conversations/c1?before=a%2Bb%3D", "the cursor is escaped")
        XCTAssertEqual(DirectMessagesAPI.messagesPath("c1"), "/api/social/conversations/c1/messages")
        XCTAssertEqual(DirectMessagesAPI.readPath("c1"), "/api/social/conversations/c1/read")
        XCTAssertEqual(DirectMessagesAPI.respondPath("c1"), "/api/social/conversations/c1/respond")
        XCTAssertEqual(DirectMessagesAPI.conversationPath("a/b"), "/api/social/conversations/a%2Fb")
        XCTAssertEqual(DirectMessagesAPI.photosPath("c1"), "/api/social/conversations/c1/photos")
        XCTAssertEqual(DirectMessagesAPI.photoPath("m1"), "/api/social/messages/m1/photo")
    }

    func testTheInboxKeepsPersonalRowsAndDropsWhatItCannotRead() async throws {
        let rows = try await DirectMessagesAPI.decodeInbox(fixture("dm-inbox"))
        XCTAssertEqual(rows.map(\.id), ["dmc_synthetic_1", "dmc_synthetic_2"])
        XCTAssertEqual(rows[0].awaitingMyAnswer, true)
        XCTAssertTrue(rows[0].unread)
        XCTAssertEqual(rows[0].name, "Синтетична ферма")
        XCTAssertEqual(rows[0].preview, "Здравейте, имате ли семена за продан?")
        XCTAssertNil(rows[1].awaitingMyAnswer)
        XCTAssertEqual(rows[1].name, "Лично съобщение", "no one to name: a name that says what it is")
        XCTAssertEqual(rows[1].preview, "Снимка", "no words: a photo")

        // An exchange row, or one missing its id, costs that row only.
        let mixed = Data("""
        {"items":[
          {"source":"exchange","id":"thr_1","lastMessageAt":"2026-11-13T09:00:00.000Z","lastReadAt":null,"unread":true,"awaitingMyAnswer":null,"title":null},
          {"source":"dm","lastMessageAt":"2026-11-13T09:00:00.000Z","unread":true},
          {"source":"dm","id":"dmc_ok","lastMessageAt":"2026-11-13T09:00:00.000Z","lastReadAt":null,"unread":false,"awaitingMyAnswer":false,"title":"Ферма"}
        ],"nextCursor":null,"hasMore":false}
        """.utf8)
        let kept = try await DirectMessagesAPI.decodeInbox(mixed)
        XCTAssertEqual(kept.map(\.id), ["dmc_ok"])
    }

    func testMineIsWorkedOutFromThePersonsID() async throws {
        let mine = try await DirectMessagesAPI.decodeConversation(fixture("dm-conversation"), me: "usr_fixture_other")
        XCTAssertEqual(mine.messages.map(\.mine), [true])
        XCTAssertTrue(mine.openedByMe)

        let theirs = try await DirectMessagesAPI.decodeConversation(fixture("dm-conversation"), me: "usr_fixture_owner")
        XCTAssertEqual(theirs.messages.map(\.mine), [false])
        XCTAssertFalse(theirs.openedByMe)
        XCTAssertEqual(theirs.messages.first?.speaker, .counterparty, "two people: never a colleague")

        let unknown = try await DirectMessagesAPI.decodeConversation(fixture("dm-conversation"), me: nil)
        XCTAssertEqual(unknown.messages.map(\.mine), [false], "unknown person: nothing is claimed as mine")
        XCTAssertFalse(unknown.openedByMe)
    }

    func testARequestIsAnsweredByTheOtherSideAndHoldsOneMessage() async throws {
        let received = try await DirectMessagesAPI.decodeConversation(fixture("dm-conversation"), me: "usr_fixture_owner")
        XCTAssertEqual(received.state, .request)
        XCTAssertTrue(received.awaitingMyAnswer)
        XCTAssertFalse(received.waitingForAnswer)

        let sent = try await DirectMessagesAPI.decodeConversation(fixture("dm-conversation"), me: "usr_fixture_other")
        XCTAssertFalse(sent.awaitingMyAnswer, "waiting is not owing")
        XCTAssertTrue(sent.waitingForAnswer, "my request already holds its one message")
    }

    func testARemovedMessageIsATombstone() async throws {
        let data = Data("""
        {"id":"c","state":"ACCEPTED","initiatedByUserId":"u1","lastMessageAt":null,"olderCursor":null,"hasOlder":false,"lastReadAt":null,
         "messages":[{"id":"m1","senderUserId":"u1","body":"скрито","createdAt":"2026-11-13T09:00:00.000Z","editedAt":null,"deletedAt":"2026-11-13T09:01:00.000Z","reactions":[],"attachment":null,"linkCard":null,"replyTo":null}]}
        """.utf8)
        let page = try await DirectMessagesAPI.decodeConversation(data, me: "u2")
        XCTAssertEqual(page.messages.first?.isTombstone, true)
        XCTAssertNil(page.messages.first?.body, "a removed message's text is never shown")
    }

    /// #681: a photograph with no caption is `body: null` on the wire and is a
    /// live message — the tombstone is `deletedAt`, never the empty body.
    func testAPhotoWithNoCaptionIsAMessageNotATombstone() async throws {
        let data = Data("""
        {"id":"c","state":"ACCEPTED","initiatedByUserId":"u1","lastMessageAt":null,"olderCursor":null,"hasOlder":false,"lastReadAt":null,
         "messages":[
          {"id":"m1","senderUserId":"u1","body":null,"createdAt":"2026-11-13T09:00:00.000Z","editedAt":null,"deletedAt":null,"reactions":[],"attachment":{"mime":"image/jpeg","bytes":1200},"linkCard":null,"replyTo":null},
          {"id":"m2","senderUserId":"u1","body":"нивата днес","createdAt":"2026-11-13T09:01:00.000Z","editedAt":null,"deletedAt":null,"reactions":[],"attachment":{"mime":"image/jpeg","bytes":1300},"linkCard":null,"replyTo":null},
          {"id":"m3","senderUserId":"u1","body":"","createdAt":"2026-11-13T09:02:00.000Z","editedAt":null,"deletedAt":"2026-11-13T09:03:00.000Z","reactions":[],"attachment":null,"linkCard":null,"replyTo":null}
         ]}
        """.utf8)
        let page = try await DirectMessagesAPI.decodeConversation(data, me: "u1")

        XCTAssertEqual(page.messages.map(\.isTombstone), [false, false, true])
        XCTAssertNil(page.messages[0].body, "no words were sent with it")
        XCTAssertEqual(page.messages.map(\.extras.hasPhoto), [true, true, false])
        XCTAssertEqual(page.messages[1].body, "нивата днес", "the caption alone; the picture is drawn")
        XCTAssertEqual(MessageBubble.spokenBody(page.messages[0]), "Снимка", "never a silent bubble")
        XCTAssertEqual(MessageBubble.spokenBody(page.messages[1]), "Снимка, нивата днес")
        XCTAssertEqual(MessageBubble.spokenBody(page.messages[2]), "Съобщението е изтрито")
        XCTAssertFalse(page.messages[0].tombstoned().extras.hasPhoto, "a removed photo is not fetched")
        XCTAssertTrue(page.messages[0].mayRetract, "the sender can still retract their own photo")
        XCTAssertNil(page.messages[2].body)
    }

    func testTheInboxMergesBothKindsNewestFirst() throws {
        let earlier = try XCTUnwrap(BgDate.parseInstant("2026-11-12T10:00:00.000Z"))
        let later = try XCTUnwrap(BgDate.parseInstant("2026-11-13T10:00:00.000Z"))
        let direct = [DirectInboxItem(id: "d1", lastMessageAt: later, unread: false, awaitingMyAnswer: nil, title: nil),
                      DirectInboxItem(id: "d2", lastMessageAt: earlier, unread: false, awaitingMyAnswer: nil, title: nil)]
        XCTAssertEqual(InboxEntry.merged([], direct).map(\.id), ["dm:d1", "dm:d2"])
        XCTAssertEqual(InboxEntry.merged([], []).count, 0)
    }

    func testTheSendBodyCarriesItsKey() throws {
        let body = SendDirectMessage(body: "Здравейте", idempotencyKey: "k1")
        let json = try XCTUnwrap(String(data: JSONEncoder().encode(body), encoding: .utf8))
        XCTAssertTrue(json.contains("\"idempotencyKey\":\"k1\""), "a repeat with this key returns the first message")
    }
}

/// Who a direct message is from (owner ruling 2026-12-22, agri-saas #3772):
/// the published name and the farm, either alone, or «Потребител». Synthetic
/// names and farms only.
final class DirectSenderIdentityTests: XCTestCase {
    private func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    func testTheLabelIsNameAndFarmOrWhicheverThereIs() {
        XCTAssertEqual(DirectWords.person(displayName: "Иван Тестов", farmName: "Тестово стопанство"),
                       "Иван Тестов, Тестово стопанство")
        XCTAssertEqual(DirectWords.person(displayName: "Иван Тестов", farmName: nil), "Иван Тестов")
        XCTAssertEqual(DirectWords.person(displayName: nil, farmName: "Тестово стопанство"), "Тестово стопанство")
        XCTAssertEqual(DirectWords.person(displayName: "  ", farmName: ""), "Потребител", "never empty")
        XCTAssertEqual(DirectWords.person(displayName: nil, farmName: nil), "Потребител")
    }

    func testTheInboxNamesThePersonAndShowsTheTitleAsThePreview() throws {
        let json = #"""
        {"items":[
          {"source":"dm","id":"d1","lastMessageAt":"2026-12-22T08:00:00.000Z","unread":true,"awaitingMyAnswer":null,
           "title":"Имате ли люцерна?","counterparty":{"userId":"u-2","displayName":null,"farmName":"Тестово стопанство"}},
          {"source":"dm","id":"d2","lastMessageAt":"2026-12-22T07:00:00.000Z","unread":false,"awaitingMyAnswer":null,
           "title":"Колко струва тонът?"}
        ],"nextCursor":null,"hasMore":false}
        """#
        let rows = try decoder().decode(DirectInboxPage.self, from: Data(json.utf8)).items.compactMap(\.value)
        // With no counterparty, `title` is still a message (inbox.ts), so it
        // is never shown as the name.
        XCTAssertEqual(rows.map(\.name), ["Тестово стопанство", "Лично съобщение"])
        XCTAssertEqual(rows.map(\.preview), ["Имате ли люцерна?", "Колко струва тонът?"])
    }

    /// Both come with no text; the server says which it is (agri-saas #3859).
    /// One that does not say is a photo, as before.
    func testADeletedMessageIsNotCalledAPhoto() throws {
        let json = #"""
        {"items":[
          {"source":"dm","id":"gone","lastMessageAt":"2026-12-22T08:00:00.000Z","title":null,"newestDeleted":true},
          {"source":"dm","id":"photo","lastMessageAt":"2026-12-22T08:00:00.000Z","title":null,"newestDeleted":false},
          {"source":"dm","id":"old","lastMessageAt":"2026-12-22T08:00:00.000Z","title":null}
        ],"nextCursor":null,"hasMore":false}
        """#
        let rows = try decoder().decode(DirectInboxPage.self, from: Data(json.utf8)).items.compactMap(\.value)
        XCTAssertEqual(rows.map(\.preview), [ChatWords.deleted, ChatWords.photo, ChatWords.photo])
    }

    func testAnUnreadableCounterpartyCostsTheNameNotTheRow() throws {
        let json = #"""
        {"items":[{"source":"dm","id":"d1","lastMessageAt":"2026-12-22T08:00:00.000Z","unread":false,
                   "title":"Имате ли люцерна?","counterparty":{"displayName":7}}],"nextCursor":null,"hasMore":false}
        """#
        let rows = try decoder().decode(DirectInboxPage.self, from: Data(json.utf8)).items.compactMap(\.value)
        XCTAssertEqual(rows.map(\.id), ["d1"])
        XCTAssertEqual(rows.first?.name, "Лично съобщение")
        XCTAssertEqual(rows.first?.preview, "Имате ли люцерна?")
    }

    func testTheConversationNamesTheOtherPersonAndTheirMessages() throws {
        let json = #"""
        {"id":"c1","state":"ACCEPTED","initiatedByUserId":"them","olderCursor":null,
         "counterparty":{"userId":"them","displayName":"Иван Тестов","farmName":"Тестово стопанство"},
         "messages":[
          {"id":"m1","senderUserId":"them","body":"Здравейте","createdAt":"2026-12-22T08:00:00Z","deletedAt":null,
           "sender":{"displayName":"Иван Тестов","farmName":"Тестово стопанство"}},
          {"id":"m2","senderUserId":"me","body":"Добър ден","createdAt":"2026-12-22T08:01:00Z","deletedAt":null,
           "sender":{"displayName":null,"farmName":"Моето стопанство"}},
          {"id":"m3","senderUserId":"them","body":null,"createdAt":"2026-12-22T08:02:00Z","deletedAt":"2026-12-22T08:03:00Z",
           "sender":{"displayName":null,"farmName":null}}]}
        """#
        let page = try decoder().decode(DirectConversation.Wire.self, from: Data(json.utf8)).resolved(me: "me")
        XCTAssertEqual(page.counterparty?.label, "Иван Тестов, Тестово стопанство")
        XCTAssertEqual(page.messages[0].displayName, "Иван Тестов, Тестово стопанство")
        XCTAssertNil(page.messages[1].senderName, "mine stays «Вие»")
        XCTAssertEqual(page.messages[2].senderName, "Потребител", "a deleted message keeps its sender")
        XCTAssertEqual(page.messages[2].tombstoned().senderName, "Потребител")
    }

    /// An older server sends neither field: the page decodes and the
    /// caption says «the other side», as before.
    func testAnOlderServerStillDecodes() throws {
        let json = #"""
        {"id":"c1","state":"ACCEPTED","initiatedByUserId":"them","olderCursor":null,
         "messages":[{"id":"m1","senderUserId":"them","body":"Здравейте","createdAt":"2026-12-22T08:00:00Z","deletedAt":null}]}
        """#
        let page = try decoder().decode(DirectConversation.Wire.self, from: Data(json.utf8)).resolved(me: "me")
        XCTAssertNil(page.counterparty)
        XCTAssertNil(page.messages[0].senderName)
        XCTAssertEqual(page.counterpartUserID, "them")
    }

    /// «Видяно» (agri-saas #3859): only what the server says, and nothing
    /// from one before the field, on null, or on a shape this cannot read.
    func testTheReadReceipt() throws {
        func page(_ receipt: String) throws -> DirectConversation {
            let json = #"{"id":"c1","state":"ACCEPTED","initiatedByUserId":"me","olderCursor":null,"messages":[]"#
                + receipt + "}"
            return try decoder().decode(DirectConversation.Wire.self, from: Data(json.utf8)).resolved(me: "me")
        }
        let seen = try XCTUnwrap(page(#","readReceipt":{"messageId":"m2","readAt":"2026-12-28T12:32:10Z"}"#).readReceipt)
        XCTAssertEqual(seen.messageID, "m2")
        XCTAssertEqual(seen.text(now: seen.readAt), "Видяно \(BgDate.time(seen.readAt))")
        XCTAssertNil(try page("").readReceipt)
        XCTAssertNil(try page(#","readReceipt":null"#).readReceipt)
        XCTAssertNil(try page(#","readReceipt":"yes""#).readReceipt)
    }

    /// Under the message it names and no other, mine and still there.
    func testTheReceiptGoesUnderOneMessage() {
        let at = Date(timeIntervalSince1970: 1)
        let receipt = ReadReceipt(messageID: "m2", readAt: at)
        let page = DirectConversation(id: "c1", state: .accepted, openedByMe: true, messages: [], olderCursor: nil,
                                      readReceipt: receipt)
        func under(_ id: String, mine: Bool = true, deleted: Bool = false) -> ReadReceipt? {
            page.receipt(under: DirectMessage(id: id, mine: mine, body: "х", createdAt: at, deleted: deleted))
        }
        XCTAssertEqual(under("m2"), receipt)
        XCTAssertNil(under("m1"))
        XCTAssertNil(under("m2", mine: false))
        XCTAssertNil(under("m2", deleted: true))
    }

    /// A photo that is not there is not announced as one that is.
    func testAFailedPhotoSaysSo() {
        let photo = DirectMessage(id: "m1", mine: false, body: nil, createdAt: Date(timeIntervalSince1970: 1),
                                  extras: ChatExtras(hasPhoto: true))
        XCTAssertEqual(MessageBubble.spokenBody(photo), "Снимка")
        XCTAssertEqual(MessageBubble.spokenBody(photo, photoFailure: "Снимката вече не е достъпна."),
                       "Снимка, Снимката вече не е достъпна")
    }

    /// Профил's switch: drawn only when the server has the setting, and kept
    /// when the held person is rebuilt.
    func testTheReadReceiptSetting() async throws {
        func me(_ more: String) async throws -> CurrentUser {
            try await MeAPI.decode(from: Data(#"{"user":{"id":"u1","role":"OWNER"\#(more)},"featureFlags":{}}"#.utf8))
        }
        let off = try await me(#","readReceipts":false"#)
        XCTAssertEqual(off.readReceipts, false)
        XCTAssertEqual(off.inFarm(role: "ADMIN").readReceipts, false)
        let older = try await me("")
        XCTAssertNil(older.readReceipts)
    }

    /// Blocking stays for someone who has written, though the server now
    /// names them first.
    func testANamedButSilentPersonIsStillNotBlockable() throws {
        let json = #"""
        {"id":"c1","state":"REQUEST","initiatedByUserId":"me","olderCursor":null,
         "counterparty":{"userId":"them","displayName":null,"farmName":"Тестово стопанство"},
         "messages":[{"id":"m1","senderUserId":"me","body":"Здравейте","createdAt":"2026-12-22T08:00:00Z","deletedAt":null}]}
        """#
        let page = try decoder().decode(DirectConversation.Wire.self, from: Data(json.utf8)).resolved(me: "me")
        XCTAssertEqual(page.counterparty?.userId, "them", "positive control: the server named them")
        XCTAssertNil(page.counterpartUserID)
    }

    /// My own request before they write: no id, but the name still shows,
    /// and nobody is blockable yet.
    func testACounterpartyWithNoIdStillNamesThePerson() throws {
        let json = #"""
        {"id":"c1","state":"REQUEST","initiatedByUserId":"me","olderCursor":null,
         "counterparty":{"userId":null,"displayName":null,"farmName":"Тестово стопанство"},
         "messages":[{"id":"m1","senderUserId":"me","body":"Здравейте","createdAt":"2026-12-22T08:00:00Z","deletedAt":null}]}
        """#
        let page = try decoder().decode(DirectConversation.Wire.self, from: Data(json.utf8)).resolved(me: "me")
        XCTAssertEqual(page.counterparty?.label, "Тестово стопанство")
        XCTAssertNil(page.counterparty?.userId)
        XCTAssertNil(page.counterpartUserID)

        let inbox = #"""
        {"items":[{"source":"dm","id":"d1","lastMessageAt":"2026-12-22T08:00:00.000Z","unread":false,"title":"Здравейте",
                   "counterparty":{"userId":null,"displayName":null,"farmName":null}}],"nextCursor":null,"hasMore":false}
        """#
        let rows = try decoder().decode(DirectInboxPage.self, from: Data(inbox.utf8)).items.compactMap(\.value)
        XCTAssertEqual(rows.first?.name, "Потребител", "a counterparty with nothing known is still a person")
        XCTAssertEqual(rows.first?.preview, "Здравейте")
    }

    func testTheFarmTravelsWithOpenAndSendOnlyWhenThereIsOne() throws {
        XCTAssertEqual(DirectMessagesAPI.openBody(handle: "test-farm", farmSlug: "my-farm"),
                       ["handle": "test-farm", "tenantSlug": "my-farm"])
        XCTAssertEqual(DirectMessagesAPI.openBody(handle: "test-farm", farmSlug: nil), ["handle": "test-farm"])
        XCTAssertEqual(DirectMessagesAPI.openBody(handle: "test-farm", farmSlug: ""), ["handle": "test-farm"])

        func json(_ body: SendDirectMessage) throws -> [String: Any] {
            try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as? [String: Any])
        }
        XCTAssertEqual(try json(SendDirectMessage(body: "Здравейте", idempotencyKey: "k1", farmSlug: "my-farm"))["tenantSlug"]
                       as? String, "my-farm")
        XCTAssertNil(try json(SendDirectMessage(body: "Здравейте", idempotencyKey: "k1"))["tenantSlug"],
                     "left out, not null")
    }

    /// The farm is the one the screen opened under: a retry of the same key
    /// carries it even if another farm is active by then.
    func testTheTransportKeepsTheFarmItWasOpenedUnder() {
        let saved = ActiveFarm.shared.farm
        defer { ActiveFarm.shared.set(saved) }
        ActiveFarm.shared.set(Farm(slug: "first-farm", name: nil))
        let transport = DirectChatTransport(conversationID: "c1", me: "me")
        ActiveFarm.shared.set(Farm(slug: "second-farm", name: nil))
        XCTAssertEqual(transport.farmSlug, "first-farm")
        XCTAssertEqual(DirectChatTransport(conversationID: "c1", me: "me").farmSlug, "second-farm",
                       "positive control: a new screen takes the farm active now")
    }

    func testRefusedFarmIsSaidInBulgarian() {
        let error = APIClient.APIError.http(status: 403, code: "NOT_A_MEMBER_OF_THAT_FARM", message: nil)
        let text = UserMessage.text(for: error)
        XCTAssertTrue(text.hasPrefix("Не сте член на това стопанство"), text)
        XCTAssertTrue(text.hasSuffix("."))
    }

    /// Not a DM code; carried here because this branch touches the table.
    func testOwnerManagementIsSaidInTheServersWords() {
        let error = APIClient.APIError.http(status: 403, code: "OWNER_MANAGEMENT_REQUIRED", message: nil)
        XCTAssertEqual(UserMessage.text(for: error),
                       "Само собственик на стопанството може да променя членството на друг собственик.")
    }
}
