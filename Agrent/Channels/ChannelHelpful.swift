import Foundation
import Observation
import SwiftUI

/// «Полезно» on a channel post or a reply (#1001, agri-saas #3858).
///
/// A press shows at once and is taken back if the server refuses. What was
/// pressed is laid over the post as it was READ, and stops counting as soon as
/// a later read says something else: from then on the server knows better.
///
/// Shared, because the same post is in the feed and in its thread: pressed in
/// one, it must read the same in the other.
@MainActor
@Observable
final class ChannelHelpful {
    static let shared = ChannelHelpful()

    private struct Pressed {
        var now: ChannelPost.Helpful
        /// The post's own values when it was pressed.
        let over: ChannelPost.Helpful
    }

    private var pressed: [String: Pressed] = [:]
    /// The last press the server refused, said under its own post.
    private(set) var refusal: Refusal?

    struct Refusal: Equatable {
        let postID: String
        let text: String
    }

    @ObservationIgnored private var busy: Set<String> = []
    @ObservationIgnored private let send: @MainActor (String, Bool) async throws -> ChannelPost.Helpful

    init(send: @escaping @MainActor (String, Bool) async throws -> ChannelPost.Helpful = {
        try await ChannelsAPI.setHelpful($0, $1)
    }) {
        self.send = send
    }

    func now(_ post: ChannelPost) -> ChannelPost.Helpful {
        guard let mine = pressed[post.id], mine.over == post.helpful else { return post.helpful }
        return mine.now
    }

    /// Someone else's post, where this person may write. One's own «Полезно»
    /// can be taken back after leaving too, as on the server.
    func mayPress(_ post: ChannelPost, me: String?, mayWrite: Bool) -> Bool {
        guard let me, !post.deleted, post.authorUserId != me else { return false }
        return mayWrite || now(post).mine
    }

    /// The person's own press: never from tests against a server, CI or
    /// A11yShots.
    func toggle(_ post: ChannelPost) async {
        guard busy.insert(post.id).inserted else { return }
        defer { busy.remove(post.id) }
        let epoch = SessionEpoch.current
        let before = now(post)
        let wanted = !before.mine
        refusal = nil
        pressed[post.id] = Pressed(now: .init(count: max(0, before.count + (wanted ? 1 : -1)), mine: wanted),
                                   over: post.helpful)
        do {
            let answer = try await send(post.id, wanted)
            guard SessionEpoch.isCurrent(epoch) else { return }
            pressed[post.id]?.now = answer
        } catch {
            guard SessionEpoch.isCurrent(epoch) else { return }
            pressed[post.id]?.now = before
            let said = UserMessage.text(for: error)
            refusal = Refusal(postID: post.id, text: said)
            AccessibilityNotification.Announcement(said).post()
        }
    }

    /// A screen opened again does not repeat an old refusal.
    func clearRefusal() { refusal = nil }

    /// Nothing pressed: part of `SessionReset`.
    func reset() {
        pressed = [:]
        refusal = nil
        busy = []
    }
}

/// «Полезно: 3» under a post on the thread's screen: a button where the person
/// may press it, plain words where they may only read it, nothing where there
/// is nothing to say.
struct ChannelHelpfulControl: View {
    let post: ChannelPost
    let mayWrite: Bool
    @State private var helpful = ChannelHelpful.shared
    @State private var people = CurrentUserStore.shared

    var body: some View {
        let now = helpful.now(post)
        VStack(alignment: .leading, spacing: 4) {
            if helpful.mayPress(post, me: people.user?.id, mayWrite: mayWrite) {
                Button { Task { await helpful.toggle(post) } } label: {
                    Label(ChannelWords.helpfulCount(now.count), systemImage: now.mine ? "hand.thumbsup.fill" : "hand.thumbsup")
                }
                .buttonStyle(.borderless)
                .accessibilityAddTraits(now.mine ? .isSelected : [])
                .accessibilityInputLabels(A11y.Spoken.helpful)
            } else if now.count > 0, !post.deleted {
                Label(ChannelWords.helpfulCount(now.count), systemImage: "hand.thumbsup")
                    .foregroundStyle(Palette.secondaryText)
            }
            if let refusal = helpful.refusal, refusal.postID == post.id {
                Text(refusal.text).foregroundStyle(Palette.error).fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.footnote)
    }
}

/// The same press from a feed row's menu, where a button would fight the row's
/// own tap.
struct ChannelHelpfulItem: View {
    let post: ChannelPost
    let mayWrite: Bool
    @State private var helpful = ChannelHelpful.shared
    @State private var people = CurrentUserStore.shared

    var body: some View {
        if helpful.mayPress(post, me: people.user?.id, mayWrite: mayWrite) {
            let mine = helpful.now(post).mine
            Button { Task { await helpful.toggle(post) } } label: {
                Label(mine ? "Махни «Полезно»" : ChannelWords.helpful,
                      systemImage: mine ? "hand.thumbsup.fill" : "hand.thumbsup")
            }
            .accessibilityInputLabels(A11y.Spoken.helpful)
        }
    }
}
