import Foundation

/// How a keyed stock write ended, for a delivery and for a count (#905).
enum StockWriteFailure: Equatable, Sendable {
    /// The server said no, or the request never left the phone.
    case notSaved(String)
    /// The answer was lost: it may be in the books. What was sent is locked
    /// on screen, so the only next step is the SAME request with the SAME
    /// key, which the server answers with the first one's result.
    case unknown(String)

    var message: String {
        switch self {
        case .notSaved(let message), .unknown(let message): message
        }
    }

    var isUnknown: Bool { if case .unknown = self { true } else { false } }

    /// What this attempt's error says, given what the one before it did.
    ///
    /// Once an answer was lost, only the server speaking about THIS request
    /// settles it. No signal on the retry says nothing about the first try,
    /// and neither does a 401 or a rate limit in front of the route.
    init(_ error: Error, after previous: StockWriteFailure?) {
        let message = UserMessage.text(for: error)
        let mayHaveLanded: Bool
        switch error {
        case let url as URLError:
            mayHaveLanded = !WriteOutcome.neverSent(url)
        case APIClient.APIError.http(let status, _, _, _, _):
            // A 5xx can be the gateway giving up on a write still running.
            mayHaveLanded = status == 408 || status >= 500
            if [400, 404, 409, 410, 422].contains(status) {
                self = .notSaved(message)
                return
            }
        default:
            mayHaveLanded = false
        }
        self = mayHaveLanded || previous?.isUnknown == true ? .unknown(message) : .notSaved(message)
    }
}
