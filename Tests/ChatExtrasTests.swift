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
