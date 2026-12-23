import Foundation
import Observation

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
        do {
            try await send(id)
        } catch {
            guard SessionEpoch.isCurrent(epoch) else { return }
            stages[id] = nil
            // A lost connection may have lost only the answer, so that one is
            // said as a connection, and the list is read again either way.
            failure = error is URLError ? UserMessage.text(for: error)
                : UserMessage.named(error) ?? ChannelWords.postNotDeleted
            answers += 1
            return
        }
        guard SessionEpoch.isCurrent(epoch) else { return }
        answers += 1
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
