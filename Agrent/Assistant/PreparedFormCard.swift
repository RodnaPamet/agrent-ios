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
        case .change(let fields): fields.label
        case .webForm(let prepared): prepared.form.title
        }
    }

    private static func place(_ parcel: AssistantProposal.NamedRecord?) -> String {
        parcel.map { " за \($0.label)" } ?? ""
    }
}
