import SwiftUI

/// The fields «Нова задача» (#372) and «Редактирай» (#382) share: title,
/// description, a due day and who does it. One form, so the two can't drift.
///
/// In the task page's own boxes (owner, 2026-12-22, #886: «we need who as
/// well for tasks» — «page and forms»): «Какво», «Кога», «Къде», «Кой». For
/// a `formList()`. «Къде» is the caller's: only a new task's parcels are
/// chosen on the phone.
struct TaskFormFields<Place: View>: View {
    @Binding var draft: NewTaskDraft
    let choices: [AssignableUsersStore.Choice]
    /// The farm's people didn't load: the note says what that leaves.
    let peopleFailed: Bool
    /// The name an assignee was said by (#907), shown until the farm's
    /// people load or when they don't: «Никой» over a person who will get
    /// the task is wrong.
    var saidAssignee: String? = nil
    @ViewBuilder var place: Place

    private static var titleExample: String { "напр. Почистване на канала" }

    private var assigneeLabel: String {
        guard let id = draft.assigneeID else { return TaskDetailWords.nobody }
        return choices.first { $0.id == id }?.label ?? saidAssignee ?? TaskDetailWords.nobody
    }

    var body: some View {
        FormListSection(TaskDetailWords.what) {
            field("Заглавие") {
                TextField("Заглавие", text: $draft.title,
                          prompt: .fieldPrompt(Self.titleExample), axis: .vertical)
                    .promptRoom(Self.titleExample)
            }
            field("Описание") {
                TextField("Описание", text: $draft.details,
                          prompt: .fieldPrompt("По избор"), axis: .vertical)
                    .lineLimit(3...10)
            }
        }
        FormListSection(TaskDetailWords.when) {
            Toggle("Краен срок", isOn: $draft.hasDue)
            if draft.hasDue {
                DatePicker("Дата", selection: $draft.due, displayedComponents: .date)
                    .tint(Palette.DatePill.tint)
            }
        }
        place
        FormListSection(TaskDetailWords.who) {
            MenuPicker("Изпълнител", english: "Assignee", selection: $draft.assigneeID,
                       value: assigneeLabel) {
                Text(TaskDetailWords.nobody).tag(String?.none)
                ForEach(choices) { Text($0.label).tag(String?.some($0.id)) }
            }
            Text(peopleFailed
                 ? "Списъкът с хора не се зареди. Задачата може да е без изпълнител или Ваша."
                 : "Изпълнителят вижда задачата в «Задачи» и получава известие.")
                .font(.footnote)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// A field under its name: two share «Какво», and a filled one no longer
    /// shows its prompt. The field itself carries the name to VoiceOver.
    private func field(_ label: String, @ViewBuilder _ input: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.secondaryText)
                .accessibilityHidden(true)
            input()
        }
    }
}
