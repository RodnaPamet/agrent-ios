import SwiftUI

/// A task reached by id: a tapped notification (#368).
///
/// `TaskDetailView` starts from a row, and a notification carries only the
/// task's id. So the task is read first and its screen is shown from it.
/// The read is cache-first, so the screen's own read of the same task
/// answers at once.
///
/// The assistant opens it too (#907), to close a task: with `closing` the
/// three questions open by themselves over the task, answered as far as the
/// chat went.
struct TaskLinkView: View {
    let id: String

    @State private var store: TaskDetailStore

    /// The answers the assistant heard, and what to do once the task closed.
    private let closing: TaskCloseAnswers?
    private let onClosed: () -> Void
    /// A comment the assistant wrote down, for the page's own box.
    private let commenting: String
    private let onCommented: () -> Void

    init(id: String, closing: TaskCloseAnswers? = nil, onClosed: @escaping () -> Void = {},
         commenting: String = "", onCommented: @escaping () -> Void = {}) {
        self.commenting = commenting
        self.onCommented = onCommented
        self.id = id
        self.closing = closing
        self.onClosed = onClosed
        _store = State(initialValue: TaskDetailStore(id: id))
    }

    var body: some View {
        Group {
            switch store.state {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("Зареждане на задачата")
            case .failed(let message):
                ErrorState(message: message) { await store.load() }
            case .loaded(let item, _):
                TaskDetailView(summary: WorkItemSummary(item: item), closing: closing, onClosed: onClosed,
                               commenting: commenting, onCommented: onCommented)
            }
        }
        .task { if store.state.value == nil { await store.load() } }
    }
}
