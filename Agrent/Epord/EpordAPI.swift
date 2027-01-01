import Foundation

/// The beekeepers' notices Agrent prepares for ЕПОРД (agri-saas #3620, #3638):
/// `…/agro/epord-notices`. Agrent prepares; the farmer submits in ЕПОРД
/// themselves (owner, 2026-12-19, re-confirmed 2026-12-20).
enum EpordAPI {
    private static var base: String { "\(FarmPath.root)/agro/epord-notices" }

    static var listPath: String { base }
    static var previewPath: String { "\(base)/preview" }
    static func noticePath(_ id: String) -> String { "\(base)/\(URLEscape.segment(id))" }
    static func blockPath(_ id: String, _ blockId: String) -> String {
        "\(noticePath(id))/blocks/\(URLEscape.segment(blockId))"
    }

    struct Product: Codable, Equatable, Sendable, Hashable {
        var productName: String
        var pppRegistrationNo: String?
        /// The dose per decare, as ЕПОРД's «Доза на декар».
        var dosePerDka: Double
        var doseUnit: String?
    }

    struct Input: Encodable, Equatable, Sendable {
        let startAt: Date
        let endAt: Date
        let parcelIds: [String]
        let products: [Product]
    }

    struct Window: Decodable, Equatable, Sendable, Hashable {
        /// `open`, `tooEarly` (submit from `opensAt`) or `tooLate`.
        let state: String
        let opensAt: Date
        let closesAt: Date
    }

    struct ParcelRef: Decodable, Equatable, Sendable, Hashable {
        let id: String
        let name: String
    }

    struct Block: Decodable, Equatable, Sendable, Identifiable, Hashable {
        let blockId: String
        let areaDka: Double
        let crops: [String]
        let parcels: [ParcelRef]
        /// When the farmer marked it «Подадено в ЕПОРД»; nil in a preview.
        let submittedAt: Date?
        var id: String { blockId }
    }

    struct InsecticideHours: Decodable, Equatable, Sendable, Hashable {
        /// «16:58», the farm's clock: the latest among the fields.
        let sunset: String
        /// A field has no outline, so its own sunset is not known and this is
        /// the country's latest (agri-saas #4136). nil from a server before it.
        var unverified: Bool? = nil
    }

    struct Preview: Decodable, Equatable, Sendable, Hashable {
        let window: Window
        /// `notWholeHours`, `endNotAfterStart` or `tooLong`, or nil.
        let timeProblem: String?
        let blocks: [Block]
        let unplaced: [ParcelRef]
        /// Fields with an outline that lie in no ФБ. nil from a server before
        /// agri-saas #4021; empty while `blocksUnavailable`, when nobody can say.
        let outsideBlocks: [ParcelRef]?
        /// МЗХ did not answer for every field: `blocks` are not all of them.
        let blocksUnavailable: Bool
        let products: [Product]
        /// Part of the time is outside the hours for insecticides (agri-saas
        /// #4120). nil when none is, and from a server before it.
        var insecticideHours: InsecticideHours? = nil

        /// The server refuses the same (agri-saas #4021): a notice short of a
        /// ФБ reads as «1 от 1» while a field was never announced.
        var canSave: Bool {
            timeProblem == nil && window.state != "tooLate" && !blocks.isEmpty && !blocksUnavailable
        }
    }

    struct Notice: Decodable, Equatable, Sendable, Identifiable {
        let id: String
        let startAt: Date
        let endAt: Date
        let window: Window
        let products: [Product]
        let blocks: [Block]
        let createdAt: Date

        var submittedCount: Int { blocks.filter { $0.submittedAt != nil }.count }
    }

    struct Notices: Decodable, Sendable {
        let notices: [Notice]
    }

    struct Mark: Encodable, Sendable {
        let submitted: Bool
    }

    static func list() async throws -> [Notice] {
        try await APIClient.shared.get(listPath, as: Notices.self).notices
    }

    static func preview(_ input: Input) async throws -> Preview {
        try await APIClient.shared.post(previewPath, body: input, as: Preview.self)
    }

    static func create(_ input: Input, idempotencyKey: String) async throws -> Notice {
        try await APIClient.shared.post(listPath, body: input, as: Notice.self, idempotencyKey: idempotencyKey)
    }

    static func mark(_ id: String, block: String, submitted: Bool) async throws -> Notice {
        let data = try await APIClient.shared.patchReturningData(blockPath(id, block), body: Mark(submitted: submitted))
        return try await APIClient.shared.decode(data, as: Notice.self)
    }

    static func delete(_ id: String) async throws {
        _ = try await APIClient.shared.deleteReturningData(noticePath(id))
    }
}
