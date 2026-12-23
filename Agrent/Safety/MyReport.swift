import Foundation

/// One report I sent, and where it stands (agri-saas #3876).
///
/// `status` and the two codes stay strings: the server may name one this build
/// has no word for, and the row must still be readable without it.
struct MyReport: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let createdAt: Date
    let subjectKind: String
    let reasonCode: String
    let detail: String?
    let status: String

    /// «Публикация в канал», or «Сигнал» for a kind not known here.
    var subject: String { SafetyText.subjects[subjectKind] ?? SafetyText.reportTitle }

    var reason: String? { ReportReason(rawValue: reasonCode)?.title }

    /// Nil where the status is unknown: nothing is said rather than guessed.
    /// Never WHICH measure was taken, since that concerns somebody else.
    var standing: String? { SafetyText.statuses[status] }
}
