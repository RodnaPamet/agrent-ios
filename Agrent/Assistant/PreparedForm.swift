import Foundation

/// One form of an answer (#907; agri-saas #3890). «Наторих и купих семена» is
/// two: a journal entry and a delivery, each checked and saved on its own, so
/// each has an id of its own and keeps its own «Записано».
///
/// The id is the server's, and the same on every reading of that answer. A
/// server that sends one form without an id gets the turn's (`AssistantStore`).
struct PreparedForm: Identifiable, Equatable, Sendable {
    let id: UUID
    let proposal: AssistantProposal
}

extension PreparedForm: Decodable {
    private enum CodingKeys: String, CodingKey { case id }

    /// `{id, kind, draft}`: the proposal as it always was, with an id beside it.
    init(from decoder: any Decoder) throws {
        id = try decoder.container(keyedBy: CodingKeys.self).decode(UUID.self, forKey: .id)
        proposal = try AssistantProposal(from: decoder)
    }

    /// One that cannot be read costs itself, never the answer or the others.
    struct Lossy: Decodable {
        let value: PreparedForm?
        init(from decoder: any Decoder) throws { value = try? PreparedForm(from: decoder) }
    }
}
