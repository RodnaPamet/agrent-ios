import SwiftUI

/// «Нова задача» (agrent-ios#372, owner 2026-10-20): the web's
/// `NewTaskModal` fields that a phone needs. Title, description, a due day
/// and who does it. Opened from the + at the top right of «Задачи», and of
/// a parcel's «Задачи» (`NewTaskComposer`).
///
/// Two steps since #388 (owner, 2026-10-21): «Напред» opens «Парцели», where
/// the task's parcels are chosen by block, optionally, and «Създай» is
/// there. Like «Ново мероприятие».
struct NewTaskView: View {
    /// The created task's id, when the answer said; the list reloads and
    /// opens it.
    let onCreated: (String?) -> Void

    /// A parcel's «Задачи» + (owner, 2026-11-06): its block and the parcel
    /// chosen on «Парцели» from the start, which can still be changed. The
    /// seed is what the task library chose (#824): its name, description and
    /// type, filled in; «Празна задача» is `.blank`.
    init(preset: ParcelInBlock? = nil, seed: TaskSeed = .blank, onCreated: @escaping (String?) -> Void) {
        self.onCreated = onCreated
        _blockID = State(initialValue: preset?.locationID)
        said = seed.parcels
        saidAssignee = seed.assigneeID == nil ? nil : seed.assigneeName ?? Self.askerSaid
        _chosen = State(initialValue: Set(seed.parcels.map(\.id) + (preset.map { [$0.parcel.id] } ?? [])))
        _draft = State(initialValue: NewTaskDraft(seed: seed))
    }

    /// The fields and the person the assistant heard (#907), by name. The
    /// chosen parcels are ids, and a form filled by someone else has to say
    /// which fields those are without opening each block.
    private let said: [TaskSeed.Parcel]
    private let saidAssignee: String?

    nonisolated static let askerSaid = "Вие"

    @Environment(\.dismiss) private var dismiss
    @State private var draft: NewTaskDraft
    @State private var people = AssignableUsersStore()
    @State private var me: CurrentUser?
    @State private var path: [Step] = []
    @State private var blocks = TaskBlocksStore()
    @State private var blockID: String?
    @State private var chosen: Set<String> = []
    @State private var saving = false
    @State private var failure: String?
    /// The task, once created: `.some(id)`, the id nil if the answer
    /// couldn't be read. Never created twice (`NewTaskSave`).
    @State private var created: String??
    /// The create's key, kept while the form is unchanged (#758).
    @State private var attempt: KeyedAttempt<NewTaskAPI.Body>?
    /// The parcels linked to it so far.
    @State private var linked: Set<String> = []

    enum Step: Hashable { case parcels }

    /// The route honours no key (see `NewTaskAPI`), so a lost answer may
    /// have made the task: said, rather than a retry promised safe.
    nonisolated static let unsureNote = "Ако връзката е прекъснала, задачата може вече да е създадена. "
        + "Проверете списъка, преди да опитате отново."

    var body: some View {
        NavigationStack(path: $path) {
            List {
                TaskFormFields(draft: $draft,
                               choices: AssignableUsersStore.choices(people.state.value, me: me),
                               peopleFailed: people.state.isFailed,
                               saidAssignee: saidAssignee) {
                    FormListSection(TaskDetailWords.whereTitle) {
                        parcelsRow
                        if let names = Self.names(said, chosen: chosen) {
                            Text(names)
                                .font(.footnote)
                                .foregroundStyle(Palette.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("newTask.saidParcels")
                        }
                    }
                }
            }
            .formList()
            .pageBackground()
            .inlineTitle("Нова задача")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отказ") { dismiss() }
                        .disabled(saving)
                        .accessibilityInputLabels(A11y.Spoken.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Напред") { path.append(.parcels) }
                        .disabled(draft.problem != nil)
                        .accessibilityHint(draft.problem ?? "")
                        .accessibilityInputLabels(A11y.Spoken.next)
                }
            }
            .navigationDestination(for: Step.self) { _ in
                NewTaskParcelsView(
                    store: blocks, blockID: $blockID, chosen: $chosen, harvestOn: draft.harvestDay,
                    saving: saving, failure: failure,
                    primaryTitle: created == nil ? "Създай" : "Опитай пак",
                    onPrimary: { Task { await save() } },
                    onDone: created == nil ? nil : { finish(created ?? nil) })
                // Once the task exists there is no going back to edit it:
                // what step one says is already on the server.
                .floatingBack(disabled: saving || created != nil)
                .toolbar {
                    if created == nil {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Отказ") { dismiss() }
                                .disabled(saving)
                                .accessibilityInputLabels(A11y.Spoken.cancel)
                        }
                    }
                }
            }
            .interactiveDismissDisabled(saving || created != nil)
            // No haptic, by `WriteFeedback`'s rule: this closes onto the
            // list and opens the new task, which is its own confirmation,
            // and a refusal is read out on the parcels step.
            .task { me = await CurrentUserStore.shared.load() }
            .task { await people.load() }
            // The blocks are read as step one opens, so they're in hand by
            // «Напред». A farm with one block has it chosen.
            .task {
                await blocks.load()
                if blockID == nil, let only = blocks.blocks.value, only.count == 1 {
                    blockID = only[0].id
                }
            }
        }
    }

    /// «Къде»: how many parcels are chosen, opening step two as «Напред»
    /// does, on the same terms, since «Създай» is there.
    private var parcelsRow: some View {
        NavigationLink(value: Step.parcels) {
            AdaptiveRow {
                Text("Парцели")
                Spacer(minLength: 8)
                Text(NewTaskSave.chosen(chosen.count))
                    .foregroundStyle(Palette.secondaryText)
            }
        }
        .disabled(draft.problem != nil)
        .accessibilityHint(draft.problem ?? "")
        .accessibilityInputLabels(A11y.spokenNames("Парцели", "Parcels"))
    }

    /// The task, if it doesn't exist yet, then the parcels not linked yet.
    /// The said fields still chosen, by name; nil when there are none.
    nonisolated static func names(_ said: [TaskSeed.Parcel], chosen: Set<String>) -> String? {
        let names = said.filter { chosen.contains($0.id) }.map(\.label)
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }

    private func save() async {
        guard !saving, draft.problem == nil else { return }
        saving = true
        failure = nil
        defer { saving = false }
        let id: String?
        if let made = created {
            id = made
        } else {
            do {
                let next = KeyedAttempt.next(for: draft.body, after: attempt)
                attempt = next
                id = try await NewTaskAPI.create(next.body, idempotencyKey: next.key)
                created = .some(id)
            } catch {
                failure = UserMessage.text(for: error) + " " + Self.unsureNote
                return
            }
        }
        let pending = NewTaskSave.pending(chosen: chosen, linked: linked)
        guard !pending.isEmpty else { return finish(id) }
        guard let id else {
            // A 201 whose body couldn't be read: the task exists, but which
            // one isn't known, so its parcels can't be attached from here.
            failure = "Задачата е създадена, но парцелите не можаха да се добавят. Добавете ги от сайта."
            return
        }
        linked.formUnion(await NewTaskSave.link(pending, to: id) { parcel, task in
            try await TaskLinksAPI.linkParcel(parcel, to: task)
        })
        let missing = NewTaskSave.pending(chosen: chosen, linked: linked).count
        if missing == 0 { finish(id) } else { failure = NewTaskSave.partial(missing) }
    }

    private func finish(_ id: String?) {
        onCreated(id)
        dismiss()
    }
}

/// «Нова задача»'s sheet — the task library first since #824 — opening the
/// task it makes on the stack it was presented from: «Задачи»'s + (#372), top right since 2026-11-06
/// (`ScreenAction`), and a parcel's «Задачи» (owner, same day), with that
/// parcel chosen.
///
/// A modifier, applied INSIDE the stack, rather than state on the screen:
/// the `pushRoute` it reads must be the stack's own, which the screen that
/// builds the stack cannot read (`AppRouterTests`). And on the content, not
/// in the bar's item: a sheet presented from inside an overlay once showed
/// on screen and never reached the accessibility tree (#388); the content
/// is where every other sheet here is presented from.
struct NewTaskComposer: ViewModifier {
    @Binding var isPresented: Bool
    /// The parcel the task is for, chosen on «Парцели» from the start.
    let preset: ParcelInBlock?
    /// The list's reload, before the new task opens over it.
    let reload: @MainActor () async -> Void

    @Environment(\.pushRoute) private var pushRoute

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented) {
            NewTaskFlow(preset: preset) { id in
                Task {
                    await reload()
                    if let id { pushRoute(.taskID(id)) }
                }
            }
        }
    }
}

/// The + sheet's two faces (#824): the task library first, and «Нова
/// задача» once something is chosen there — in the same sheet, so «Отказ» on
/// either closes the whole thing and a parcel's preset survives the choice.
private struct NewTaskFlow: View {
    let preset: ParcelInBlock?
    let onCreated: (String?) -> Void
    @State private var seed: TaskSeed?

    var body: some View {
        if let seed {
            NewTaskView(preset: preset, seed: seed, onCreated: onCreated)
        } else {
            TaskLibraryView { seed = $0 }
        }
    }
}

extension View {
    /// «Нова задача» as a sheet over this view; see `NewTaskComposer`.
    func newTaskComposer(
        isPresented: Binding<Bool>,
        preset: ParcelInBlock? = nil,
        reload: @escaping @MainActor () async -> Void
    ) -> some View {
        modifier(NewTaskComposer(isPresented: isPresented, preset: preset, reload: reload))
    }
}
