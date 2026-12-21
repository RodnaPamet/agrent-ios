import Foundation

/// A row of the task LIST, which is a projection and not a whole task.
///
/// MEASURED against production on 2026-09-22, because the field list I was
/// given was the model's and the wire's is smaller. The list route returns
/// exactly eleven keys:
///
///     id · key · title · type · status · severity · dueAt
///     assignee · assigneeUserId · createdAt · updatedAt
///
/// **`priority` is NOT among them** — and since 2026-10-09 the app reads it
/// nowhere (#236). Nor `tenantId`, `description`, `source`, `resolution`,
/// `completedAt` (asked of agri-saas for the row's date, #236),
/// `createdByUserId`, `reviewerUserId`, `operationType` or
/// `applicationTechnique`. A model built
/// from the full field list fails the whole list decode on `tenantId` — which
/// is precisely what it did, on the first run, on the device.
///
/// This is the "read the ROUTE, not the model" rule biting the person who
/// wrote it down two files ago. The rule was right and I applied it to the
/// envelope, where the previous bug had been, and not to the element. A
/// lesson learned in one position does not transfer itself to another.
///
/// The keys were taken as a UNION across all eight rows, not from the first:
/// `dueAt` and `assignee` are null on some rows, and reading one row would
/// have missed whichever keys that row happened not to carry.
struct WorkItemSummary: Decodable, Identifiable, Equatable, Hashable, Sendable {
    let id: String

    /// The human-facing reference — the thing an operator reads out on the
    /// phone. NULLABLE, and this said "Non-null on every row measured"
    /// until the generated spec was read on 2026-09-25.
    ///
    /// `FarmTaskListItem.key` is declared `["string","null"]`. Measured
    /// non-null on the eight rows that existed is not the same as contracted
    /// non-null, and this is the second time that distinction has cost
    /// something here — the first was reporting `ALFALFA` as a server defect
    /// when it was this repo's own fixture.
    ///
    /// Declared non-optional it was worse than a wrong label: a single null
    /// throws, and because the list decodes `[WorkItemSummary]` inside its
    /// envelope, ONE row would take the whole Задачи tab with it. That is
    /// the tab an operator opens many times a day, and it would have failed
    /// with a server error on a payload that was perfectly valid.
    let key: String?

    let title: String
    let type: WorkItemType
    let status: WorkItemStatus

    /// NULLABLE on the wire, non-optional here — `null` becomes `.unknown`.
    ///
    /// `FarmTaskListItem.severity` is declared `["string","null"]` too, and a
    /// null is worse here than on `key` because `LenientDecodable` looks like
    /// it already covers this and does not: it is lenient about an
    /// unrecognised STRING, decoding one through a single-value container,
    /// and that container THROWS on null. So the enum designed for "no
    /// usable value" could not receive the commonest way of saying it.
    ///
    /// `.unknown` is exactly the right landing place and needs no call site
    /// to change: `severityText` already returns nil for it, so the row shows
    /// no urgency signal, and the detail screen already prints «—».
    var severity: WorkItemSeverity { severityRaw ?? .unknown }

    private let severityRaw: WorkItemSeverity?

    /// Null on all eight production rows today, so the overdue and
    /// due-date paths below are MODELLED, NOT VERIFIED. First task with a
    /// deadline is the first real test of them.
    let dueAt: Date?

    let assignee: Assignee?
    let assigneeUserId: String?
    /// OPTIONAL since contract 2 (agri-saas #1390): `TaskListItem` lists
    /// both and requires neither. The server always sends them —
    /// `taskListSelect` selects both, and neither column is nullable — and a
    /// required key the schema does not promise would cost the whole Задачи
    /// tab over one value. `createdAt` is the row's «Отворена на» (#236).
    let createdAt: Date?
    let updatedAt: Date?

    /// When the task was finished — the row's «Завършена на» (#236). NOT in
    /// the list projection today (`FarmTaskListItem` has `createdAt` and
    /// `updatedAt` only); asked of agri-saas, and optional so the row works
    /// before and after. Until it arrives a done row says when it was
    /// OPENED, and says so — `updatedAt` is never passed off as this: any
    /// later change to a closed task moves it.
    let completedAt: Date?

    /// Whether THIS person may delete THIS task (agri-saas #2396): the
    /// server's own answer, as a journal row's `mayDelete` is. It folds the
    /// route's three refusals (a reader; not the creator nor an admin; one
    /// block's share of a recorded treatment) into one flag, and the row
    /// carries none of the facts behind two of them. Nil from a server, or a
    /// cached page, from before the field; a value of another shape reads as
    /// nil too, never as the reason the list fails.
    var mayDelete: Bool? { mayDeleteRaw?.value }
    private let mayDeleteRaw: LenientFlag?

    /// The parcels the task touches, on a row of the person's own queue
    /// (`GET /farm-tasks`, agri-saas #2476): PARCEL links and a field
    /// operation's lines, the `/tasks/{id}/parcels` union. For the numbers
    /// on a mechanisator's map (#465). Nil on `/tasks` rows, which don't
    /// carry it, and on a queue cached before the field; an odd shape
    /// reads as nil too, never as the reason the list fails.
    var parcelIds: [String]? { parcelIdsRaw?.value }
    private let parcelIdsRaw: LenientIDs?

    /// Spelled out because `severityRaw` is renamed, and a synthesised
    /// `CodingKeys` would have looked for a `severityRaw` key that no server
    /// sends. Every other name is its own.
    private enum CodingKeys: String, CodingKey {
        case id, key, title, type, status, dueAt
        case assignee, assigneeUserId, createdAt, updatedAt, completedAt
        case severityRaw = "severity"
        case mayDeleteRaw = "mayDelete"
        case parcelIdsRaw = "parcelIds"
    }

    /// A list of ids, or nothing: a wrong shape costs the field, not the row.
    struct LenientIDs: Decodable, Hashable, Sendable {
        let value: [String]?
        init(from decoder: any Decoder) throws {
            value = try? decoder.singleValueContainer().decode([String].self)
        }
    }

    /// A boolean, or nothing: a wrong shape costs the field, not the row.
    struct LenientFlag: Decodable, Hashable, Sendable {
        let value: Bool?
        init(from decoder: any Decoder) throws {
            value = try? decoder.singleValueContainer().decode(Bool.self)
        }
    }

    /// A person, which makes this the first PERSONAL DATA the app models.
    ///
    /// `name` and `email` are a third party's details. Two rules follow and
    /// neither is optional:
    ///
    ///   - They may be DISPLAYED — that is what the field is for.
    ///   - They must never reach a log, a query parameter or a cache key.
    ///     CFNetwork writes full request URLs to the unified log from
    ///     Apple's own subsystems and the app cannot suppress it, so a
    ///     filter-by-assignee must use a header or a body. See ROADMAP,
    ///     Phase 0.
    struct Assignee: Decodable, Equatable, Hashable, Sendable {
        let id: String
        let name: String?
        let email: String?

        /// What to show. Falls back to the email only if there is no name,
        /// and to nothing at all if there is neither — an empty space is
        /// better than the word "Unknown" in English on a Bulgarian screen.
        var displayName: String? {
            Self.readable(name) ?? Self.readable(email)
        }

        /// Reject anything that is not a name a person could read.
        ///
        /// MEASURED on the device, 2026-09-22: the task detail route
        /// returned a `createdBy.name` of
        ///
        ///     v1:FTDt/A1v/6KngIxn762VOuI9kQdrKrz69Se6XnFAUBVSb0L/Nm8r
        ///
        /// which is an encryption envelope, not a name. The field is
        /// encrypted at rest and that response did not decrypt it. The
        /// screen rendered it verbatim under "Създадена от", so an operator
        /// was shown 54 characters of base64 where a colleague's name
        /// belongs.
        ///
        /// Raised with the server, and it is theirs to fix. This is the
        /// client half, and it belongs here regardless: a ciphertext is
        /// never something to show a person, whatever the reason it
        /// arrived. Showing nothing loses one fact; showing the blob makes
        /// the screen look broken and teaches the operator to distrust it.
        ///
        /// Matched on the versioned envelope prefix — `v` digits `:` — not
        /// on "looks like base64", which would eventually eat a real value.
        /// A colon cannot appear in a person's name in any case this app
        /// serves.
        private static func readable(_ value: String?) -> String? {
            guard let value else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            guard !isCipherEnvelope(trimmed) else { return nil }
            return trimmed
        }

        static func isCipherEnvelope(_ text: String) -> Bool {
            guard let colon = text.firstIndex(of: ":"), colon > text.startIndex else {
                return false
            }
            let tag = text[text.startIndex..<colon]
            guard tag.first == "v" else { return false }
            let digits = tag.dropFirst()
            return !digits.isEmpty && digits.allSatisfy(\.isNumber)
        }
    }

    var isOverdue: Bool {
        guard let dueAt else { return false }
        return dueAt < Date() && !status.isFinished
    }
}

/// A whole task, as the DETAIL route returns it.
///
/// VERIFIED against production on 2026-09-22 — decoded from a real response
/// before this screen was written, rather than after it failed. The list
/// route's projection was found the other way round and cost a screen.
///
/// The detail route sends THIRTY-THREE keys, not the nineteen of the model:
/// beyond the scalars there are `assignee`, `createdBy` and `reviewer` as
/// objects, `comments`, `links` and `watchers` as arrays, a `_count`, an
/// `sla`, `createdAt`/`updatedAt`, and the soft-delete and retention
/// columns. The extra keys are ignored by Codable, so the model would have
/// worked — but it would have quietly left the useful half on the wire, and
/// "it decoded" is not the same as "we read what was there".
extension WorkItemSummary {
    /// The row a task's own read stands for, for a screen reached by id
    /// (#368): `TaskDetailView` draws its title, kind and status from the
    /// row while it reads the task again.
    init(item: WorkItem) {
        id = item.id
        key = item.key
        title = item.title
        type = item.type
        status = item.status
        severityRaw = item.severity
        dueAt = item.dueAt
        assignee = item.assignee
        assigneeUserId = item.assigneeUserId
        createdAt = item.createdAt
        updatedAt = item.updatedAt
        completedAt = item.completedAt
        // The detail read doesn't say; the list's own row will.
        mayDeleteRaw = nil
        parcelIdsRaw = nil
    }
}

struct WorkItem: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    let tenantId: String
    let type: WorkItemType
    let title: String

    /// ENCRYPTED at rest and sanitised on write, plain text on the wire.
    /// Send plain text, expect plain text — unlike journal `notes`, which is
    /// rich-text HTML and needs `RichText`.
    let description: String?

    /// ABSENT as well as null lands on `.unknown`. `TaskDetail` lists it as
    /// `["string","null"]` and does not require it (contract 2, agri-saas
    /// #1390); `LenientDecodable` reads a null since #182 but cannot be asked
    /// for a key that is not there, so the raw value is optional — as on
    /// `WorkItemSummary` — and the screen reads the folded one.
    ///
    /// Severity is the task's ONE urgency field here: `priority` overlapped
    /// it, and the owner removed it (2026-10-09, #236) — so it is not
    /// modelled, and the extra key is ignored like any other.
    var severity: WorkItemSeverity { severityRaw ?? .unknown }
    private let severityRaw: WorkItemSeverity?
    let status: WorkItemStatus
    let source: WorkItemSource?
    let key: String?

    /// Encrypted at rest, plain text on the wire. See `description`.
    let resolution: String?

    let dueAt: Date?
    let completedAt: Date?
    /// Nullable in the spec (`Task.createdByUserId: string | null`), and
    /// nothing here reads it, so a null must not cost the screen
    /// (agrent-ios#182).
    let createdByUserId: String?
    let assigneeUserId: String?
    let reviewerUserId: String?
    let operationType: FieldOperationType?
    let applicationTechnique: String?
    /// The one key of `metadataJson` the phone reads: the task's catalogue
    /// type, for «Запази като шаблон» (#824). See `TaskMetadata`.
    let metadataJson: TaskMetadata?

    /// The dedupe key the server stores for a create. Present on the way
    /// back; the app sends it as `Idempotency-Key`, not in the body.
    let clientMutationId: String?

    /// Optional for the reason `WorkItemSummary`'s are: `TaskDetail`
    /// requires neither. «Създадена» shows only when there is a date.
    let createdAt: Date?
    let updatedAt: Date?

    /// Three people, all optional, all personal data. Same rule as
    /// `WorkItemSummary.Assignee`: displayable, never logged, never in a
    /// query parameter or a cache key.
    let assignee: WorkItemSummary.Assignee?
    let createdBy: WorkItemSummary.Assignee?
    let reviewer: WorkItemSummary.Assignee?

    let sla: SLA?

    /// How many of each related thing exist, WITHOUT the things themselves.
    ///
    /// The detail payload also carries `links` and `watchers` as arrays, and
    /// they are deliberately not modelled: they were empty on the task
    /// measured, so their element shapes are unknown, and guessing an element
    /// shape is what cost the list screen its first run. `comments` was in
    /// the same position until a screen read it (#225) — see `comments`.
    let counts: Counts?

    /// The task's comments, oldest first — `TaskDetail.comments` in the spec,
    /// «DETAIL ONLY», so they arrive with the task and are cached with it.
    ///
    /// Modelled from the spec's `TaskComment` (2026-10-08), not from a
    /// measured response: every task measured before had none. So each one
    /// decodes on its own — a comment of a shape this build does not read
    /// costs that comment, never the task it hangs off.
    var comments: [TaskComment] { commentsRaw?.items ?? [] }
    private let commentsRaw: LossyList<TaskComment>?

    struct SLA: Decodable, Equatable, Sendable {
        /// NOT displayed, deliberately. It is a server-authored string and
        /// nothing establishes that it is Bulgarian — and this app's one
        /// rule about English is that it reaches the operator only through
        /// an error path we cannot yet translate, never through a label we
        /// chose to render. The breach flags below carry the meaning in
        /// words this app owns.
        let label: String?
        let triageBreach: Bool?
        let resolveBreach: Bool?

        var isBreached: Bool { triageBreach == true || resolveBreach == true }
    }

    struct Counts: Decodable, Equatable, Sendable {
        let comments: Int?
        let evidence: Int?
        let links: Int?
        let watchers: Int?
    }

    private enum CodingKeys: String, CodingKey {
        case id, tenantId, type, title, description
        case severityRaw = "severity"
        case status, source, key, resolution, dueAt, completedAt
        case createdByUserId, assigneeUserId, reviewerUserId
        case operationType, applicationTechnique, clientMutationId, metadataJson
        case createdAt, updatedAt, assignee, createdBy, reviewer, sla
        /// The wire name is `_count`, which is not a legal Swift property
        /// name and would be a poor one anyway.
        case counts = "_count"
        case commentsRaw = "comments"
    }

    /// `metadataJson` is modelled for ONE key, and only through
    /// `TaskMetadata`, whose decode cannot throw. Arbitrary keys with mixed
    /// value types mean even `[String: String]` fails the WHOLE payload on
    /// one Int — the same call as `Parcel.properties` — so the whole object is
    /// still not modelled.
    var isOverdue: Bool {
        guard let dueAt, completedAt == nil else { return false }
        return dueAt < Date()
    }
}

// MARK: - Enums
//
// Every case below was COUNTED against the server's enum definitions, not
// recalled. `LogEntryType` shipped six cases against ten and survived only
// because the live tenant happened to hold two of them; the first `Сеитба`
// entry would have failed the whole list decode, every row vanishing rather
// than the one.
//
// All of them adopt `LenientDecodable` anyway. Counting correctly today does
// not stop the server adding a case tomorrow, and the cost of being wrong is
// asymmetric: a vague label on one field, versus an empty screen.
//
// Bulgarian labels are taken VERBATIM from the web app's `messages/bg.json`
// `taskEnums.*`, so both clients name the same thing the same way to the same
// operator.

enum WorkItemType: String, LenientDecodable, Sendable {
    case improvement = "IMPROVEMENT"
    case task = "TASK"
    case fieldOperation = "FIELD_OPERATION"
    case farmTask = "FARM_TASK"
    case unknown = "UNKNOWN"

    static var unknownCase: Self { .unknown }

    var label: String {
        switch self {
        case .task: "Задача"
        case .farmTask: "Земеделска задача"
        case .fieldOperation: "Земеделска операция"
        case .improvement: "Подобрение"
        case .unknown: "Друго"
        }
    }
}

enum WorkItemSeverity: String, LenientDecodable, Sendable {
    case info = "INFO"
    case low = "LOW"
    case medium = "MEDIUM"
    case high = "HIGH"
    case critical = "CRITICAL"
    case unknown = "UNKNOWN"

    static var unknownCase: Self { .unknown }

    var label: String {
        switch self {
        case .info: "Информация"
        case .low: "Ниска"
        case .medium: "Средна"
        case .high: "Висока"
        case .critical: "Критична"
        case .unknown: "—"
        }
    }
}

/// Eight, and the wording is `taskEnums.status` — NOT `agStatus.operation`.
///
/// The server carries TWO Bulgarian vocabularies for these same codes. The
/// operations view says RESOLVED is "Разрешена", TRIAGED is "Приоритизирана"
/// and CANCELED is "Отменена"; the task vocabulary says "Готова",
/// "Планирана" and "Отказана".
///
/// A phone showing "Готова" where the web shows "Разрешена" for the same row
/// is worse than either word being wrong on its own, because the operator
/// cannot tell whether they are looking at the same record. This is the task
/// list, so it takes the task vocabulary. If a FIELD_OPERATION screen later
/// wants the operations wording that is a deliberate choice for that screen,
/// not a default that leaked.
///
/// ONE WORD DEPARTS, on the owner's word (2026-10-09, #236): CLOSED is
/// «Завършена», not the vocabulary's «Затворена» — the task is complete,
/// not shut. The web is asked to follow; until it does, that one word
/// differs between the two.
enum WorkItemStatus: String, LenientDecodable, Sendable {
    case open = "OPEN"
    case triaged = "TRIAGED"
    case inProgress = "IN_PROGRESS"
    case blocked = "BLOCKED"
    case pendingReview = "PENDING_REVIEW"
    case resolved = "RESOLVED"
    case closed = "CLOSED"
    case canceled = "CANCELED"
    case unknown = "UNKNOWN"

    static var unknownCase: Self { .unknown }

    var label: String {
        switch self {
        case .open: "Отворена"
        case .triaged: "Планирана"
        case .inProgress: "В процес"
        case .blocked: "Блокирана"
        case .pendingReview: "Очаква преглед"
        case .resolved: "Готова"
        case .closed: "Завършена"
        case .canceled: "Отказана"
        case .unknown: "—"
        }
    }

    /// Nothing more is expected to happen to it.
    var isFinished: Bool {
        switch self {
        case .resolved, .closed, .canceled: true
        case .open, .triaged, .inProgress, .blocked, .pendingReview, .unknown: false
        }
    }

    /// Where this status may legally go, via `POST /tasks/:id/status`.
    ///
    /// Taken from the server's `WORK_ITEM_TRANSITIONS`, with ONE removal:
    /// `PENDING_REVIEW` is reachable in the server's table but is not
    /// accepted by this route's schema — it is the field-operation review
    /// gate and is reached by that flow. Sending it gets a zod 400. So it is
    /// absent here rather than offered and refused.
    ///
    /// Offering only legal moves rather than showing a button that fails is
    /// the point: an operator who taps "Завършена" on a CANCELED task and
    /// gets an error has been told the app is broken, when in fact they
    /// asked for something that was never possible.
    ///
    /// `CLOSED` and `CANCELED` are SINKS. Nothing leaves them, by design,
    /// and a task that reaches one is finished with.
    /// ── RESOLVED IS NOT OFFERED AS A DESTINATION (owner, 2026-09-22) ──
    ///
    /// The server permits it from four states and this app offered all
    /// four. The WEB retired it: there an active task closes in one step,
    /// and RESOLVED survives only as an intermediate on rows that already
    /// hold it.
    ///
    /// Two clients disagreeing about a workflow is worse than either
    /// workflow. An operator who marks a task Готова on the phone and
    /// finds their colleague cannot see that step on the laptop has been
    /// given a state the rest of the farm does not use.
    ///
    /// Transitions OUT of `.resolved` are kept, and that is not an
    /// inconsistency: rows already sit in that state, and a task that
    /// cannot be closed because the app declines to name where it is
    /// would be stranded by our own tidiness.
    var allowedNext: [WorkItemStatus] {
        switch self {
        case .open:          [.triaged, .inProgress, .blocked, .closed, .canceled]
        case .triaged:       [.inProgress, .blocked, .closed, .canceled]
        case .inProgress:    [.triaged, .blocked, .closed, .canceled]
        case .blocked:       [.inProgress, .triaged, .closed, .canceled]
        case .pendingReview: [.inProgress, .closed, .canceled]
        // Already there. Kept so such a task can still be moved on.
        case .resolved:      [.inProgress, .closed]
        // Sinks, and an unknown status we cannot reason about at all.
        case .closed, .canceled, .unknown: []
        }
    }

    /// Moving to one of these requires a resolution — required, and
    /// non-empty AFTER the server sanitises it, so a resolution made only of
    /// markup is refused rather than stored as something that renders as
    /// nothing.
    var requiresResolution: Bool {
        switch self {
        case .resolved, .closed, .canceled: true
        case .open, .triaged, .inProgress, .blocked, .pendingReview, .unknown: false
        }
    }
}

enum WorkItemSource: String, LenientDecodable, Sendable {
    case manual = "MANUAL"
    case template = "TEMPLATE"
    case policyReview = "POLICY_REVIEW"
    case audit = "AUDIT"
    case integration = "INTEGRATION"
    case unknown = "UNKNOWN"

    static var unknownCase: Self { .unknown }
}

enum FieldOperationType: String, LenientDecodable, Sendable {
    case spray = "SPRAY"
    case fertilize = "FERTILIZE"
    case seed = "SEED"
    case other = "OTHER"
    case unknown = "UNKNOWN"

    static var unknownCase: Self { .unknown }

    var label: String {
        switch self {
        case .spray: "Пръскане"
        case .fertilize: "Торене"
        case .seed: "Сеитба"
        case .other: "Друга"
        case .unknown: "—"
        }
    }
}

/// One comment on a task — the spec's `TaskComment` (#225).
///
/// `body` is PLAIN TEXT: the server strips every tag and decodes entities
/// on the way in (`sanitizePlainText`), so what is stored is the literal
/// text — «a < b» stays «a < b», and a `<script>` can only be characters.
/// Shown VERBATIM, as the web shows it (a JSX text child): SwiftUI's `Text`
/// draws a string literally, so nothing in it is ever markup here, and no
/// `RichText` pass second-guesses what someone wrote. Encrypted at rest
/// server-side, and on the phone only in the task's `ResponseCache` entry,
/// like the task's own description.
struct TaskComment: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    let body: String
    let createdByUserId: String?
    let createdAt: Date?
    /// `UserRef` — the same id, name and email as a task's people.
    let createdBy: WorkItemSummary.Assignee?

    /// What the comment says, as stored.
    var text: String { body.trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// An array decoded element by element: one that does not decode is
/// dropped and the rest kept. For a list hanging off a record — a bad
/// element must cost that element, not the record.
fileprivate struct LossyList<Element: Decodable & Sendable>: Decodable, Equatable, Sendable
where Element: Equatable {
    let items: [Element]

    private struct Lossy: Decodable {
        let value: Element?
        init(from decoder: Decoder) throws { value = try? Element(from: decoder) }
    }

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var items: [Element] = []
        while !container.isAtEnd {
            if let value = try container.decode(Lossy.self).value { items.append(value) }
        }
        self.items = items
    }
}

/// The task's catalogue type out of `metadataJson` (#824), read so that
/// nothing in that object can fail the task: not an object, a missing key, a
/// number where the type should be — every one of them is `farmTaskType: nil`.
struct TaskMetadata: Decodable, Equatable, Sendable {
    let farmTaskType: String?

    private enum CodingKeys: String, CodingKey { case farmTaskType }

    init(farmTaskType: String?) { self.farmTaskType = farmTaskType }

    init(from decoder: Decoder) throws {
        let container = try? decoder.container(keyedBy: CodingKeys.self)
        farmTaskType = (try? container?.decodeIfPresent(String.self, forKey: .farmTaskType)) ?? nil
    }
}
