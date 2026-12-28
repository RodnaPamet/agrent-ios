import XCTest
@testable import Agrent

/// What a direct message carries besides its words (agri-saas #3859), against
/// the server's shapes. Invented people and messages; nothing is sent.
final class ChatExtrasTests: XCTestCase {

    /// One message of an accepted conversation, with `fields` laid over it.
    private func message(_ fields: String, me: String = "me") async throws -> DirectMessage {
        let data = Data("""
        {"id":"c","state":"ACCEPTED","initiatedByUserId":"them","olderCursor":null,
         "messages":[{"id":"m1","senderUserId":"them","body":"Здравейте","createdAt":"2026-12-28T09:00:00.000Z",
                      "deletedAt":null,\(fields)}]}
        """.utf8)
        let page = try await DirectMessagesAPI.decodeConversation(data, me: me)
        return try XCTUnwrap(page.messages.first, "the message was lost")
    }

    // MARK: - Reactions

    func testReactionsAreOneEntryAnEmoji() async throws {
        let read = try await message("""
        "reactions":[{"userId":"them","emoji":"👍"},{"userId":"me","emoji":"🙏"},{"userId":"me","emoji":"👍"}]
        """)
        XCTAssertEqual(read.extras.reactions, [ChatReaction(emoji: "👍", count: 2, mine: true),
                                               ChatReaction(emoji: "🙏", count: 1, mine: true)])
    }

    /// One the phone cannot read costs that reaction, never the message.
    func testAnUnreadableReactionCostsItselfAlone() async throws {
        let one = try await message(#""reactions":[{"userId":"them"},{"userId":"them","emoji":"😮"}]"#)
        XCTAssertEqual(one.extras.reactions, [ChatReaction(emoji: "😮", count: 1, mine: false)])
        let odd = try await message(#""reactions":"none""#)
        XCTAssertEqual(odd.extras.reactions, [])
        XCTAssertEqual(odd.body, "Здравейте")
    }

    func testAReactionGoesOnAndComesOff() {
        let none = ChatExtras()
        let mine = none.reacting("👍", on: true)
        XCTAssertEqual(mine.reactions, [ChatReaction(emoji: "👍", count: 1, mine: true)])
        XCTAssertEqual(mine.reacting("👍", on: true), mine, "twice on is once")
        XCTAssertEqual(mine.reacting("👍", on: false), none)
        XCTAssertEqual(none.reacting("👍", on: false), none)

        let both = ChatExtras(reactions: [ChatReaction(emoji: "👍", count: 2, mine: true)])
        XCTAssertEqual(both.reacting("👍", on: false).reactions, [ChatReaction(emoji: "👍", count: 1, mine: false)],
                       "theirs stays")
    }

    func testEveryReactionHasAWordToSay() {
        for offered in ChatReaction.offered {
            XCTAssertLessThanOrEqual(offered.emoji.utf16.count, 16, "the server's limit")
            XCTAssertNotNil(offered.name.range(of: "[А-я]", options: .regularExpression))
        }
        XCTAssertEqual(ChatReaction(emoji: "👍", count: 1, mine: true).spoken, "Реакция 👍 Харесвам, от Вас")
        XCTAssertEqual(ChatReaction(emoji: "🌾", count: 1, mine: false).spoken, "Реакция 🌾, от другата страна",
                       "one put on from the web still has a name")
    }

    /// The web and the phone may write the heart differently; it is one chip,
    /// and mine is taken off as I wrote it.
    func testAHeartWrittenTwoWaysIsOne() throws {
        let plain = "\u{2764}", coloured = "\u{2764}\u{FE0F}"
        XCTAssertFalse(plain == coloured, "positive control: two texts to the server")
        XCTAssertTrue(ChatReaction.same(plain, coloured))
        XCTAssertFalse(ChatReaction.same(plain, "👍"))
        XCTAssertEqual(ChatReaction.name(plain), "Сърце")
        let decoder = JSONDecoder()
        let given = try decoder.decode([DirectConversation.Wire.Message.Reaction].self, from: Data("""
        [{"userId":"them","emoji":"\(plain)"},{"userId":"me","emoji":"\(coloured)"}]
        """.utf8))
        let grouped = DirectConversation.Wire.grouped(given, me: "me")
        XCTAssertEqual(grouped, [ChatReaction(emoji: coloured, count: 2, mine: true)])
    }

    /// The long press has a button beside it with the same list: Voice
    /// Control has no word for a long press.
    func testTheLongPressAndTheButtonHoldOneList() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let bubble = try String(contentsOf: root.appendingPathComponent("Agrent/ChatKit/MessageBubble.swift"),
                                encoding: .utf8)
        XCTAssertTrue(bubble.contains(".contextMenu { menuItems }"))
        XCTAssertTrue(bubble.contains("Menu { menuItems } label: {"))
        XCTAssertTrue(bubble.contains(".accessibilityInputLabels(A11y.Spoken.messageActions)"))
    }

    // MARK: - Edited, quotes, link cards

    func testAnEditedMessageSaysSo() async throws {
        let edited = try await message(#""editedAt":"2026-12-28T09:05:00.000Z""#)
        XCTAssertTrue(edited.extras.edited)
        let never = try await message(#""editedAt":null"#)
        XCTAssertFalse(never.extras.edited)

        let changed = never.edited("Добър ден")
        XCTAssertEqual(changed.body, "Добър ден")
        XCTAssertTrue(changed.extras.edited)
        XCTAssertEqual(changed.createdAt, never.createdAt, "it keeps its place")
    }

    func testAQuoteSaysWhoseWordsAndWhat() async throws {
        let mine = try await message(#""replyTo":{"id":"m0","senderUserId":"me","body":"Имате ли сено?","deleted":false}"#)
        XCTAssertEqual(mine.extras.quote, ChatQuote(author: "Вие", mine: true, body: "Имате ли сено?", deleted: false))
        XCTAssertEqual(MessageBubble.spokenBody(mine), "Отговор на Ваше съобщение: Имате ли сено?, Здравейте")

        let photo = try await message(#""replyTo":{"id":"m0","senderUserId":"them","body":null,"deleted":false}"#)
        XCTAssertEqual(photo.extras.quote?.text, "Снимка")
        XCTAssertEqual(photo.extras.quote?.author, "Отсрещната страна", "an older server gives no name")
        let gone = try await message(#""replyTo":{"id":"m0","senderUserId":"them","body":null,"deleted":true}"#)
        XCTAssertEqual(gone.extras.quote?.text, "Съобщението е премахнато")
        let none = try await message(#""replyTo":null"#)
        XCTAssertNil(none.extras.quote)
    }

    /// A name is the sender's to choose: one that says «Вие» is not believed
    /// in a quote either.
    func testANameCannotPassAQuoteOffAsMine() {
        let author = DirectMessage.author(mine: false, identity: DmPersonIdentity(displayName: "Вие", farmName: nil))
        XCTAssertEqual(author, "Отсрещната страна")
    }

    func testALinkCardShowsWhereItLeads() async throws {
        let read = try await message("""
        "linkCard":{"url":"https://example.org/a","title":"Официална страница","description":null,"fetchedAt":null}
        """)
        XCTAssertEqual(read.extras.link?.host, "example.org", "the title is the page's to choose, the address is not")
        XCTAssertEqual(read.extras.link?.spoken, "Връзка: Официална страница, example.org")
        let odd = try await message(#""linkCard":{"url":"javascript:alert(1)","title":"x","description":null}"#)
        XCTAssertNil(odd.extras.link)
        XCTAssertEqual(odd.body, "Здравейте")
    }

    func testOnlyAnAddressTheServerTakesGoesWithAMessage() {
        XCTAssertEqual(ChatLinkCard.address(in: "Вижте https://example.org/a?b=1, моля."), "https://example.org/a?b=1")
        XCTAssertEqual(ChatLinkCard.address(in: "http://example.org и https://example.net/x"), "https://example.net/x")
        for none in ["Здравейте", "http://example.org", "example.org", "https://user:pw@example.org/",
                     "https://localhost/a", "пишете на x@example.org", "https://example.org/" + String(repeating: "a", count: 2000)] {
            XCTAssertNil(ChatLinkCard.address(in: none), none)
        }
    }

    func testTheSendCarriesTheQuoteAndTheLinkOnlyWhenThereAre() throws {
        func json(_ body: SendDirectMessage) throws -> [String: Any] {
            try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as? [String: Any])
        }
        let full = try json(SendDirectMessage(body: "https://example.org/a", idempotencyKey: "k", replyTo: "m0"))
        XCTAssertEqual(full["replyToMessageId"] as? String, "m0")
        XCTAssertEqual(full["linkUrl"] as? String, "https://example.org/a")
        let plain = try json(SendDirectMessage(body: "Здравейте", idempotencyKey: "k"))
        XCTAssertEqual(Set(plain.keys), ["body", "idempotencyKey"], "left out, not null: a null is a 400")
    }

    @MainActor
    func testAQuoteGoesWithOneSendUnderAKeyOfItsOwn() async {
        RateLimitPause.messages.reset()
        let transport = FakeChatTransport()
        let engine = ChatEngine(threadID: "c1", transport: transport)
        let first = DirectMessage(id: "m0", mine: false, body: "Имате ли сено?", createdAt: Date(timeIntervalSince1970: 1))
        engine.draft = "Да"
        transport.sendErrors = [URLError(.timedOut), URLError(.timedOut)]
        await engine.send()
        engine.reply(to: first)
        await engine.send()
        await engine.send()
        XCTAssertEqual(transport.sends.map(\.replyTo), [nil, "m0", "m0"])
        XCTAssertNotEqual(transport.sends[0].key, transport.sends[1].key, "another quote is another message")
        XCTAssertEqual(transport.sends[1].key, transport.sends[2].key, "a retry is not")
        XCTAssertNil(engine.replyTo, "gone with the message it went with")
    }

    // MARK: - A change this phone made, where the message sits

    func testAChangeReachesAMessageOfAnyAge() {
        let old = DirectMessage(id: "old", mine: false, body: "стар текст", createdAt: Date(timeIntervalSince1970: 1))
        let new = DirectMessage(id: "new", mine: false, body: "нов текст", createdAt: Date(timeIntervalSince1970: 2))
        var conversation = ChatConversation<DirectMessage>(FakeChatPage(messages: [old, new]))
        conversation.update("old") {
            var changed = $0
            changed.extras = changed.extras.reacting("👍", on: true)
            return changed
        }
        XCTAssertEqual(conversation.messages.map(\.extras.reactions.count), [1, 0])
        XCTAssertEqual(conversation.messages.map(\.id), ["old", "new"])
    }
}
