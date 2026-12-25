import SwiftUI

/// «Редактирай задачата» with the assistant's changes in it, once the task
/// itself is read: the form compares them with what the task says NOW, not
/// with what it said when the question was asked.
struct PreparedTaskEdit: View {
    let fields: AssistantProposal.ChangeFields
    let onSaved: () -> Void

    @State private var store: TaskDetailStore
    /// Set once the fresh task is in, and never again: a later refresh must
    /// not swap the form under somebody who is typing in it.
    @State private var item: WorkItem?
    @State private var failure: String?
    @State private var people = CurrentUserStore.shared
    @Environment(\.dismiss) private var dismiss

    init(fields: AssistantProposal.ChangeFields, onSaved: @escaping () -> Void) {
        self.fields = fields
        self.onSaved = onSaved
        _store = State(initialValue: TaskDetailStore(id: fields.recordID))
    }

    var body: some View {
        if let item {
            EditTaskView(item: item, proposed: fields.changes) { onSaved() }
        } else {
            NavigationStack {
                Group {
                    if let failure {
                        ErrorState(message: failure) { await load() }
                    } else {
                        ProgressView().accessibilityLabel("Зареждане на задачата")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .pageBackground()
                .inlineTitle("Редактирай задачата")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Отказ") { dismiss() }
                            .accessibilityInputLabels(A11y.Spoken.cancel)
                    }
                }
            }
            .task { await load() }
        }
    }

    private func load() async {
        failure = nil
        await store.load()
        guard let read = store.state.value else {
            failure = store.state.failureText ?? AssistantText.recordNotRead
            return
        }
        if TaskEdit.mayEdit(read, me: people.user) {
            item = read
        } else {
            failure = AssistantText.taskNotYours
        }
    }
}
