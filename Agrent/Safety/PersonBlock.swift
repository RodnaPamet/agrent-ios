import Foundation

/// Someone I blocked. `name` is the name they chose to PUBLISH, or nil —
/// never one they did not (agri-saas #3479).
struct PersonBlock: Decodable, Equatable, Sendable, Identifiable {
    let blockedUserId: String
    let createdAt: Date
    let name: String?

    var id: String { blockedUserId }
}
