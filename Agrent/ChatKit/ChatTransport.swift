import Foundation

/// Where one conversation's pages come from and where its writes go
/// (agrent-ios#196). The engine is the same for every chat surface; the
/// server's routes are not. Борса's is `ExchangeChatTransport`.
///
/// Shaped by what every surface's server does. What only one has — a direct
/// message's photo — its store writes through `ChatEngine.sendPhoto` or `act`
/// (owner decision, 2026-10-08: each arrives with the surface whose API has it).
protocol ChatTransport: Sendable {
    associatedtype Page: ChatPage
    /// What a 201 answers, for the surface to read (Борса: whether the send
    /// reopened a closed thread).
    associatedtype Sent: Sendable

    /// The newest page: the first load, a poll, the refetch after a write.
    func newest() async throws -> Page

    /// The page before `cursor` (`ChatConversation.olderCursor`).
    func older(before cursor: String) async throws -> Page

    /// One send of the TRIMMED text (`MessageBody`), under the key that makes
    /// a retry of an unknown outcome safe (`MessageSendKeys`). `replyTo` is
    /// the id of the message it answers; always nil where the surface never
    /// calls `ChatEngine.reply`.
    func send(text: String, replyTo: String?, idempotencyKey: MessageSendKey) async throws -> Sent

    /// Retract one of my own messages.
    func retract(messageID: String) async throws

    /// Mark the conversation read; the server's `readAt`, for
    /// `ReadMarking.needsRefetch`.
    ///
    /// `newestShown` is the newest message on screen, by the SERVER's clock. A
    /// transport whose route takes an instant sends that rather than the
    /// phone's now (#675); one whose route stamps its own time ignores it.
    func markRead(newestShown: Date?) async throws -> Date

    /// Whether a failure means this conversation is NOT AVAILABLE to this
    /// person — final, not something a retry changes. Per server: on Борса
    /// it is any 404 (`ConversationAvailability`).
    func isUnavailable(_ error: Error) -> Bool
}
