import Foundation

/// One create, sent with the SAME `Idempotency-Key` until what it sends
/// changes (agrent-ios #758).
///
/// A retry after a dropped answer is the case the key exists for: the server
/// already recorded the first try and answers it again rather than recording
/// a second. But a key reused for CHANGED content would hand back the first
/// try's answer — the old title, the old weeds — so the key lives only as
/// long as the body it was minted for. The comment and close flows in
/// `TasksStore` keep a key the same way, by hand.
struct KeyedAttempt<Body: Equatable & Sendable>: Equatable, Sendable {
    let body: Body
    let key: String

    /// The attempt for `body`: the previous one's key when the body is the
    /// same, a fresh key otherwise.
    static func next(for body: Body, after previous: KeyedAttempt?) -> KeyedAttempt {
        if let previous, previous.body == body { return previous }
        return KeyedAttempt(body: body, key: UUID().uuidString)
    }
}
