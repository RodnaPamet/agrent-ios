import Foundation

/// A task's edit form as the assistant's correction leaves it: the draft with
/// the changes in, and a line for each to read before saving.
struct ProposedTaskEdit: Equatable {
    private(set) var draft: NewTaskDraft
    private var proposed = ProposedLines()
    var lines: [ProposedLines.Line] { proposed.all }

    init(_ changes: [AssistantProposal.FieldChange], to original: NewTaskDraft, now: Date = Date()) {
        draft = original
        for change in changes { apply(change, now: now) }
    }

    private var due: AssistantProposal.Value { draft.hasDue ? .text(BgDate.isoDay(draft.due)) : .empty }

    /// A field this form has no place for is skipped, not guessed at.
    private mutating func apply(_ change: AssistantProposal.FieldChange, now: Date) {
        guard let to = change.to?.text else { return }
        switch change.field {
        case "newName":
            guard !to.isEmpty, proposed.takes(change, over: .text(draft.title), as: "Заглавието") else { return }
            draft.title = to
            proposed.add(change.field, "Заглавие: \(to)")
        case "description":
            guard proposed.takes(change, over: .text(draft.details), as: "Описанието") else { return }
            draft.details = to
            proposed.add(change.field, to.isEmpty ? "Описанието е изчистено" : "Ново описание")
        case "dueOn":
            guard proposed.takes(change, over: due, as: "Срокът") else { return }
            if to.isEmpty {
                draft.hasDue = false
                proposed.add(change.field, "Без срок")
            } else if let day = BgDate.parseISODay(to) {
                draft.hasDue = true
                draft.due = day
                proposed.add(change.field, "Срок: \(BgDate.rowDay(day, now: now))")
            }
        case "assignee":
            draft.assigneeID = to.isEmpty ? nil : to
            proposed.add(change.field, to.isEmpty ? "Без изпълнител" : "Изпълнител: \(change.said ?? "избран")")
        default:
            return
        }
    }
}
