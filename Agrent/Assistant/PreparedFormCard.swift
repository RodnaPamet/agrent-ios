import Foundation

/// How one of the daily forms the assistant filled (#907) stands in the
/// conversation: the button to it, and what the person has to check. The
/// field or the task is named in the note, because the assistant chose it
/// from the person's words.
struct PreparedFormCard: Equatable {
    let title: String
    let icon: String
    /// The short name Voice Control answers to besides the button's own.
    let spoken: String
    let note: String

    /// nil for a proposal that is not one of them, or that names no field or
    /// task to be opened on (`AssistantProposal.opensForm`).
    init?(_ proposal: AssistantProposal) {
        guard proposal.opensForm else { return nil }
        switch proposal.draft {
        case .task(let fields):
            title = AssistantText.openTask
            icon = AppSurface.tasks.icon
            spoken = "Задача"
            note = AssistantText.preparedTaskNote(fields.title ?? "")
        case .fieldNote(let fields):
            title = AssistantText.openFieldNote
            icon = "note.text"
            spoken = "Бележка"
            note = AssistantText.preparedFieldNoteNote(fields.parcel?.label ?? "")
        case .weeds(let fields):
            title = AssistantText.openWeeds
            icon = "leaf"
            spoken = "Плевели"
            note = AssistantText.preparedWeedsNote(fields.parcel?.label ?? "")
        case .cropSeason(let fields):
            title = AssistantText.openCropSeason
            icon = "calendar"
            spoken = "Култура"
            note = AssistantText.preparedCropSeasonNote(fields.parcel?.label ?? "")
        case .taskClose(let fields):
            title = AssistantText.openTaskClose
            icon = "checkmark.circle"
            spoken = "Завърши"
            note = AssistantText.preparedTaskCloseNote(fields.task?.label ?? "")
        case .taskComment(let fields):
            title = AssistantText.openTaskComment
            icon = "text.bubble"
            spoken = "Коментар"
            note = AssistantText.preparedTaskCloseNote(fields.task?.label ?? "")
        case .listing(let fields):
            title = AssistantText.openListing
            icon = "arrow.left.arrow.right"
            spoken = "Обява"
            note = AssistantText.preparedListingNote(Self.name(fields))
        case .insurance(let fields):
            title = AssistantText.openInsurance
            icon = "checkmark.shield"
            spoken = "Застраховка"
            note = AssistantText.preparedInsuranceNote(fields.parcel?.label ?? "")
        case .offerRequest(let fields):
            title = AssistantText.openOfferRequest
            icon = "tag"
            spoken = "Оферта"
            note = AssistantText.preparedOfferNote(fields.offer?.said ?? "")
        case .message(let fields):
            title = AssistantText.openMessage
            icon = "envelope"
            spoken = "Съобщение"
            note = AssistantText.preparedMessageNote(fields.recipient.said)
        case .change(let fields):
            title = AssistantText.openChange
            icon = "pencil"
            spoken = "Редактирай"
            note = AssistantText.preparedChangeNote(fields.label)
        case .webForm(let prepared):
            title = AssistantText.openWebForm
            icon = "doc.text"
            spoken = prepared.form.title
            note = AssistantText.preparedWebFormNote(prepared.form.title)
        case nil, .treatment, .activity, .cost, .stockReceipt:
            return nil
        }
    }

    /// Which form it was, for «Записано» under an answer that prepared
    /// several.
    static func name(_ proposal: AssistantProposal) -> String? {
        switch proposal.draft {
        case nil: nil
        case .treatment(let fields): fields.productName ?? fields.fertilizerName ?? "запис"
        case .activity: "запис"
        case .cost: "разход"
        case .stockReceipt: "доставка"
        case .task(let fields): fields.title ?? "задача"
        case .fieldNote(let fields): "бележка" + place(fields.parcel)
        case .weeds(let fields): "плевели" + place(fields.parcel)
        case .cropSeason(let fields): "култура" + place(fields.parcel)
        case .taskClose(let fields): fields.task?.label ?? "задача"
        case .taskComment(let fields): "коментар към „\(fields.task?.label ?? "")“"
        case .listing(let fields): name(fields)
        case .insurance(let fields): "застраховка" + place(fields.parcel)
        case .offerRequest(let fields): fields.offer.map { "заявка до „\($0.said)“" } ?? "заявка"
        case .message(let fields): "съобщение до „\(fields.recipient.said)“"
        case .change(let fields): fields.label
        case .webForm(let prepared): prepared.form.title
        }
    }

    /// It goes to somebody outside the farm: «Изпратено», not «Записано».
    static func isSent(_ proposal: AssistantProposal) -> Bool {
        switch proposal.draft {
        case .insurance, .offerRequest, .message: true
        default: false
        }
    }

    /// «продава пшеница, 20 т».
    private static func name(_ fields: AssistantProposal.ListingFields) -> String {
        let side = fields.side.flatMap(ExchangeSide.init(rawValue:)).map { $0.label.lowercased() } ?? "обява"
        let crop = fields.crop.flatMap(CommodityName.canonical)?.lowercased()
        let what = [side, crop].compactMap { $0 }.joined(separator: " ")
        return [what, fields.quantityTonnes.map { "\(NewListingView.fieldText($0.value)) т" }].compactMap { $0 }.joined(separator: ", ")
    }

    private static func place(_ parcel: AssistantProposal.NamedRecord?) -> String {
        parcel.map { " за \($0.label)" } ?? ""
    }
}
