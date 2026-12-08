import Foundation

/// The platform farm's access keys (agri-saas #3463, owner 2026-12-08): the
/// keys that let a new account in. Platform farm only, its owner or admins —
/// the server checks both on every route; the phone only hides the row.
enum AccessKeysAdminAPI {
    private static var base: String { "\(FarmPath.root)/admin/access-keys" }
    static var listPath: String { base }
    static func revokePath(_ id: String) -> String { "\(base)/\(URLEscape.segment(id))/revoke" }

    /// The most one «Създай» makes, as the server caps it.
    static let batchMax = 100

    struct Key: Decodable, Identifiable, Equatable, Sendable {
        let id: String
        let code: String
        let note: String?
        let createdAt: Date
        let usedAt: Date?
        /// Nil once the account that spent it was deleted.
        let usedByEmail: String?
        let revokedAt: Date?

        enum Status: Equatable { case free, used, revoked }

        var status: Status {
            if usedAt != nil { return .used }
            if revokedAt != nil { return .revoked }
            return .free
        }
    }

    private struct List: Decodable { let keys: [Key] }

    static func list() async throws -> [Key] {
        let data = try await APIClient.shared.data(for: listPath)
        return try await APIClient.shared.decode(data, as: List.self).keys
    }

    struct Generate: Encodable, Equatable, Sendable {
        let count: Int
        let note: String?
    }

    /// MAKES KEYS on the live server — under the UI-test seam a 501 that never
    /// leaves the process.
    static func generate(count: Int, note: String?) async throws -> [Key] {
        let data = try await APIClient.shared.postReturningData(
            listPath, body: Generate(count: count, note: note), idempotencyKey: nil)
        return try await APIClient.shared.decode(data, as: List.self).keys
    }

    private struct Empty: Encodable, Sendable {}

    static func revoke(_ id: String) async throws {
        _ = try await APIClient.shared.postReturningData(revokePath(id), body: Empty(), idempotencyKey: nil)
    }
}

/// The page's rules, from values.
enum AccessKeysRules {
    /// The free keys, one per line — what «Сподели свободните» hands over.
    static func freeList(_ keys: [AccessKeysAdminAPI.Key]) -> String {
        keys.filter { $0.status == .free }.map(\.code).joined(separator: "\n")
    }

    /// A count the server takes: 1…100.
    static func clampedCount(_ n: Int) -> Int { min(max(n, 1), AccessKeysAdminAPI.batchMax) }

    /// A note, or nil when only spaces were typed.
    static func note(_ typed: String) -> String? {
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(200))
    }
}

enum AccessKeysText {
    static let title = "Ключове за достъп"
    static let intro = "Нов профил влиза само с ключ. Един ключ е за един човек и важи, докато не бъде използван или отменен."
    static let new = "Нови ключове"
    static let count = "Брой"
    static let note = "Бележка (за кого е)"
    static let create = "Създай"
    static let cancel = "Отказ"
    static let shareFree = "Сподели свободните"
    static let share = "Сподели"
    static let revoke = "Отмени"
    static let revokeQuestion = "Да се отмени ли ключът?"
    static let revokeMessage = "Който го получи, няма да може да влезе с него."
    static let free = "Свободен"
    static let used = "Използван"
    static let revoked = "Отменен"
    static let deletedAccount = "изтрит профил"
    static let empty = "Още няма ключове. Създайте ги с «+»."
    static let freeTitle = "Свободни"
    static let usedTitle = "Използвани и отменени"

    static func summary(free: Int, used: Int, revoked: Int) -> String {
        "Свободни: \(free), използвани: \(used), отменени: \(revoked)"
    }

    static func usedBy(_ email: String?, on date: Date) -> String {
        "\(email ?? deletedAccount), \(BgDate.full(date))"
    }
}
