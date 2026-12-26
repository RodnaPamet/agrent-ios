import SwiftUI

/// One task, in full.
///
/// ── Why this FETCHES, where the journal's detail does not ──
///
/// `JournalDetailView` takes its entry from the list and fetches nothing,
/// because the journal's list route returns whole entries — every field the
/// screen shows is already in hand when a row is tapped.
///
/// Tasks are the opposite. The list sends a projection of eleven keys; the
/// detail sends thirty-three. Description, resolution, source, the people
/// and the SLA exist ONLY here. Reusing the row would mean a screen
/// whose entire purpose is the fields the row does not carry.
///
/// That costs a spinner and a failure state, which is the honest price of
/// the data actually living somewhere else.
struct TaskDetailView: View {
    let summary: WorkItemSummary

    @State private var store: TaskDetailStore

    /// The close form is up (#226).
    @State private var closing = false

    /// Whether the open form asks about weeds — decided when the tick is
    /// tapped and kept, so the question cannot appear or vanish under the
    /// person's thumb when the parcels finish loading, and the note says
    /// what was asked.
    @State private var closeAsksWeeds = true

    /// A field operation's parcel lines (agrent-ios#138) — nil for every
    /// other kind of task. Decided from the ROW, so the lines start loading
    /// beside the task rather than after it; the web renders its
    /// `FieldOperationPanel` on exactly this condition.
    @State private var lines: FieldOperationStore?

    /// The task «Редактирай» opened on (#382), as it stood at the tap.
    @State private var editing: WorkItem?

    /// A comment being written (#225). Here rather than in the section, so
    /// it survives the task being re-read under it.
    @State private var commentDraft: String
    /// Whoever opened the page with a comment in it hears that it was saved.
    private let onCommented: () -> Void

    /// Who is signed in — whether they may comment (`TaskCommentRules`).
    @State private var people = CurrentUserStore.shared

    /// Every OTHER kind of task's parcels, for its map (agrent-ios#177) —
    /// nil for a field operation, whose lines carry its map. Started beside
    /// the task, as the lines are, not after it.
    @State private var parcels: TaskParcelsStore?
    /// The machines the task uses, and where its machine was last heard
    /// from (#574).
    @State private var machines: TaskMachinesStore
    /// «Нужно ли е уведомление в ЕПОРД?» (#822): its prefilled notice, while
    /// open, and whether the farmer answered it on this page.
    @State private var epordNotice: EpordReminder.Prefill?
    @State private var epordAnswered = false
    /// «Не питай повече» writes the person's setting (#831).
    @State private var epordSetting = EpordReminderSetting()
    /// «Запази като шаблон» (#824): saving, and what to say once it answered.
    @State private var savingTemplate = false
    @State private var templateKey = CreateKey<TaskLibraryAPI.SaveBody>()
    @State private var templateMessage = ""
    @State private var showingTemplateMessage = false

    /// The assistant's answers for «Завършване» (#907): the form opens with
    /// them once the task can be closed here, ONCE. Closed by «Отказ», it is
    /// the tick's again, blank. nil on every other way in.
    @State private var prepared: TaskCloseAnswers?
    @State private var closeStart = TaskCloseAnswers()
    private let onClosed: () -> Void

    init(summary: WorkItemSummary, closing: TaskCloseAnswers? = nil, onClosed: @escaping () -> Void = {},
         commenting: String = "", onCommented: @escaping () -> Void = {}) {
        self.onCommented = onCommented
        _commentDraft = State(initialValue: commenting)
        self.summary = summary
        self.onClosed = onClosed
        _prepared = State(initialValue: closing)
        _store = State(initialValue: TaskDetailStore(id: summary.id))
        let isFieldOperation = summary.type == .fieldOperation
        _lines = State(initialValue: isFieldOperation
            ? FieldOperationStore(taskID: summary.id, taskKey: summary.key)
            : nil)
        _parcels = State(initialValue: isFieldOperation ? nil : TaskParcelsStore(taskID: summary.id))
        _machines = State(initialValue: TaskMachinesStore(taskID: summary.id))
    }

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        // `key` is nullable on the wire — see `WorkItemSummary.key`. «Задача»
        // rather than the title: the title is already the first thing in the
        // content underneath, and a navigation bar repeating it says nothing
        // while costing the width that made `inlineTitle` necessary.
        .inlineTitle(summary.key ?? "Задача")
        .asksAbout(.task(summary.id))
        .sheet(item: $epordNotice) { prefill in
            EpordNewNoticeView(prefill: prefill) { _ in
                // Prepared: this task does not ask again.
                EpordReminder.putOff(summary.id)
                epordAnswered = true
            }
        }
        .toolbar {
            // No «+» here: «Редактирай» (#382, the creator and the farm's
            // administrators), «Завърши» and «Запази като шаблон» (#824, a
            // person who may write) — one of them a button, two or more
            // behind ⋯ (owner, 2026-12-21, #846).
            if let item = store.state.value {
                BarActions([
                    TaskEdit.mayEdit(item, me: people.user)
                        ? BarAction("Редактирай задачата", systemImage: "pencil",
                                    spoken: A11y.Spoken.edit, disabled: store.saving) { editing = item }
                        : nil,
                    TaskCloseRules.mayClose(item, me: people.user)
                        ? BarAction("Завърши задачата", systemImage: "checkmark",
                                    spoken: A11y.Spoken.completeTask, disabled: store.saving) {
                            closeStart = TaskCloseAnswers()
                            closeAsksWeeds = weedParcelIDs != []
                            closing = true
                        }
                        : nil,
                    people.user?.mayWrite ?? true
                        ? BarAction(TaskLibraryWords.saveTemplate, systemImage: "square.on.square",
                                    spoken: A11y.spokenNames(TaskLibraryWords.saveTemplate, "Save as template"),
                                    disabled: savingTemplate) { Task { await saveTemplate(item) } }
                        : nil,
                ])
            }
        }
        .alert(templateMessage, isPresented: $showingTemplateMessage) {
            Button("Добре", role: .cancel) {}
        }
        .sheet(item: $editing) { item in
            EditTaskView(item: item) { await store.load() }
        }
        .sheet(isPresented: $closing) {
            CloseTaskSheet(asksWeeds: closeAsksWeeds, starting: closeStart) { answers in
                await close(with: answers)
            } cancel: {
                closing = false
            }
        }
        // Said rather than nothing happening: the person tapped «Завърши
        // задачата» and would wait for a form that is never coming.
        .onChange(of: cannotClosePrepared, initial: true) { _, why in
            guard let why else { return }
            prepared = nil
            templateMessage = why
            showingTemplateMessage = true
        }
        .onChange(of: opensPrepared, initial: true) { _, ready in
            guard ready, let answers = prepared else { return }
            prepared = nil
            closeStart = answers
            closeAsksWeeds = weedParcelIDs != []
            closing = true
        }
        .writeFeedback(store.writeFeedback)
        .task { if store.state.value == nil { await store.load() } }
        .task { _ = await people.load() }
        // Here and not in the section: the section draws nothing until its
        // parcels arrive, and a task on an empty view is not one to rely on.
        .task { if let parcels, parcels.state.value == nil { await parcels.load() } }
        .task { if machines.linked == nil { await machines.load() } }
        // The last line marked moved the job to PENDING_REVIEW on the
        // server; the chip above should say so without a pull.
        .onChange(of: lines?.finishedJob) { _, _ in
            Task { await store.load() }
        }
    }

    private func saveTemplate(_ item: WorkItem) async {
        guard !savingTemplate else { return }
        savingTemplate = true
        defer { savingTemplate = false }
        do {
            let body = TaskLibraryAPI.saveBody(for: item)
            try await TaskLibraryAPI.save(body, idempotencyKey: templateKey.key(for: body))
            templateKey.succeeded()
            templateMessage = TaskLibraryWords.saved
        } catch {
            templateKey.failed(error)
            templateMessage = UserMessage.text(for: error)
        }
        showingTemplateMessage = true
    }

    /// The parcels a close's weeds are recorded on: the task's own, as
    /// `GET /tasks/{id}/parcels` defines them — which for a field operation
    /// are its lines' parcels, the set the weed route checks against. nil
    /// while they are unknown: the question is still asked, and the weeds
    /// then reach the note only.
    private var weedParcelIDs: [String]? {
        if let lines {
            guard let detail = lines.state.value else { return nil }
            var seen = Set<String>()
            return detail.lines.map(\.parcel.id).filter { seen.insert($0).inserted }
        }
        return parcels?.state.value?.map(\.id)
    }

    /// The prepared form waits for what decides its questions: the task, who
    /// is asking, and the parcels, which say whether weeds are asked about.
    /// Parcels that failed to load don't hold it: the question is then asked.
    private var opensPrepared: Bool {
        guard prepared != nil, let item = store.state.value,
              TaskCloseRules.mayClose(item, me: people.user) else { return false }
        return weedParcelIDs != nil || lines?.state.isFailed == true || parcels?.state.isFailed == true
    }

    /// Why the prepared form cannot open on this task: closed meanwhile, or
    /// somebody else's. nil while either is still being read.
    private var cannotClosePrepared: String? {
        guard prepared != nil, let item = store.state.value, let me = people.user,
              !TaskCloseRules.mayClose(item, me: me) else { return nil }
        return item.status.allowedNext.contains(.closed) ? TaskCloseText.notYours : TaskCloseText.alreadyClosed
    }

    /// The form's answers, sent. nil when the task closed — the sheet goes —
    /// or the refusal, which the sheet shows with the answers kept.
    private func close(with answers: TaskCloseAnswers) async -> String? {
        guard let item = store.state.value else { return TaskCloseText.inProgress }
        let asksWeeds = closeAsksWeeds
        let outcome = await store.close(
            resolution: TaskCloseRules.resolution(answers, asksWeeds: asksWeeds),
            weeds: asksWeeds ? TaskCloseRules.weedsToRecord(answers) : [],
            parcelIDs: weedParcelIDs ?? [],
            note: TaskCloseRules.observationNote(item))
        switch outcome {
        case .refused(let message):
            return message
        case .closed, .closedWithoutWeeds:
            closing = false
            onClosed()
            return nil
        }
    }

    /// A planned spraying in ЕПОРД's window asks whether a notice is needed
    /// (#822); «Да» opens one filled from the task's lines.
    @ViewBuilder
    private func epordReminder(_ item: WorkItem) -> some View {
        if !epordAnswered, let due = item.dueAt,
           EpordReminder.shows(taskID: item.id, operation: item.operationType,
                               farmTaskType: item.metadataJson?.farmTaskType, status: item.status, dueAt: due) {
            EpordReminderCard(due: due) {
                epordNotice = EpordReminder.prefill(due: due, lines: lines?.state.value?.lines ?? [])
            } later: {
                EpordReminder.putOff(item.id)
                epordAnswered = true
            } never: {
                // Off for this person on the server too (#831), so the
                // notification stops as well as the card.
                epordAnswered = true
                Task { await epordSetting.set(false) }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch store.state {
        case .loading:
            // The title and status are already known from the row, so the
            // wait is not blank. A spinner over nothing reads as "this
            // screen is broken"; a spinner under the thing you just tapped
            // reads as "the rest is coming".
            ScrollableState {
                VStack(alignment: .leading, spacing: 16) {
                    header(title: summary.title, status: summary.status)
                    ProgressView().frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }

        case .failed(let message):
            ErrorState(message: message) { await store.load() }

        case .loaded(let item, _):
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header(title: item.title, status: item.status)
                    if store.saving {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Записване…").font(.footnote).foregroundStyle(Palette.secondaryText)
                        }
                    }
                    if let closeNotice = store.closeNotice {
                        // The close landed and the weeds did not reach
                        // every parcel (#226). On the screen, not in a
                        // dialog that dismisses: the parcels' history is
                        // short of what the note says, and someone may want
                        // to add it on the web. The caveat colour — nothing
                        // the person did failed.
                        Text(closeNotice)
                            .font(.footnote)
                            .foregroundStyle(Palette.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    epordReminder(item)
                    FormSections {
                        // Only the record's questions, each in a box, as the
                        // journal's (owner, 2026-12-20: «only those» — what, when,
                        // where — «add Who»). Comments close «Какво».
                        FormSection(TaskDetailWords.what) {
                            what(item)
                            TaskMachinesSection(store: machines, mayManage: people.user?.permissions?.canAdmin == true)
                            related(item)
                            TaskCommentsSection(
                                comments: item.comments,
                                mayComment: TaskCommentRules.mayComment(people.user),
                                draft: $commentDraft,
                                sending: store.commenting,
                                failure: store.commentError
                            ) { text in
                                if await store.addComment(text) {
                                    commentDraft = ""
                                    onCommented()
                                }
                            }
                        }
                        let when = whenRows(item)
                        if !when.isEmpty || item.sla?.isBreached == true {
                            FormSection(TaskDetailWords.when) {
                                factRows(when)
                                // The server sends an `sla.label` too. It is not
                                // rendered — it is a server-authored string and
                                // nothing establishes it is Bulgarian. The breach
                                // is stated in words this app owns.
                                if item.sla?.isBreached == true {
                                    RefusalNote(text: "Просрочен срок за реакция.", icon: "exclamationmark.triangle")
                                }
                            }
                        }
                        // A field operation's lines are its parcels, each with
                        // what is done on it; every other task lists its parcels
                        // on their map.
                        if lines != nil || parcels != nil {
                            FormSection(TaskDetailWords.whereTitle) {
                                if let lines { FieldOperationSection(store: lines) }
                                if let parcels { TaskParcelsSection(store: parcels) }
                            }
                        }
                        // Always: «who» nobody is doing it is an answer too
                        // (owner, 2026-12-22, #886).
                        FormSection(TaskDetailWords.who) { factRows(whoRows(item)) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .refreshable {
                await PullToRefresh.bounded {
                    await store.load()
                    await lines?.load(showCachedFirst: false)
                    await parcels?.load()
                    await machines.load()
                }
            }
            .pageBackground()
        }
    }

    private func header(title: String, status: WorkItemStatus) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.title2.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            CategoryChip(
                text: status.label,
                foreground: status.chipColors.foreground,
                background: status.chipColors.background
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// What the task is: its kind, importance and operation, then what it
    /// says — description and resolution, each under a small heading.
    @ViewBuilder
    private func what(_ item: WorkItem) -> some View {
        factRows(whatRows(item))
        text("Описание", item.description)
        text("Решение", item.resolution)
    }

    private func whatRows(_ item: WorkItem) -> [FactRow] {
        var rows: [FactRow] = [FactRow(label: "Вид", value: item.type.label)]
        // Importance only: priority overlapped it (owner, 2026-10-09, #236).
        rows.append(FactRow(label: "Важност", value: item.severity.label))
        if let op = item.operationType { rows.append(FactRow(label: "Операция", value: op.label)) }
        return rows
    }

    private func whenRows(_ item: WorkItem) -> [FactRow] {
        var rows: [FactRow] = []
        if let due = item.dueAt { rows.append(FactRow(label: "Срок", value: BgDate.full(due), overdue: item.isOverdue)) }
        if let done = item.completedAt { rows.append(FactRow(label: "Завършена", value: BgDate.full(done))) }
        if let created = item.createdAt { rows.append(FactRow(label: "Създадена", value: BgDate.full(created))) }
        return rows
    }

    private func whoRows(_ item: WorkItem) -> [FactRow] {
        var rows = [FactRow(label: "Възложена на",
                            value: TaskDetailWords.assigned(to: item.assignee, id: item.assigneeUserId))]
        if let who = item.reviewer?.displayName { rows.append(FactRow(label: "Проверява", value: who)) }
        if let who = item.createdBy?.displayName { rows.append(FactRow(label: "Създадена от", value: who)) }
        return rows
    }

    /// Label and value down a box, a hairline between them.
    @ViewBuilder
    private func factRows(_ rows: [FactRow]) -> some View {
        ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
            if index > 0 { FormRule() }
            // Colour is not the only channel: the word is spoken too.
            FormFact(label: row.label, value: row.value, emphasis: row.overdue,
                     emphasisColor: Palette.error, spokenEmphasis: "просрочена")
        }
    }

    @ViewBuilder
    private func text(_ label: String, _ value: String?) -> some View {
        // Plain text, NOT RichText. `description` and `resolution` are
        // encrypted at rest and sanitised on write but arrive as plain text,
        // unlike journal notes which are rich-text HTML. Running them
        // through the converter would strip a `<` an agronomist typed.
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let trimmed, !trimmed.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(label)
                Text(trimmed)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
    }

    /// Counts, not contents. `comments`, `links` and `watchers` come back as
    /// arrays and were all empty on the task measured, so their element
    /// shapes are unknown — and guessing an element shape is exactly what
    /// cost the list screen its first run. A count is honest; the elements
    /// get modelled the day a screen reads them against a response that has
    /// some.
    @ViewBuilder
    private func related(_ item: WorkItem) -> some View {
        // No comments here since #225: they are on this screen, under it,
        // and «visible in the web app» would no longer be true of them.
        let parts: [String?] = [
            item.counts?.evidence.flatMap { $0 > 0 ? Plural.bg($0, "доказателство", "доказателства") : nil },
            item.counts?.links.flatMap { $0 > 0 ? Plural.bg($0, "връзка", "връзки") : nil },
        ]
        let present = parts.compactMap { $0 }
        if !present.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle("Свързани")
                // Stated, and stated as unavailable here. An operator who
                // can see "3 коментара" and cannot open them should be told
                // which it is, rather than tapping a number that does
                // nothing.
                ForEach(present, id: \.self) { Text($0).font(.body) }
                Text("Съдържанието им се вижда в уеб приложението.")
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
            }
        }
    }

}

/// One label and value in a task's box.
private struct FactRow {
    let label: String
    let value: String
    var overdue = false
}

/// The task page's boxes (owner, 2026-12-20): the journal's three questions
/// and who.
enum TaskDetailWords {
    static let what = JournalSections.what
    static let when = JournalSections.when
    static let whereTitle = JournalSections.whereTitle
    static let who = "Кой"
    static let noParcels = "Няма посочени парцели."
    static let nobody = "Без изпълнител"

    /// Who the task is with, always in words. Someone whose name can't be
    /// read is still someone, never «Без изпълнител».
    static func assigned(to assignee: WorkItemSummary.Assignee?, id: String?) -> String {
        if let name = assignee?.displayName { return name }
        return assignee == nil && id == nil ? nobody : "Член без име"
    }
}
