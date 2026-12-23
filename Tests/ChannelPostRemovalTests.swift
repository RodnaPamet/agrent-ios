import XCTest
@testable import Agrent

/// Deleting my own channel post (agri-saas #3876). The server has no way
/// back, so what matters is when it is sent and what «Отмени» still stops.
/// Nothing here sends anything.
@MainActor
final class ChannelPostRemovalTests: XCTestCase {
    private final class Sent {
        var ids: [String] = []
        var refusal: Error?
    }

    private func post(_ id: String, by author: String = "me", deleted: Bool = false) -> ChannelPost {
        ChannelPost(id: id, authorUserId: author, body: "Текст", kind: "POST",
                    createdAt: Date(timeIntervalSince1970: 0), deleted: deleted, resolvedAt: nil, replyCount: 2,
                    author: .init(displayName: "Име", farmName: nil), attachment: nil)
    }

    private func removal(_ sent: Sent, window: Duration = .seconds(600)) -> ChannelPostRemoval {
        ChannelPostRemoval(window: window) { id in
            sent.ids.append(id)
            if let refusal = sent.refusal { throw refusal }
        }
    }

    func testOnlyMyOwnAndOnlyWhileItIsThere() {
        XCTAssertTrue(post("a").isDeletable(by: "me"))
        XCTAssertFalse(post("a", by: "other").isDeletable(by: "me"))
        XCTAssertFalse(post("a", deleted: true).isDeletable(by: "me"))
        XCTAssertFalse(post("a").isDeletable(by: nil), "before /me answers")
        XCTAssertFalse(post("a").isReportable(by: "me"), "never both in one menu")
    }

    func testUndoBringsItBackAndNothingIsSent() {
        let sent = Sent()
        let removal = self.removal(sent)
        removal.remove("a")
        let gone = removal.shown(post("a"))
        XCTAssertTrue(gone.deleted)
        XCTAssertEqual(gone.body, "")
        XCTAssertNil(gone.author)
        XCTAssertEqual(gone.replyCount, 2, "the answers are other people's, and stay")
        XCTAssertEqual(removal.shown(post("b")), post("b"))

        removal.undo()
        XCTAssertEqual(removal.shown(post("a")), post("a"))
        XCTAssertNil(removal.undoable)
        XCTAssertEqual(sent.ids, [])
    }

    func testTheWindowClosingSendsItOnce() async {
        let sent = Sent()
        let removal = self.removal(sent, window: .milliseconds(1))
        removal.remove("a")
        for _ in 0..<200 where removal.answers == 0 { try? await Task.sleep(for: .milliseconds(10)) }
        await removal.commit("a")
        XCTAssertEqual(sent.ids, ["a"])
        XCTAssertNil(removal.undoable)
        XCTAssertTrue(removal.shown(post("a")).deleted, "an older page read before it still says it")
    }

    /// The bar stands for one post, so the earlier one goes at once.
    func testASecondSendsTheFirst() async {
        let sent = Sent()
        let removal = self.removal(sent)
        removal.remove("a")
        removal.remove("b")
        for _ in 0..<200 where removal.answers == 0 { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(sent.ids, ["a"])
        XCTAssertEqual(removal.undoable, "b")
        removal.undo()
        XCTAssertFalse(removal.shown(post("b")).deleted)
        XCTAssertTrue(removal.shown(post("a")).deleted)
    }

    func testARefusedDeleteBringsThePostBackAndSaysWhy() async {
        let cases: [(any Error, String)] = [
            (APIClient.APIError.http(status: 500, code: "INTERNAL", message: nil), ChannelWords.postNotDeleted),
            (APIClient.APIError.http(status: 403, code: "CHANNEL_NOT_THE_AUTHOR", message: nil),
             "Само авторът може да изтрие тази публикация."),
            (URLError(.notConnectedToInternet), UserMessage.text(for: URLError(.notConnectedToInternet))),
        ]
        for (error, says) in cases {
            let sent = Sent()
            sent.refusal = error
            let removal = self.removal(sent)
            removal.remove("a")
            await removal.commit("a")
            XCTAssertFalse(removal.shown(post("a")).deleted, says)
            XCTAssertEqual(removal.failure, says)
            XCTAssertEqual(removal.answers, 1, "the list is read again: the answer may be all that was lost")
        }
    }

    /// Signing out inside the window: the post is never deleted as the next
    /// person, and the bar does not greet them.
    func testSigningOutSendsNothing() async {
        let sent = Sent()
        let removal = self.removal(sent)
        removal.remove("a")
        removal.reset()
        await removal.commit("a")
        XCTAssertEqual(sent.ids, [])
        XCTAssertNil(removal.undoable)
        XCTAssertFalse(removal.shown(post("a")).deleted)
    }

    /// Both screens a post is deleted from ask first and hold «Отмени».
    func testTheFeedAndTheThreadAskFirst() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        for screen in ["ChannelsView.swift", "ChannelThreadView.swift"] {
            let view = try String(contentsOf: root.appendingPathComponent("Agrent/Channels/\(screen)"), encoding: .utf8)
            XCTAssertTrue(view.contains(".personBlockConfirmation("), "positive control: \(screen)")
            XCTAssertTrue(view.contains("DeletePostItem { deleting = post }"), screen)
            XCTAssertTrue(view.contains(".channelPostRemoval(asking: $deleting)"), screen)
            XCTAssertFalse(view.contains("deletePost("), "\(screen) skips the window")
        }
    }
}
