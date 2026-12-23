import Foundation
import Observation
import SwiftUI

/// My own channel post or reply, deleted (agri-saas #3876): «Изтрий», the
/// question, then «Отмени» for five seconds before anything is sent, as on
/// «Документи» (`DocumentRemoval`, whose rules these are).
///
/// ── Why the window matters here ──
///
/// `DELETE /channel-posts/{id}` has no way back: the text and what was
/// attached are gone for everyone. So until the window closes nothing is sent.
///
/// ── What is drawn meanwhile ──
///
/// The post stays in its place and reads «Публикацията не е налична.», which
/// is what the server serves of it from then on. It is not taken out of the
/// list, because the answers under it are other people's and stay.
///
/// ── Why it is shared ──
///
/// The same post is on the feed, in its thread and in a search at once, and a
/// person can leave the screen inside the window. One store keeps all of them
/// saying the same, and «Отмени» on whichever of the two is open.
///
/// ── A failure follows the person ──
///
/// They were told «Публикацията е изтрита.», and by the time the server says
/// otherwise they may be anywhere in the app. So what went wrong is drawn by
/// every stack (`ChannelPostFailureBar` in `RoutedStack`), and stays until
/// they close it.
@MainActor
@Observable
final class ChannelPostRemoval {
    static let shared = ChannelPostRemoval()

    private enum Stage: Equatable { case waiting, sent }

    private var stages: [String: Stage] = [:]
    @ObservationIgnored private var timer: Task<Void, Never>?
    /// The post «Отмени» brings back: one at a time.
    private(set) var undoable: String?
    private(set) var failure: String?
    /// Bumped by each answer, so an open list reads what the server has now.
    private(set) var answers = 0

    @ObservationIgnored private let window: Duration
    @ObservationIgnored private let send: @MainActor (String) async throws -> Void

    init(window: Duration = TreatmentRemoval.window,
         send: @escaping @MainActor (String) async throws -> Void = { try await ChannelsAPI.deletePost($0) }) {
        self.window = window
        self.send = send
    }

    /// The post as every list draws it: collapsed from the confirmed «Изтрий».
    func shown(_ post: ChannelPost) -> ChannelPost {
        stages[post.id] == nil ? post : post.collapsed
    }

    /// A second inside the window sends the first at once: the bar stands for
    /// one post, and its «Отмени» must not bring back another.
    func remove(_ id: String, window override: Duration? = nil) {
        guard stages[id] == nil else { return }
        if let earlier = undoable {
            timer?.cancel()
            Task { await commit(earlier) }
        }
        failure = nil
        stages[id] = .waiting
        undoable = id
        let window = override ?? window
        timer = Task {
            try? await Task.sleep(for: window)
            guard !Task.isCancelled else { return }
            await self.commit(id)
        }
    }

    func undo() {
        guard let id = undoable, stages[id] == .waiting else { return }
        timer?.cancel()
        stages[id] = nil
        undoable = nil
    }

    func dismissFailure() { failure = nil }

    func commit(_ id: String) async {
        // Gone after `reset()`, so a post is never deleted under the account
        // that signed in next.
        guard stages[id] == .waiting else { return }
        let epoch = SessionEpoch.current
        if undoable == id { undoable = nil }
        stages[id] = .sent
        // The server may have deleted it and only the answer been lost. It
        // answers 204 again for a post already gone, so a lost answer is asked
        // for once more before anything is said about it.
        var lostAnswer = false
        do {
            do {
                try await send(id)
            } catch let error as URLError {
                lostAnswer = Self.mayHaveArrived(error)
                guard SessionEpoch.isCurrent(epoch) else { return }
                try await send(id)
            }
        } catch {
            guard SessionEpoch.isCurrent(epoch) else { return }
            if let error = error as? URLError, Self.mayHaveArrived(error) { lostAnswer = true }
            // Drawn as it came again. After a lost answer that may be wrong:
            // `answers` makes the open feed or thread ask the server.
            stages[id] = nil
            let said = Self.failure(error, lostAnswer: lostAnswer)
            failure = said
            answers += 1
            // Here and not on a view: every open stack draws the bar, and each
            // would say it again.
            AccessibilityNotification.Announcement(said).post()
            return
        }
        guard SessionEpoch.isCurrent(epoch) else { return }
        answers += 1
    }

    /// False when the request cannot have left the phone, so the post is
    /// certainly still there.
    private static func mayHaveArrived(_ error: URLError) -> Bool {
        switch error.code {
        case .notConnectedToInternet, .dataNotAllowed, .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost: false
        default: true
        }
    }

    /// The outcome first, then the reason: the reason alone («Няма интернет
    /// връзка.») does not say what became of a post they were told is gone.
    private static func failure(_ error: any Error, lostAnswer: Bool) -> String {
        let reason = error is URLError ? UserMessage.text(for: error) : UserMessage.named(error)
        if let reason { return ChannelWords.postStands(lostAnswer: lostAnswer, because: reason) }
        return lostAnswer ? ChannelWords.postStands(lostAnswer: true, because: "Опитайте отново.")
            : ChannelWords.postNotDeleted
    }

    /// Back to how a fresh launch finds it (`SessionReset`). What was still
    /// waiting for «Отмени» is not sent, and the post stays.
    func reset() {
        timer?.cancel()
        timer = nil
        stages = [:]
        undoable = nil
        failure = nil
    }
}

extension ChannelPost {
    /// Mine, and still there. The server takes it from the author alone, and
    /// from a banned member and in an archived channel too, so neither hides it.
    func isDeletable(by me: String?) -> Bool {
        !deleted && me != nil && authorUserId == me
    }

    /// The post as the server serves it once deleted: its place, its time and
    /// the count of its answers.
    var collapsed: ChannelPost {
        ChannelPost(id: id, authorUserId: authorUserId, body: "", kind: kind, createdAt: createdAt, deleted: true,
                    resolvedAt: resolvedAt, replyCount: replyCount, author: nil, attachment: nil)
    }
}
