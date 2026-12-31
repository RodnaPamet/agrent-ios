import Foundation

/// A change the assistant PREPARED (#483 phase 2, agri-saas #2636): asked to
/// record something, it answers with a draft, and the phone opens the usual
/// «Нов запис» filled with it for the person to check, complete and send
/// (owner, 2026-10-31: "it opens the usual form, filled"). Nothing is stored
/// before that; the assistant never posts.
///
/// ── Each kind is a form the phone has ──
///
/// `treatment` is `POST /journal/treatments`' human-readable fields; `activity`
/// is `POST /journal/activities`'; `cost` is one expense and `stock_receipt`
/// one delivery to the warehouse (#905). The daily ones (#907) are in
/// `PreparedDrafts.swift`. An id comes only for a field, a task or a person
/// the server resolved inside the farm, and always with the name the form
/// shows for it; the product from the catalogue and the dose's unit are
/// picked in the form. A kind this build does not know is shown
/// as text only, never opened. The proposal is `{kind, draft}` and nothing
/// else: a draft the server refuses arrives as no proposal at all.
struct AssistantProposal: Decodable, Equatable, Sendable {
    /// Every kind this build opens a form for. ONE list: `init(from:)`
    /// decodes by it, and the question carries it to the server
    /// (`requestHeader`), which prepares a delivery only for a phone that can
    /// open one. Said by hand in two places, a kind would be promised and
    /// never drawn, or drawn and never sent.
    enum Kind: String, CaseIterable, Sendable {
        case treatment, activity, cost
        case stockReceipt = "stock_receipt"
        case task
        case fieldNote = "field_note"
        case weeds
        case cropSeason = "crop_season"
        case taskClose = "task_close"
        case taskComment = "task_comment"
        case listing, insurance
        case offerRequest = "offer_request"
        case message
        case change
        case webForm = "page_form"

        /// The names the server knows it by. A correction is named record by
        /// record: the phone gets their forms one at a time.
        var headerNames: [String] {
            switch self {
            case .change: ChangeSubject.allCases.map { "change.\($0.rawValue)" }
            // The bare word as well: composers and forms are named one by one under it.
            case .message: [rawValue] + MessageTarget.allCases.map { "\(rawValue).\($0.rawValue)" }
            case .webForm: [rawValue] + PreparedWebForm.Form.allCases.map { "\(rawValue).\($0.rawValue)" }
            default: [rawValue]
            }
        }
    }

    /// `X-Agrent-Proposals: several, treatment, …, task_close, …`, on every
    /// question. A header, not a body field: an older server refuses a
    /// body with a field it does not know.
    ///
    /// `files` is no kind either: it says any file can be offered for
    /// download, and several under one answer (agri-saas #3900).
    ///
    /// `replies`: the answers to choose from come as buttons (agri-saas #4123).
    ///
    /// `several` is no kind: it says the app shows EVERY form of an answer,
    /// not only the last («Наторих и купих семена» is two), so the server
    /// may prepare more than one (agri-saas #3890). First, because a server
    /// reads only so much of the header, and the web forms' names are last.
    static let requestHeader = [
        "X-Agrent-Proposals": (["several", "files", "replies"] + Kind.allCases.flatMap(\.headerNames)).joined(separator: ", "),
    ]

    let kind: String
    let draft: Draft?

    /// Whether this person may save it: who may write, and a mechanisator for
    /// a note on a task (#915), as on the task itself.
    func mayBeShown(to person: CurrentUser?) -> Bool {
        guard let person else { return false }
        if person.isOperator { return kind == Kind.taskComment.rawValue }
        return person.mayWrite
    }

    enum Draft: Equatable, Sendable {
        case treatment(TreatmentFields)
        case activity(ActivityFields)
        case cost(CostFields)
        case stockReceipt(StockReceiptFields)
        case task(TaskFields)
        case fieldNote(FieldNoteFields)
        case weeds(WeedsFields)
        case cropSeason(CropSeasonFields)
        case taskClose(TaskCloseFields)
        case taskComment(TaskCommentFields)
        case listing(ListingFields)
        case insurance(InsuranceFields)
        case offerRequest(OfferRequestFields)
        case message(MessageFields)
        case change(ChangeFields)
        case webForm(PreparedWebForm)
    }

    struct TreatmentFields: Decodable, Equatable, Sendable {
        let kind: String?
        let occurredOn: String?
        let productName: String?
        let fertilizerName: String?
        let doseValue: WireDecimal?
        let targetNote: String?
        let phenophase: String?
        let pppRegistrationNo: String?
        let quarantinePeriodDays: Int?
        let applicationTechnique: String?
        /// The field the server resolved from the chat (agri-saas#3162):
        /// parcels the person can read, all one crop.
        let chosenParcels: [ChosenParcel]?
        /// The dose unit as said («л/дка»), matched in the form.
        let doseUnitLabel: String?

        private enum CodingKeys: String, CodingKey {
            case kind, occurredOn, productName, fertilizerName, doseValue, targetNote, phenophase,
                 pppRegistrationNo, quarantinePeriodDays, applicationTechnique, chosenParcels, doseUnitLabel
        }

        init(kind: String? = nil, occurredOn: String? = nil, productName: String? = nil, fertilizerName: String? = nil,
             doseValue: WireDecimal? = nil, targetNote: String? = nil, phenophase: String? = nil,
             pppRegistrationNo: String? = nil, quarantinePeriodDays: Int? = nil, applicationTechnique: String? = nil,
             chosenParcels: [ChosenParcel]? = nil, doseUnitLabel: String? = nil) {
            self.kind = kind
            self.occurredOn = occurredOn
            self.productName = productName
            self.fertilizerName = fertilizerName
            self.doseValue = doseValue
            self.targetNote = targetNote
            self.phenophase = phenophase
            self.pppRegistrationNo = pppRegistrationNo
            self.quarantinePeriodDays = quarantinePeriodDays
            self.applicationTechnique = applicationTechnique
            self.chosenParcels = chosenParcels
            self.doseUnitLabel = doseUnitLabel
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            kind = try c.decodeIfPresent(String.self, forKey: .kind)
            occurredOn = try c.decodeIfPresent(String.self, forKey: .occurredOn)
            productName = try c.decodeIfPresent(String.self, forKey: .productName)
            fertilizerName = try c.decodeIfPresent(String.self, forKey: .fertilizerName)
            doseValue = try c.decodeIfPresent(WireDecimal.self, forKey: .doseValue)
            targetNote = try c.decodeIfPresent(String.self, forKey: .targetNote)
            phenophase = try c.decodeIfPresent(String.self, forKey: .phenophase)
            pppRegistrationNo = try c.decodeIfPresent(String.self, forKey: .pppRegistrationNo)
            quarantinePeriodDays = try c.decodeIfPresent(Int.self, forKey: .quarantinePeriodDays)
            applicationTechnique = try c.decodeIfPresent(String.self, forKey: .applicationTechnique)
            // The two new fields cost themselves, never the draft: an older
            // or odd shape leaves the person to pick, as before.
            chosenParcels = (try? c.decodeIfPresent([ChosenParcel].self, forKey: .chosenParcels)) ?? nil
            doseUnitLabel = (try? c.decodeIfPresent(String.self, forKey: .doseUnitLabel)) ?? nil
        }
    }

    struct ChosenParcel: Decodable, Equatable, Sendable {
        let id: String
        let label: String
        let crop: String?
    }

    struct ActivityFields: Decodable, Equatable, Sendable {
        let kind: String?
        let occurredOn: String?
        let harvestKg: WireDecimal?
    }

    /// An expense (agri-saas propose `cost`, owner 2026-11-20): the fields of
    /// `POST /grain/costs` a conversation can state. The crop arrives already
    /// canonical («wheat»); no id, no currency — the review books in euros,
    /// as every line from the phone does.
    struct CostFields: Decodable, Equatable, Sendable {
        let category: String?
        let amount: WireDecimal?
        let incurredOn: String?
        let supplier: String?
        let description: String?
        /// The crop's canonical slug, the wire's `commodityCanonical`. Named
        /// `crop` here because it is data, never shown as is: the review
        /// renders it through `CommodityName`.
        let crop: String?

        private enum CodingKeys: String, CodingKey {
            case category, amount, incurredOn, supplier, description
            case crop = "commodityCanonical"
        }

        init(category: String? = nil, amount: WireDecimal? = nil, incurredOn: String? = nil,
             supplier: String? = nil, description: String? = nil, crop: String? = nil) {
            self.category = category
            self.amount = amount
            self.incurredOn = incurredOn
            self.supplier = supplier
            self.description = description
            self.crop = crop
        }
    }

    /// A delivery to the warehouse as it was said (#905). No id: which
    /// product «белите» are is decided in the form, in front of the person
    /// (`ProductMatch`). A field of an odd shape costs only itself: the rest
    /// of the delivery is still worth opening.
    struct StockReceiptFields: Decodable, Equatable, Sendable {
        let productName: String?
        /// `ItemCategory`, for a product the farm does not have yet.
        let category: String?
        let quantity: WireDecimal?
        /// The unit's KEY: kg, g, t, l, ml or each.
        let unitLabel: String?
        /// EUR for one of `unitLabel`, or `totalCostAmount` for all of it.
        let unitCostAmount: WireDecimal?
        let totalCostAmount: WireDecimal?
        let supplier: String?
        let receivedAt: String?

        private enum CodingKeys: String, CodingKey {
            case productName, category, quantity, unitLabel, unitCostAmount, totalCostAmount, supplier, receivedAt
        }

        init(productName: String? = nil, category: String? = nil, quantity: WireDecimal? = nil,
             unitLabel: String? = nil, unitCostAmount: WireDecimal? = nil, totalCostAmount: WireDecimal? = nil,
             supplier: String? = nil, receivedAt: String? = nil) {
            self.productName = productName
            self.category = category
            self.quantity = quantity
            self.unitLabel = unitLabel
            self.unitCostAmount = unitCostAmount
            self.totalCostAmount = totalCostAmount
            self.supplier = supplier
            self.receivedAt = receivedAt
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func text(_ key: CodingKeys) -> String? { (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil }
            func figure(_ key: CodingKeys) -> WireDecimal? {
                (try? c.decodeIfPresent(WireDecimal.self, forKey: key)) ?? nil
            }
            self.init(productName: text(.productName), category: text(.category), quantity: figure(.quantity),
                      unitLabel: text(.unitLabel), unitCostAmount: figure(.unitCostAmount),
                      totalCostAmount: figure(.totalCostAmount), supplier: text(.supplier),
                      receivedAt: text(.receivedAt))
        }
    }

    private enum CodingKeys: String, CodingKey { case kind, draft }

    init(kind: String, draft: Draft?) {
        self.kind = kind
        self.draft = draft
    }

    /// A draft that does not decode costs the button, never the answer.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(String.self, forKey: .kind)
        switch Kind(rawValue: kind) {
        case .treatment:
            draft = (try? c.decode(TreatmentFields.self, forKey: .draft)).map(Draft.treatment)
        case .activity:
            draft = (try? c.decode(ActivityFields.self, forKey: .draft)).map(Draft.activity)
        case .cost:
            draft = (try? c.decode(CostFields.self, forKey: .draft)).map(Draft.cost)
        case .stockReceipt:
            draft = (try? c.decode(StockReceiptFields.self, forKey: .draft)).map(Draft.stockReceipt)
        case .task:
            draft = (try? c.decode(TaskFields.self, forKey: .draft)).map(Draft.task)
        case .fieldNote:
            draft = (try? c.decode(FieldNoteFields.self, forKey: .draft)).map(Draft.fieldNote)
        case .weeds:
            draft = (try? c.decode(WeedsFields.self, forKey: .draft)).map(Draft.weeds)
        case .cropSeason:
            draft = (try? c.decode(CropSeasonFields.self, forKey: .draft)).map(Draft.cropSeason)
        case .taskClose:
            draft = (try? c.decode(TaskCloseFields.self, forKey: .draft)).map(Draft.taskClose)
        case .taskComment:
            draft = (try? c.decode(TaskCommentFields.self, forKey: .draft)).map(Draft.taskComment)
        case .listing:
            draft = (try? c.decode(ListingFields.self, forKey: .draft)).map(Draft.listing)
        case .insurance:
            draft = (try? c.decode(InsuranceFields.self, forKey: .draft)).map(Draft.insurance)
        case .offerRequest:
            draft = (try? c.decode(OfferRequestFields.self, forKey: .draft)).map(Draft.offerRequest)
        case .message:
            draft = (try? c.decode(MessageFields.self, forKey: .draft)).map(Draft.message)
        case .change:
            draft = (try? c.decode(ChangeFields.self, forKey: .draft)).map(Draft.change)
        case .webForm:
            draft = (try? c.decode(PreparedWebForm.self, forKey: .draft)).map(Draft.webForm)
        case nil:
            draft = nil
        }
    }

    /// «Нов запис» filled from the draft, or nil when there is nothing this
    /// phone can open: an unknown kind or an unreadable draft.
    func entry(today: Date = Date()) -> TreatmentDraft? {
        guard let draft else { return nil }
        var entry = TreatmentDraft(date: today)
        switch draft {
        case .treatment(let fields):
            entry.kind = fields.kind.flatMap { TreatmentDraft.Kind(rawValue: $0) } ?? .spray
            entry.activity = nil
            entry.date = Self.day(fields.occurredOn, today: today)
            entry.productText = fields.productName ?? fields.fertilizerName ?? ""
            entry.doseText = fields.doseValue.map { NewListingView.fieldText($0.value) } ?? ""
            entry.pestText = fields.targetNote ?? ""
            entry.phenophaseText = fields.phenophase ?? ""
            entry.registrationText = fields.pppRegistrationNo ?? ""
            entry.quarantineText = fields.quarantinePeriodDays.map(String.init) ?? ""
            if let technique = fields.applicationTechnique.flatMap({ ApplicationTechnique(rawValue: $0.lowercased()) }) {
                entry.technique = technique
            }
            // The field and unit from the chat (#663): ticked and chosen in
            // the form, for the person to check. One crop per record.
            let parcels = fields.chosenParcels ?? []
            entry.saidParcels = Set(parcels.map(\.id))
            entry.saidCrop = parcels.compactMap(\.crop).first
            entry.saidUnit = fields.doseUnitLabel
        case .activity(let fields):
            guard let work = fields.kind.flatMap(ActivityKind.init(rawValue:)) else { return nil }
            entry.activity = work
            entry.date = Self.day(fields.occurredOn, today: today)
            entry.harvestText = fields.harvestKg.map { NewListingView.fieldText($0.value) } ?? ""
        case .cost, .stockReceipt, .task, .fieldNote, .weeds, .cropSeason, .taskClose, .taskComment, .listing,
             .insurance, .offerRequest, .message, .change, .webForm:
            // Not journal records: each opens a form of its own.
            return nil
        }
        return entry
    }

    /// An expense draft as the review the person checks before «Запиши»,
    /// or nil when this proposal is not one.
    func costReview(crops: [CropChoice] = [], today: Date = Date()) -> InvoiceReview? {
        guard case .cost(let fields)? = draft else { return nil }
        return InvoiceReview(proposed: fields, crops: crops, today: today)
    }

    /// Whether there is a form to open. A daily form needs what it is opened
    /// ON: a note without its field, or a closing without its task, is a
    /// button that could open nothing.
    var opensForm: Bool {
        switch draft {
        case nil: false
        case .treatment, .cost, .stockReceipt, .listing, .webForm: true
        case .insurance(let fields): fields.parcel != nil
        case .offerRequest(let fields): fields.offer != nil
        case .message(let fields): !fields.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .activity(let fields): fields.kind.flatMap(ActivityKind.init(rawValue:)) != nil
        case .task(let fields): !(fields.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .fieldNote(let fields): fields.parcel != nil
        case .weeds(let fields): fields.parcel != nil
        case .cropSeason(let fields): fields.parcel != nil
        case .taskClose(let fields): fields.task != nil
        case .taskComment(let fields): fields.task != nil
        case .change(let fields): !fields.changes.isEmpty
        }
    }

    /// A delivery's words for «Нова доставка», or nil when this proposal is
    /// not one.
    var delivery: StockReceiptFields? {
        guard case .stockReceipt(let fields)? = draft else { return nil }
        return fields
    }

    /// The draft's day, never in the future: the form records done work, and
    /// its date picker stops at today.
    private static func day(_ text: String?, today: Date) -> Date {
        guard let text, let day = BgDate.parseISODay(text) else { return today }
        return min(day, today)
    }
}
