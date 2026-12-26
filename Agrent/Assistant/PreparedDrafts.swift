import Foundation

/// The assistant's prepared forms beyond the journal, the expense and the
/// delivery (#907): a task, a note or weeds on a field, a crop season,
/// closing a task, and a change to a record that is already saved.
///
/// ── Each field may be missing ──
///
/// Every field costs itself, never the draft: one odd value is left for the
/// person to fill in, and the rest of what they said is kept. The one thing
/// that may NOT be missing is what the form is opened ON — the field of a
/// note, the task being closed, the record being changed. Without it there is
/// no form, and no button (`AssistantProposal.opensForm`).
extension AssistantProposal {
    /// A named record the server resolved inside the farm. The id is for the
    /// request; the label is what the person sees before they press anything.
    struct NamedRecord: Decodable, Equatable, Sendable, Identifiable {
        let id: String
        let label: String

        init(id: String, label: String) {
            self.id = id
            self.label = label
        }

        private enum CodingKeys: String, CodingKey { case id, label, title }

        /// A parcel comes with a `label`, a task with its `title`.
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            label = try c.lossy(String.self, .label) ?? c.decode(String.self, forKey: .title)
            guard !id.isEmpty, !label.isEmpty else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                        debugDescription: "A record without an id or a name"))
            }
        }
    }

    struct TaskFields: Decodable, Equatable, Sendable {
        var title: String?
        var details: String?
        var farmTaskType: String?
        /// `YYYY-MM-DD`: a due day, which is usually ahead.
        var dueOn: String?
        var parcels: [NamedRecord] = []
        var assignee: Assignee?

        /// `said` is the name as the person wrote it; nil means they asked
        /// for the task to be their own.
        struct Assignee: Decodable, Equatable, Sendable {
            let id: String
            let said: String?
        }

        private enum CodingKeys: String, CodingKey {
            case title, description, farmTaskType, dueOn, chosenParcels, assignee
        }

        init(title: String? = nil, details: String? = nil, farmTaskType: String? = nil, dueOn: String? = nil,
             parcels: [NamedRecord] = [], assignee: Assignee? = nil) {
            self.title = title
            self.details = details
            self.farmTaskType = farmTaskType
            self.dueOn = dueOn
            self.parcels = parcels
            self.assignee = assignee
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(title: c.lossy(String.self, .title), details: c.lossy(String.self, .description),
                      farmTaskType: c.lossy(String.self, .farmTaskType), dueOn: c.lossy(String.self, .dueOn),
                      parcels: c.lossy([NamedRecord].self, .chosenParcels) ?? [],
                      assignee: c.lossy(Assignee.self, .assignee))
        }

        /// «Нова задача» filled in. The name and the parcels' labels travel
        /// with the ids, so the form shows them before its lists have loaded.
        var seed: TaskSeed {
            var seed = TaskSeed(title: title ?? "", details: details ?? "", farmTaskType: farmTaskType)
            seed.due = dueOn.flatMap(BgDate.parseISODay)
            seed.assigneeID = assignee?.id
            seed.assigneeName = assignee?.said
            seed.parcels = parcels.map { TaskSeed.Parcel(id: $0.id, label: $0.label) }
            return seed
        }
    }

    /// A comment on a task, which the server found by the words for it. Without
    /// its text it is no comment, so the draft does not decode.
    struct TaskCommentFields: Decodable, Equatable, Sendable {
        let text: String
        let task: NamedRecord?

        private enum CodingKeys: String, CodingKey { case body, chosenTask }

        init(text: String, task: NamedRecord?) {
            self.text = text
            self.task = task
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let said = try c.decode(String.self, forKey: .body).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !said.isEmpty else {
                throw DecodingError.dataCorruptedError(forKey: .body, in: c, debugDescription: "An empty comment")
            }
            self.init(text: said, task: c.lossy(NamedRecord.self, .chosenTask))
        }
    }

    struct FieldNoteFields: Decodable, Equatable, Sendable {
        var body: String?
        var parcel: NamedRecord?

        private enum CodingKeys: String, CodingKey { case body, chosenParcel }

        init(body: String? = nil, parcel: NamedRecord? = nil) {
            self.body = body
            self.parcel = parcel
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(body: c.lossy(String.self, .body), parcel: c.lossy(NamedRecord.self, .chosenParcel))
        }
    }

    struct WeedsFields: Decodable, Equatable, Sendable {
        var weeds: [String] = []
        var notes: String?
        var observedOn: String?
        var parcel: NamedRecord?

        private enum CodingKeys: String, CodingKey { case weeds, notes, observedOn, chosenParcel }

        init(weeds: [String] = [], notes: String? = nil, observedOn: String? = nil, parcel: NamedRecord? = nil) {
            self.weeds = weeds
            self.notes = notes
            self.observedOn = observedOn
            self.parcel = parcel
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(weeds: c.lossy([String].self, .weeds) ?? [], notes: c.lossy(String.self, .notes),
                      observedOn: c.lossy(String.self, .observedOn),
                      parcel: c.lossy(NamedRecord.self, .chosenParcel))
        }
    }

    struct CropSeasonFields: Decodable, Equatable, Sendable {
        var year: Int?
        /// The catalogue's word when the server knew the crop, else the
        /// person's own. Only carried here: the crop form shows it through
        /// `CommodityName`.
        var cropType: String?
        var yieldKgPerDca: WireDecimal?
        var notes: String?
        var sownOn: String?
        var harvestedOn: String?
        var parcel: NamedRecord?

        private enum CodingKeys: String, CodingKey {
            case year, cropType, yieldKgPerDca, notes, sownOn, harvestedOn, chosenParcel
        }

        init(year: Int? = nil, cropType: String? = nil, yieldKgPerDca: WireDecimal? = nil, notes: String? = nil,
             sownOn: String? = nil, harvestedOn: String? = nil, parcel: NamedRecord? = nil) {
            self.year = year
            self.cropType = cropType
            self.yieldKgPerDca = yieldKgPerDca
            self.notes = notes
            self.sownOn = sownOn
            self.harvestedOn = harvestedOn
            self.parcel = parcel
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(year: c.lossy(Int.self, .year), cropType: c.lossy(String.self, .cropType),
                      yieldKgPerDca: c.lossy(WireDecimal.self, .yieldKgPerDca), notes: c.lossy(String.self, .notes),
                      sownOn: c.lossy(String.self, .sownOn), harvestedOn: c.lossy(String.self, .harvestedOn),
                      parcel: c.lossy(NamedRecord.self, .chosenParcel))
        }
    }

    /// The answers to the three questions of «Завършване». One that wasn't
    /// said stays unanswered, and the form asks it as it always does.
    struct TaskCloseFields: Decodable, Equatable, Sendable {
        var completed: Bool?
        var weeds: [String] = []
        var noWeeds = false
        var comment: String?
        var task: NamedRecord?

        private enum CodingKeys: String, CodingKey { case completed, weeds, noWeeds, comment, chosenTask }

        init(completed: Bool? = nil, weeds: [String] = [], noWeeds: Bool = false, comment: String? = nil,
             task: NamedRecord? = nil) {
            self.completed = completed
            self.weeds = weeds
            self.noWeeds = noWeeds
            self.comment = comment
            self.task = task
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(completed: c.lossy(Bool.self, .completed), weeds: c.lossy([String].self, .weeds) ?? [],
                      noWeeds: c.lossy(Bool.self, .noWeeds) ?? false, comment: c.lossy(String.self, .comment),
                      task: c.lossy(NamedRecord.self, .chosenTask))
        }

        var answers: TaskCloseAnswers {
            let split = WeedCatalogue.split(weeds)
            var answers = TaskCloseAnswers()
            answers.completed = completed
            answers.weeds = split.known
            answers.otherWeeds = split.other
            // Weeds that were named win: «няма плевели» beside them is a
            // contradiction the person has to see, not one to send.
            answers.noWeeds = noWeeds && weeds.isEmpty
            answers.comment = comment ?? ""
            return answers
        }
    }
}

extension KeyedDecodingContainer {
    /// The value, or nil for one that is missing, null or not of its type.
    /// For drafts only, where an odd field is the person's to fill in; a
    /// record the app reads back is decoded strictly.
    func lossy<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
        (try? decodeIfPresent(type, forKey: key)) ?? nil
    }
}
