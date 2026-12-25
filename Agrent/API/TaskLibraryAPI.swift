import Foundation

/// The task library (agrent-ios#824; agri-saas #3656, owner 2026-12-21):
/// `GET /api/t/{slug}/task-templates` serves the farm's own templates,
/// newest first, and the 50 standard tasks, most used first, each in
/// Bulgarian and English. `POST` saves one of the farm's own
/// («Запази като шаблон»), `DELETE …/{templateId}` removes one.
///
/// A template holds what a task IS — its name, type and description — and
/// never its day, assignee or parcels, which the farmer sets each time.
enum TaskLibraryAPI {
    private static var base: String { "\(FarmPath.root)/task-templates" }
    static var listPath: String { base }
    static func templatePath(_ id: String) -> String { "\(base)/\(URLEscape.segment(id))" }

    /// The words of a standard task in both languages; the phone shows `bg`.
    struct Words: Decodable, Equatable, Sendable {
        let bg: String
        let en: String
    }

    struct StandardTask: Decodable, Identifiable, Equatable, Sendable {
        let key: String
        let rank: Int
        let farmTaskType: String
        let title: Words
        let description: Words
        var id: String { key }
    }

    struct OwnTemplate: Decodable, Identifiable, Equatable, Sendable {
        let id: String
        let farmTaskType: String
        let title: String
        let description: String?
    }

    struct Library: Decodable, Equatable, Sendable {
        let standard: [StandardTask]
        let own: [OwnTemplate]
    }

    struct SaveBody: Encodable, Equatable, Sendable {
        let title: String
        let farmTaskType: String
        let description: String?
    }

    static func load() async throws -> Library {
        try await APIClient.shared.get(listPath, as: Library.self)
    }

    static func save(_ body: SaveBody, idempotencyKey: String) async throws {
        _ = try await APIClient.shared.postReturningData(listPath, body: body, idempotencyKey: idempotencyKey)
    }

    /// «Запази като шаблон» from a task on the phone: its stored type when
    /// it has one, else its field operation's, else «Друго» (`OTHER`) — every
    /// key a catalogue type the server accepts.
    static func saveBody(for item: WorkItem) -> SaveBody {
        let type: String
        if let stored = item.metadataJson?.farmTaskType, !stored.isEmpty {
            type = stored
        } else {
            switch item.operationType {
            case .spray: type = "PEST_CONTROL"
            case .fertilize: type = "FERTILIZING"
            case .seed: type = "SEEDING"
            default: type = "OTHER"
            }
        }
        let details = item.description?.trimmingCharacters(in: .whitespacesAndNewlines)
        return SaveBody(title: item.title, farmTaskType: type, description: details?.isEmpty == false ? details : nil)
    }

    static func delete(_ id: String) async throws {
        _ = try await APIClient.shared.deleteReturningData(templatePath(id))
    }
}

/// What «Нова задача» starts from: «Празна задача» is `.blank`.
struct TaskSeed: Equatable, Sendable {
    var title = ""
    var details = ""
    /// A key of the server's farm-task-type catalogue, sent in
    /// `metadataJson` as the web's form stores it, so the task keeps its
    /// type — and can itself be saved as a template.
    var farmTaskType: String?
    /// What the assistant heard (#907): the day, the person and the fields.
    /// The library has none of these; there they are the farmer's, every time.
    var due: Date?
    var assigneeID: String?
    /// The person as they were named in the chat, shown until the farm's
    /// people load. nil with an id is the asker themself.
    var assigneeName: String?
    var parcels: [Parcel] = []

    struct Parcel: Equatable, Sendable {
        let id: String
        let label: String
    }

    /// Computed, not stored: nothing here outlives a sign-out (`SessionReset`).
    static var blank: TaskSeed { TaskSeed() }

    init(title: String = "", details: String = "", farmTaskType: String? = nil) {
        self.title = title
        self.details = details
        self.farmTaskType = farmTaskType
    }

    init(_ task: TaskLibraryAPI.StandardTask) {
        self.init(title: task.title.bg, details: task.description.bg, farmTaskType: task.farmTaskType)
    }

    init(_ template: TaskLibraryAPI.OwnTemplate) {
        self.init(title: template.title, details: template.description ?? "", farmTaskType: template.farmTaskType)
    }
}
