import Foundation

/// The `Idempotency-Key` a form keeps while its create is unanswered
/// (agri-saas #3896): the server answers a repeat of the same create with the
/// record the first try made.
///
/// `KeyedAttempt` decides when the key changes; this adds when it ENDS. After
/// a create that worked, the same words are a new record. After
/// `IDEMPOTENCY_KEY_REUSED` the key can never be answered again (its record
/// was deleted, or it was sent with other content), so holding on to it would
/// refuse every further press.
struct CreateKey<Body: Equatable & Sendable>: Equatable, Sendable {
    private(set) var attempt: KeyedAttempt<Body>?

    /// The key for `body`: the last one's while the body is unchanged.
    mutating func key(for body: Body) -> String {
        let next = KeyedAttempt.next(for: body, after: attempt)
        attempt = next
        return next.key
    }

    mutating func succeeded() { attempt = nil }

    mutating func failed(_ error: Error) {
        if case APIClient.APIError.http(_, "IDEMPOTENCY_KEY_REUSED"?, _, _, _) = error { attempt = nil }
    }
}
