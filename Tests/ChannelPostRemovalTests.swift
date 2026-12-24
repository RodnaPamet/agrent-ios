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
        /// Refuses this many times, then answers.
        var refusals = Int.max
    }

    private func post(_ id: String, by author: String = "me", deleted: Bool = false) -> ChannelPost {
        ChannelPost(id: id, authorUserId: author, body: "Текст", kind: "POST",
                    createdAt: Date(timeIntervalSince1970: 0), deleted: deleted, resolvedAt: nil, replyCount: 2,
                    author: .init(displayName: "Име", farmName: nil), attachment: nil)
    }

    private func removal(_ sent: Sent, window: Duration = .seconds(600)) -> ChannelPostRemoval {
        ChannelPostRemoval(window: window) { id in
            sent.ids.append(id)
            if let refusal = sent.refusal, sent.ids.count <= sent.refusals { throw refusal }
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

    /// They were told it is deleted, so what is said is what became of the
    /// post, never the reason alone.
    func testARefusedDeleteBringsThePostBackAndSaysWhy() async {
        let cases: [(any Error, String)] = [
            (APIClient.APIError.http(status: 500, code: "INTERNAL", message: nil), ChannelWords.postNotDeleted),
            (APIClient.APIError.http(status: 403, code: "CHANNEL_NOT_THE_AUTHOR", message: nil),
             "Публикацията не можа да бъде изтрита. Само авторът може да изтрие тази публикация."),
            (URLError(.notConnectedToInternet), "Публикацията не можа да бъде изтрита. Няма интернет връзка."),
            (URLError(.timedOut),
             "Не е сигурно, че публикацията е изтрита. Проверете в канала. Сървърът не отговори навреме."),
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

    /// The server may have deleted it and only the answer been lost: it is
    /// asked once more, answers 204 for a post already gone, and nothing is said.
    func testALostAnswerIsAskedForOnceMore() async {
        let sent = Sent()
        sent.refusal = URLError(.networkConnectionLost)
        sent.refusals = 1
        let removal = self.removal(sent)
        removal.remove("a")
        await removal.commit("a")
        XCTAssertEqual(sent.ids, ["a", "a"])
        XCTAssertNil(removal.failure)
        XCTAssertTrue(removal.shown(post("a")).deleted)

        // A refusal is an answer, and is not asked for again.
        let refused = Sent()
        refused.refusal = APIClient.APIError.http(status: 403, code: "CHANNEL_NOT_THE_AUTHOR", message: nil)
        let second = self.removal(refused)
        second.remove("a")
        await second.commit("a")
        XCTAssertEqual(refused.ids, ["a"])
    }

    /// The person may have left the feed, or «Канали», before the server says
    /// no: every stack draws the failure, on the bar and off it.
    func testAFailureIsDrawnWhereverThePersonIs() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let stack = SignOutHygieneTests.code(try String(
            contentsOf: root.appendingPathComponent("Agrent/Tabs/RoutedStack.swift"), encoding: .utf8))
        XCTAssertEqual(stack.components(separatedBy: "NavigationStack(path:").count - 1, 2, "positive control")
        XCTAssertEqual(stack.components(separatedBy: "ChannelPostFailureBar()").count - 1, 2)
        let thread = try String(contentsOf: root.appendingPathComponent("Agrent/Channels/ChannelThreadView.swift"),
                                encoding: .utf8)
        XCTAssertTrue(thread.contains(".channelPostRemoval(asking: $deleting) { await loadPost(); await loadFirst() }"),
                      "after a lost answer the thread goes on drawing a post that may be gone")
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
