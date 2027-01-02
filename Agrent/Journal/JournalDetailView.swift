import QuickLook
import SwiftUI

/// One diary entry, in full.
///
/// The list could not be opened before this existed, which meant `notes` —
/// the substance of an entry, the part a person actually writes — was not
/// visible anywhere in the app. `JournalRow` renders title, type, date and
/// status and never touches `notes`, so an operator could see THAT something
/// was recorded and never WHAT. On a register the ДНЕВНИК PDF is generated
/// from, that is the difference between a list and a record.
///
/// ── Why this fetches (almost) nothing ──
///
/// The list endpoint returns whole `LogEntry` values, so every field shown
/// here is already in hand when the row is tapped. A `GET /journal/:id` on
/// push would add a spinner, a failure mode and an empty state to data that
/// cannot be missing. The cost is that an entry edited elsewhere since the
/// last list load shows the older text, which is the same staleness the list
/// itself carries. If freshness ever has to be exact here, the endpoint
/// exists.
///
/// A treatment's entry makes two reads, neither with a spinner or an empty
/// state. Until each answers, and if it can't, the screen is what it was:
/// - its progress (`UnfinishedTreatmentSection`, #326): whether every parcel
///   it was sent for reached the register, which the row can't say;
/// - its corrections (`TreatmentCorrectionsSection`, #392): «Коригирано на
///   … от …» and what each field said before.
///
/// ── Why it is read-only ──
///
/// The server offers PUT/PATCH and DELETE on an entry — /restore and /purge
/// were retired with «Кошче» (agri-saas #2254, 2026-10-24), and a DELETE now
/// erases. Neither is wired up here on purpose: they are writes against a
/// legally-filed register, and which of them belongs on a phone — and behind
/// what confirmation — is a decision to take deliberately, in its own change,
/// not a button to add because the endpoint happened to exist.
///
/// One such decision was taken (owner, 2026-10-15): an administrator may
/// abandon a treatment the server can't finish, from here
/// (`UnfinishedTreatmentSection`). That is the treatment route's own DELETE,
/// for incomplete treatments only. An entry's DELETE stays off the phone.
///
/// And a second (owner, 2026-10-24): «Коригирай» on a recorded treatment,
/// for its creator and the farm's administrators (#392). That is the
/// treatment's own correction route (`TreatmentCorrectionAPI`), under the
/// treatment's version, never the entry's PUT/PATCH. Pruning, cultivation and
/// a harvest have theirs (`ActivityCorrectionAPI`, #439, owner 2026-10-25):
/// the same button, the address picked by the row's kind.
///
/// ── A treatment, and its ДНЕВНИК again (#320) ──
///
/// A folded treatment's row carries what was done — product, dose, period,
/// parcels — so those are shown from it, still without a fetch. Its PDF is
/// the one read here, and only on a tap: the screen right after a save is
/// not the only time a farmer needs the page an inspector asks for.
///
/// ── Layout ──
///
/// Everything is a full-width row in one vertical stack. The list's own
/// `HStack` of chip + date is exactly what fails at accessibility sizes:
/// two flexible items sharing one line reflow independently and fight, and
/// the wide month name breaks mid-word when what is left is too narrow. A
/// detail screen has the whole width to spend, so nothing here shares a line
/// with anything else and there is no reflow to get wrong.
struct JournalDetailView: View {
    let entry: LogEntry

    /// The treatment this entry stands for — nil for an entry folded to
    /// itself, whose object says only that it is none.
    /// The journal's own stack: «Виж на картата» pushes a route onto it (#399).
    @Environment(\.pushRoute) private var pushRoute

    @State private var people = CurrentUserStore.shared
    @State private var correcting = false
    /// What «Коригирай» saved, shown over the row this screen was opened
    /// with: the route carries a value, so the list reading again does not
    /// reach it.
    @State private var corrected: TreatmentCorrection.Saved?
    /// The same for pruning, cultivation or a harvest: only the day shows.
    @State private var activityCorrected: ActivityCorrection.Saved?
    /// Bumped by each save, so «Корекции» reads the newest one in.
    @State private var trailRevision = 0
    /// The treatment's corrections (agri-saas #2292); nil until read.
    @State private var trail: TreatmentCorrectionTrail?
    /// How far the server got with it (#326); nil until read. Read here,
    /// not by its section, for the reason `UnfinishedTreatmentSection` gives.
    @State private var progress: TreatmentProgress?
    /// «Изтегли PDF»'s read, its button in the bar (owner, 2026-10-26).
    @State private var pdf = TreatmentDocument()
    /// «Изтегли Excel»'s, for a spraying (owner, 2027-01-02).
    @State private var excel = TreatmentSpreadsheet()

    private var treatment: JournalTreatment? {
        guard let row = entry.treatment, row.isTreatment else { return nil }
        return corrected.map(row.applying) ?? activityCorrected.map(row.applying) ?? row
    }

    /// The day, as corrected when it was.
    private var occurredAt: Date? {
        (corrected?.definition.occurredOn ?? activityCorrected?.definition.occurredOn)
            .flatMap(BgDate.parseISODay) ?? entry.occurredAt
    }

    /// «Коригирай»'s offer, for either route.
    private var mayCorrect: Bool {
        TreatmentCorrection.offered(entry, to: people.user) || ActivityCorrection.offered(entry, to: people.user)
    }

    /// The entry's PDF, for whoever may download the farm's files (agri-saas
    /// #3877).
    private var offersExport: Bool { people.user?.mayExport ?? true }

    /// The facts in the journal's sections (#770).
    private var sections: JournalSections {
        JournalSections(date: occurredAt.map(BgDate.full) ?? LogEntry.noDate,
                        treatment: treatment,
                        areaLabel: treatment.map(Self.areaLabel))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                FormSections {
                    ForEach(sections.sections) { section in
                        FormSection(section.title) {
                            ForEach(Array(section.facts.enumerated()), id: \.element.id) { index, fact in
                                if index > 0 { FormRule() }
                                LabelledFact(fact: fact)
                            }
                            if section.title == JournalSections.whereTitle { mapButton }
                        }
                    }
                }
                if let stock = progress?.stock, stock.saysSomething { RecordStockSection(stock: stock) }
                if let trail, !trail.corrections.isEmpty {
                    // Under the facts it qualifies (#392): what they said
                    // before, and who changed them when.
                    TreatmentCorrectionsSection(trail: trail)
                }
                // An application's own section: finishing or ending it
                // (`isApplication`, which a sowing is too). Not on pruning,
                // cultivation or harvest, which the treatments route doesn't
                // post.
                if let treatment, treatment.isApplication, let handle = treatment.treatmentGroupId?.recorded,
                   let progress, !progress.complete {
                    UnfinishedTreatmentSection(handle: handle, progress: $progress,
                                               mayFinish: TreatmentCorrection.offered(entry, to: people.user))
                }
                // «Изтегли PDF» is in the bar, which has no room for why it
                // failed: said here, where the button used to be.
                if let failure = pdf.failure ?? excel.failure {
                    Text(failure)
                        .foregroundStyle(Palette.error)
                        .fixedSize(horizontal: false, vertical: true)
                }
                notes
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .pageBackground()
        .inlineTitle("Запис")
        .asksAbout(.diaryRecord(entry.id))
        // «Коригирай» and «Изтегли PDF» at the top right (owner, 2026-10-26),
        // as a task's «Редактирай» and the journal's «Дневник (PDF)» are,
        // rather than as two more full-width buttons under the facts.
        .toolbar {
            // «Коригирай» and the entry's PDF — one of them a button, both
            // behind ⋯ (owner, 2026-12-21, #846). The PDF is its ДНЕВНИК pages
            // (`isInBabhRegister`) for a spraying or a fertilising, never a
            // sowing's; other work's is its page of «Дневник на
            // стопанството» (owner, 2026-11-01), never the БАБХ form, which
            // has no row for it (agri-saas #2697).
            if let treatment {
                let handle = treatment.treatmentGroupId?.recorded
                let kind = Self.entryDocument(isApplication: treatment.isApplication,
                                              isInBabhRegister: treatment.isInBabhRegister,
                                              hasActivityKind: treatment.activityKind != nil)
                let activity = kind == .farmDiary
                BarActions([
                    handle != nil && mayCorrect
                        ? BarAction(TreatmentCorrection.actionTitle, systemImage: "pencil",
                                    spoken: A11y.Spoken.correctTreatment) { correcting = true }
                        : nil,
                    handle.flatMap { handle in
                        guard kind != nil, offersExport else { return nil }
                        let title = pdf.generating ? "Изготвяне на PDF…"
                            : activity ? "Дневник на стопанството" : "Изтегли PDF"
                        return BarAction(title, systemImage: "doc.richtext",
                                         hint: activity ? TreatmentDocumentButton.activityNote
                                             : TreatmentSavedView.documentNote,
                                         spoken: activity
                                             ? A11y.spokenNames("Дневник на стопанството", "Изтегли PDF", "Farm diary")
                                             : A11y.spokenNames("Изтегли PDF", "Изтегли", "Download PDF", "Download"),
                                         disabled: pdf.generating) {
                            Task { await pdf.download(handle, activity: activity) }
                        }
                    },
                    // The EU's file is for plant protection: a fertilising and
                    // other work are not in it.
                    handle.flatMap { handle in
                        guard treatment.treatmentKind == .spray, offersExport else { return nil }
                        return BarAction(excel.downloading ? "Изготвяне на Excel…" : "Изтегли Excel", systemImage: "tablecells",
                                         spoken: A11y.spokenNames("Изтегли Excel", "Excel", "Download Excel"),
                                         disabled: excel.downloading) {
                            Task { await excel.download(handle) }
                        }
                    },
                ])
            }
        }
        .sheet(isPresented: $correcting) {
            if let treatment, let handle = treatment.treatmentGroupId?.recorded {
                // The kind picks the route: each refuses the other's.
                if treatment.activityKind != nil {
                    ActivityCorrectionFlow(handle: handle) { saved in
                        activityCorrected = saved
                        didCorrect()
                    }
                } else {
                    TreatmentCorrectionFlow(handle: handle, unitSymbol: treatment.doseUnit?.recorded) { saved in
                        corrected = saved
                        didCorrect()
                    }
                }
            }
        }
        .quickLookPreview($pdf.document)
        .sheet(item: $excel.shared, onDismiss: ExportsAPI.removeKept) { ShareSheet(items: [$0.url]) }
        // Removed when Quick Look closes, not on `onDisappear`, which fires
        // under the full-screen preview (`FarmRecordAPI.removeGenerated`).
        .onChange(of: pdf.document) { _, now in
            if now == nil { FarmRecordAPI.removeGenerated() }
        }
        // Said, not only drawn: the bar's button came back with nothing.
        .onChange(of: pdf.failure) { _, now in
            guard let now else { return }
            AccessibilityNotification.Announcement(now).post()
        }
        .onChange(of: excel.failure) { _, now in
            guard let now else { return }
            AccessibilityNotification.Announcement(now).post()
        }
        .task(id: TrailKey(handle: treatment?.treatmentGroupId?.recorded, revision: trailRevision)) {
            await readTrail()
        }
        // Again after a correction, which moves the stock (#906).
        .task(id: TrailKey(handle: treatment?.treatmentGroupId?.recorded, revision: trailRevision)) {
            guard let handle = treatment?.treatmentGroupId?.recorded else { return }
            progress = await UnfinishedTreatmentSection.read(handle)
        }
    }

    /// «Корекции» reads the newest one in, and it is said: the sheet closing
    /// onto the corrected entry is the only other sign.
    private func didCorrect() {
        trailRevision += 1
        AccessibilityNotification.Announcement("Корекцията е запазена.").post()
    }

    private struct TrailKey: Hashable {
        let handle: String?
        let revision: Int
    }

    /// «Корекции», for any treatment or other work: the read is open to
    /// everyone who can see it, on the route the kind names, as «Коригирай»'s
    /// is. A failure keeps what was there, which is nothing at first.
    private func readTrail() async {
        guard let treatment, let handle = treatment.treatmentGroupId?.recorded else { return }
        let read: TreatmentCorrectionTrail?
        if treatment.activityKind != nil {
            read = try? await ActivityCorrectionAPI.corrections(handle)
        } else {
            read = try? await TreatmentCorrectionAPI.corrections(handle)
        }
        if let read { trail = read }
    }

    // MARK: - Header

    /// The operator's own words, underlined, with the
    /// kind and the status as a stamp beside it.
    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                // The treatment's product as corrected, when it was: the title
                // is the product (`displayTitle`), and the server retitles a
                // corrected product's entries (agri-saas #2293).
                Text(treatment?.foldedProduct ?? entry.displayTitle)
                    .font(.title.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Stamp(text: entry.status.label)
                    .padding(.top, 6)
                    .accessibilityLabel("Статус: \(entry.status.label)")
            }
            FormRule()
            CategoryChip(
                text: entry.type.label,
                foreground: entry.type.chipColors.foreground,
                background: entry.type.chipColors.background
            )
            .accessibilityLabel("Вид: \(entry.type.label)")
        }
    }

    /// «Виж на картата», at the foot of «Къде» (#399, owner 2026-10-22): the
    /// section says how many parcels, the map says which.
    @ViewBuilder
    private var mapButton: some View {
        if let treatment, let handle = treatment.treatmentGroupId?.recorded {
            Button {
                pushRoute(.treatmentMap(handle: handle, title: treatment.isApplication
                    ? TreatmentMapView.title(for: treatment.treatmentKind) : "Парцели"))
            } label: {
                Label(TreatmentMapView.buttonTitle, systemImage: "map").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityInputLabels(A11y.Spoken.seeOnMap)
        }
    }

    /// «Третирана площ» on a spraying, «Наторена площ» on a fertilising,
    /// and plain «Площ» on other work, which treats nothing.
    nonisolated static func areaLabel(_ treatment: JournalTreatment) -> String {
        switch treatment.treatmentKind {
        case let kind?: kind.areaWord
        case nil: treatment.isApplication ? "Третирана площ" : "Площ"
        }
    }

    // MARK: - Notes

    /// The reason this screen exists.
    @ViewBuilder
    private var notes: some View {
        // Server notes are HTML — see RichText. An entry whose whole body
        // is an empty `<p></p>` therefore lands in the "no notes" branch
        // below rather than rendering as a blank area, which is the right
        // answer for both: there is nothing to read either way.
        let text = entry.notes
            .map(RichText.plainText)?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        FormSection(JournalSections.notes) {
            if let text, !text.isEmpty {
                Text(text)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            } else {
                // An entry with no notes is a real and ordinary state. Saying
                // so is better than a blank area that reads as a failure to
                // load — the screen should never be ambiguous about whether
                // it has nothing to show or has not shown it.
                Text("Няма бележки по този запис.")
                    .font(.body)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A label above its value, never beside it.
///
/// Beside-it is the shape that fails: a label and a value on one line each
/// take what they can and neither can be told which should win, so at large
/// text sizes both wrap and the result is unreadable. Stacked, each gets the
/// full width and wraps only against the screen edge.
private struct LabelledFact: View {
    let fact: JournalSections.Fact
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The label column, growing with the text size.
    @ScaledMetric(relativeTo: .footnote) private var labelWidth: CGFloat = 118

    var body: some View {
        // A document's two columns — the printed label, the value beside it —
        // stacked at the accessibility sizes, where a column would squeeze
        // both into a word a line.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            // Printed, as on the form.
            Text(fact.label)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.secondaryText)
                .frame(width: dynamicTypeSize.isAccessibilitySize ? nil : labelWidth, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            // Filled in; the dates to keep set apart.
            Text(fact.value)
                .fontWeight(fact.marked ? .semibold : .regular)
                .foregroundStyle(fact.marked ? Palette.warning : .primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // One element to VoiceOver: "Доза, 3,5 грама на декар" rather than
        // two unrelated stops.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(A11y.sentence([fact.label, fact.spoken ?? fact.value]))
    }
}

/// Which PDF an entry offers: its БАБХ ДНЕВНИК pages for a spraying or a
/// fertilising, its page of «Дневник на стопанството» for other work (owner,
/// 2026-11-01), never both and never the БАБХ form for work it has no row for
/// (agri-saas #2697).
enum EntryDocument: Equatable { case babh, farmDiary }

extension JournalDetailView {
    nonisolated static func entryDocument(isApplication: Bool, isInBabhRegister: Bool, hasActivityKind: Bool) -> EntryDocument? {
        if isApplication && isInBabhRegister { return .babh }
        return hasActivityKind ? .farmDiary : nil
    }
}
