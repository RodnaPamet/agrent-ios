import SwiftUI

/// «Анализ на риска» (owner, 2026-11-07: "risk section in history should
/// also include short analysis on click", the assistant's analysis): the
/// assistant's own sheet, with a question about this parcel already sent,
/// so the answer arrives as the sheet opens and the person can ask on.
///
/// ── What the assistant is told ──
///
/// Its tools read blocks, journal entries, tasks and prices, not a parcel's
/// archive, so the question carries what this screen already holds: the
/// readings as Риск says them, the crop and area, the last seasons with
/// their yields, the last operations and the weeds last seen
/// (`RiskAnalysisQuestion`). The page is the parcel's own template, with its
/// id (agri-saas's `PAGE_ROUTE_TEMPLATE_SET` has it), so the assistant knows
/// which field it is about.
///
/// ── Only with the second answer ──
///
/// Those facts are the farm's, gathered by the app, not typed by the person:
/// what the second switch, «Асистентът да вижда данните на стопанството», is
/// for. With it off — or not yet known — the question is not sent, and the
/// sheet asks for that answer in its place (`AssistantFarmDataAsk`); once
/// given, the question goes. The person may still type their own meanwhile:
/// that is switch 1's, and turning switch 2 on does not erase it.
///
/// ── Asked afresh right before it goes ──
///
/// The server cannot tell these facts from words the person typed, so the
/// phone is the only gate, and what it holds may be stale: switched off on
/// the web while this app was open. So the state is read again just before
/// the question goes (`AIConsent.confirmFarmData`), and it goes only on a
/// fresh yes. A read that fails says so, with «Опитайте отново».
struct RiskAnalysisSheet: View {
    let parcelID: String
    let question: String
    /// A prepared entry chosen in the sheet, as the assistant's button has.
    var open: (TreatmentDraft) -> Void = { _ in }

    @State private var store = AssistantStore()
    @State private var asked = false
    /// The fresh read before sending failed; «Опитайте отново» bumps `attempt`.
    @State private var checkFailed = false
    @State private var attempt = 0
    @State private var consent = AIConsent.shared

    var body: some View {
        AssistantSheet(store: store, context: Self.context(parcelID), open: open,
                       asksFarmData: !asked && Self.asks(consent, checkFailed: checkFailed),
                       checkAgain: Self.unread(consent, checkFailed: checkFailed) ? { checkAgain() } : nil)
            // Not before the person has agreed (#852), to both: the sheet asks
            // first, and the question goes once they have. Again when an
            // answer the person asked themselves finishes, as one in progress
            // holds the question back (`ask`).
            .task(id: "\(Self.maySend(consent)) \(attempt) \(store.asking)") {
                guard !asked, !store.asking, Self.maySend(consent) else { return }
                guard await consent.confirmFarmData() else {
                    // Still yes here, so the read itself failed: say so. A
                    // fresh no has turned the switch off, and the ask is back.
                    // Not when cancelled — the sheet closed, or the person's
                    // own question took the turn — which is no failure.
                    if consent.farmDataOn, !Task.isCancelled { checkFailed = true }
                    return
                }
                guard !asked, !Task.isCancelled else { return }
                asked = Self.ask(question, in: store, context: Self.context(parcelID))
            }
    }

    /// The facts may go: the first answer given, and the second known yes.
    @MainActor static func maySend(_ consent: AIConsent) -> Bool {
        !consent.needsConsent && consent.farmDataOn
    }

    /// The second answer is asked for in the intro's place: known to be no,
    /// or it could not be read (`unread`). Not while a read is on its way —
    /// it may well say yes.
    @MainActor static func asks(_ consent: AIConsent, checkFailed: Bool) -> Bool {
        if unread(consent, checkFailed: checkFailed) { return true }
        return consent.state != nil && !consent.needsConsent && !consent.farmDataOn
    }

    /// The answer could not be read: the check right before sending failed,
    /// or the very first read did and nothing has said since. Either way the
    /// sheet says so and offers «Опитайте отново».
    @MainActor static func unread(_ consent: AIConsent, checkFailed: Bool) -> Bool {
        if consent.state == nil { return consent.readFailed && !consent.reading }
        return checkFailed && !consent.needsConsent
    }

    /// «Опитайте отново»: the first read again when nothing is known — the
    /// gate's task does not run twice, and `maySend` is false until it
    /// answers — or the check before sending, by moving the task's id.
    private func checkAgain() {
        checkFailed = false
        if consent.state == nil {
            Task { await consent.refreshIfUnknown() }
        } else {
            attempt += 1
        }
    }

    /// Sends the question, keeping whatever the person had typed in the
    /// composer meanwhile. False when it did not go (an answer of their own
    /// still in progress).
    @MainActor static func ask(_ question: String, in store: AssistantStore,
                               context: AssistantPageContext) -> Bool {
        let typed = store.draft
        store.draft = question
        store.send(context: context)
        let sent = store.draft.isEmpty
        store.draft = typed
        return sent
    }

    nonisolated static func context(_ parcelID: String) -> AssistantPageContext {
        AssistantPageContext(route: "/t/[tenantSlug]/parcels/[parcelId]", selectedIds: [parcelID])
    }
}

/// The question, from what the history screen holds. Pure, so tests pin it.
@MainActor
enum RiskAnalysisQuestion {
    static func text(parcel: String, risk: ParcelRisk, freshness: Freshness?, trend: String? = nil,
                     rain: String? = nil,
                     seasons: [CropSeason], operations: [ParcelHistoryOperation],
                     weeds: [WeedObservation]) -> String {
        var facts: [String] = []
        let readings = ParcelRiskReadings.spoken(risk, freshness).compactMap { $0 }.joined(separator: "; ")
        facts.append("Сателитни показатели: \(readings).")
        // How even the field is (#562 stage 2), said as over the visible part.
        if let field = risk.withinField, let spread = RiskWithinField.facts(field) { facts.append(spread) }
        if let weakest = risk.weakest.flatMap(RiskWithinField.weakest) { facts.append(weakest) }
        // The rain since the picture (owner, 2026-11-08), and what «влага»
        // measures, so the answer does not call a soaked bare field dry.
        if let rain { facts.append(rain) }
        facts.append(RiskExplanation.moistureNote)
        // The period on screen (#562), so the answer speaks to the same days.
        if let trend { facts.append(trend) }
        let about = [CommodityName.freeText(risk.cropType), risk.areaHa.map { "\(Num.text($0 * 10)) дка" }]
            .compactMap { $0 }.joined(separator: ", ")
        if !seasons.isEmpty {
            facts.append("Реколти: " + seasons.prefix(3).map { Self.clause($0.historyLine) }.joined(separator: "; ") + ".")
        }
        if !operations.isEmpty {
            facts.append("Последни дейности: " + operations.prefix(3).map { Self.clause($0.historyLine) }.joined(separator: "; ") + ".")
        }
        if let walk = weeds.first {
            facts.append("Последно наблюдение на плевели: \(Self.clause(walk.historyLine)).")
        }
        let head = "Направи кратък анализ (3–5 изречения) на риска за парцел «\(parcel)»"
            + (about.isEmpty ? "" : " (\(about))") + "."
        return ([head] + facts + ["Каква може да е причината и какво да проверя на полето?"]).joined(separator: " ")
    }

    /// A row's spoken form inside the sentence, without its full stop.
    private static func clause(_ line: ParcelHistoryLine) -> String {
        var text = line.spoken
        while text.hasSuffix(".") { text.removeLast() }
        return text
    }
}
