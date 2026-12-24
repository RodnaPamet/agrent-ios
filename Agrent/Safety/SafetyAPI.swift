import Foundation

/// «Сигнализирай» and «Блокирай потребителя» (agrent-ios #755, owner
/// 2026-12-10): App Store guideline 1.2 expects an app with user-generated
/// content — channels, personal messages, the exchange — to let a person
/// report it and block whoever wrote it.
///
/// Both routes are PERSON-scoped (`/api/social/`), never `/api/t/{slug}/`:
/// the report and block policies key on the person, and a tenant route reads
/// zero rows with no error (agri-saas P5.2a).
enum SafetyAPI {
    static let reportsPath = "/api/social/reports"
    static let blocksPath = "/api/social/blocks"

    /// Blocking is a product feature behind its flag. Reporting is a legal
    /// duty (DSA Art 16) and is never gated — so there is no report flag.
    static let blockFlag = "social.person-blocks"

    // MARK: Writes — NOT FIRED against production

    /// One notice. The server answers `{id, status}` and nothing about the
    /// subject, so a sent report is all the phone can say.
    static func report(_ subject: ReportSubject, reason: ReportReason, detail: String) async throws {
        let text = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = try await APIClient.shared.postReturningData(
            reportsPath,
            body: FileReport(subjectKind: subject.kind, subjectId: subject.id,
                             reasonCode: reason.rawValue, detail: text.isEmpty ? nil : text),
            idempotencyKey: nil)
    }

    /// Idempotent on the server: a second press is one row, not an error.
    static func block(_ userID: String) async throws {
        _ = try await APIClient.shared.postReturningData(
            blocksPath, body: BlockBody(blockedUserId: userID), idempotencyKey: nil)
    }

    /// The person in the BODY: a third party's id in a URL would reach the
    /// device log, which iOS writes below anything an app can suppress.
    static func unblock(_ userID: String) async throws {
        _ = try await APIClient.shared.deleteReturningData(blocksPath, body: BlockBody(blockedUserId: userID))
    }

    /// Mine, newest first, each with where it stands (agri-saas #3876).
    static func reports() async throws -> [MyReport] {
        let data = try await APIClient.shared.data(for: reportsPath)
        return try await APIClient.shared.decode(data, as: ReportList.self).reports
    }

    static func blocks() async throws -> [PersonBlock] {
        let data = try await APIClient.shared.data(for: blocksPath)
        return try await APIClient.shared.decode(data, as: BlockList.self).blocks
    }

    struct FileReport: Encodable, Equatable, Sendable {
        let subjectKind: String
        let subjectId: String
        let reasonCode: String
        let detail: String?
    }

    struct BlockBody: Encodable, Equatable, Sendable {
        let blockedUserId: String
    }

    struct ReportList: Decodable, Sendable {
        let reports: [MyReport]
    }

    struct BlockList: Decodable, Sendable {
        let blocks: [PersonBlock]
    }
}
