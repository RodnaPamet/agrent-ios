import SwiftUI

/// «Запиши култура» (owner, 2026-11-06): what a parcel grew in a harvest
/// year, from the «+» on its history's РЕКОЛТИ.
///
/// ── The web's form, field for field ──
///
/// `AddCropSeasonModal`: «Стопанска година», with the web's hint that an
/// autumn-sown crop belongs to the FOLLOWING year's harvest, and «Култура»
/// from the parcel catalogue (`CommodityName.cropCatalogue`). No dates and
/// no notes, as there: the archive's job is "what grew here which year",
/// and a back-filled year is rarely remembered to the day.
///
/// ── Back-fillable, on purpose ──
///
/// The years run from two ahead (the server's `YEARS_AHEAD`) back to its
/// `MIN_YEAR`. An archive whose first entry can only be today is not an
/// archive.
///
/// ── Sent once ──
///
/// The route takes no `Idempotency-Key` (`NewCropSeason`), so nothing here
/// retries, and a failure says the season may exist before it invites the
/// second tap that would make it twice.
///
/// ── And a correction (#542, owner 2026-11-06) ──
///
/// Opened on a РЕКОЛТИ row (`editing`), the same form, filled in; «Запази»
/// sends only what changed (`CropSeasonChange`), and nothing at all when
/// nothing did.
///
/// ── And the yield (owner, 2026-11-06; agri-saas #2802) ──
///
/// "Реколти should include both the crop and the yield", for past years
/// too. A correction carries «Добив»; and the РЕКОЛТИ «+»'s «Добив»
/// (`forYield`) opens this form on the year: a year that has its crop row
/// edits it, one that hasn't makes one, with its crop. Typed as kg/дка OR
/// as the parcel's total in tonnes, the other worked out from its area
/// (owner: "Either one"); stored as kg/дка, so a re-measured parcel keeps
/// its rate.
///
/// ── Prepared by the assistant (#907) ──
///
/// `starting` fills it in from the chat. With a yield it opens as «Добив»
/// does, on the year's own row; and only on a row of the crop that was said,
/// because «ечемик, 520 кг» must not turn the year's wheat into barley. The
/// dates and the note have no place in the form from the «+», and are shown
/// here when they were said: nothing goes out that wasn't seen.
struct NewCropSeasonSheet: View {
    let parcelID: String
    /// The season being corrected; nil for a new one.
    var editing: CropSeason? = nil
    /// The РЕКОЛТИ «+»'s «Добив»: the year's own row, with its yield.
    var forYield = false
    /// The parcel's seasons, for `forYield` to find the year's row.
    var seasons: [CropSeason] = []
    /// The parcel's area in HECTARES, for a total typed in tonnes.
    var areaHa: Double? = nil
    /// What the assistant prepared; nil for the «+» and for a correction.
    var starting: Starting? = nil
    /// After the write: the history reads itself again.
    let onSaved: () -> Void

    @State private var year = NewCropSeasonSheet.thisYear
    @State private var crop: String?
    @State private var perDcaText = ""
    @State private var totalText = ""
    @State private var sown = false
    @State private var sownOn = Date()
    @State private var harvested = false
    @State private var harvestedOn = Date()
    @State private var note = ""
    @State private var started = false
    @State private var saving = false
    @State private var failure: String?
    @FocusState private var focus: YieldField?
    @Environment(\.dismiss) private var dismiss

    private enum YieldField { case perDca, total }

    struct Starting: Equatable {
        var year: Int?
        var crop: String?
        var yieldKgPerDca: Decimal?
        var sownOn: Date?
        var harvestedOn: Date?
        var notes = ""
        var parcelName: String?
    }

    private static var maxNote: Int { 2000 }

    /// The harvest year now. The server bounds it by its UTC year, which
    /// differs from the phone's only in the hours around New Year, and only
    /// at the ends of a range that runs two years ahead.
    nonisolated static var thisYear: Int { Calendar(identifier: .gregorian).component(.year, from: .now) }

    /// Newest first: the server's two ahead, down to its 1900.
    nonisolated static var years: [Int] { Array((1900...(thisYear + 2)).reversed()) }

    /// The server's bound for a rate, kg per decare (`YIELD_OUT_OF_RANGE`).
    nonisolated static let maxYield: Decimal = 100_000

    /// The row this form writes to: the one being corrected, or for
    /// «Добив» the chosen year's own; nil makes a new one.
    private var target: CropSeason? {
        editing ?? (forYield ? Self.row(in: seasons, year: year, crop: starting?.crop) : nil)
    }

    /// The year's row «Добив» writes to: its first, or, when a crop was
    /// said, the one of that crop. None means a row of its own.
    nonisolated static func row(in seasons: [CropSeason], year: Int, crop: String?) -> CropSeason? {
        seasons.first { $0.year == year && (crop == nil || $0.cropType == crop) }
    }

    /// A crop to offer that the catalogue lacks: the row's own, or the word
    /// that was said to the assistant.
    private var ownCrop: String? {
        [target?.cropType, starting?.crop].compactMap { $0 }.first { word in
            !CommodityName.cropCatalogue.contains { $0.values.contains(word) }
        }
    }

    private var showsYield: Bool { editing != nil || forYield }

    /// The rate typed, or worked out from the total; nil for nothing typed.
    private var yieldValue: Decimal? { OverheadSheet.amount(perDcaText) }

    /// Why «Запази» can't be pressed, in words; nil when it can.
    private var problem: String? {
        if crop == nil { return "Изберете култура." }
        if !perDcaText.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let value = yieldValue, value >= 0, value <= Self.maxYield else {
                return "Добивът трябва да е число между 0 и 100 000 кг/дка."
            }
        }
        if forYield && editing == nil && yieldValue == nil { return "Въведете добива." }
        return nil
    }

    var body: some View {
        NavigationStack {
            PageForm {
                if let name = starting?.parcelName { PreparedPlace(name: name) }
                Section {
                    Picker(ParcelHistoryCopy.fieldYear, selection: $year) {
                        ForEach(Self.years, id: \.self) { year in
                            Text(verbatim: String(year)).tag(year)
                        }
                    }
                    .pickerStyle(.wheel)
                } header: {
                    SectionHeader(ParcelHistoryCopy.fieldYear)
                } footer: {
                    SectionFooter { Text(ParcelHistoryCopy.fieldYearHint) }
                }
                if showsYield { yieldSection }
                if let starting { said(starting) }
                // A crop recorded outside the catalogue (free text, from the
                // web or an import) stays choosable when it is corrected.
                if let stored = ownCrop {
                    Section {
                        ChoiceRow(title: CommodityName.freeText(stored) ?? stored, chosen: crop == stored) {
                            crop = stored
                        }
                    } header: {
                        SectionHeader(target?.cropType == stored ? "Записана" : "Казана")
                    }
                }
                ForEach(CommodityName.cropCatalogue, id: \.season) { group in
                    Section {
                        ForEach(group.values, id: \.self) { value in
                            ChoiceRow(title: CommodityName.freeText(value) ?? value, chosen: crop == value) {
                                crop = value
                            }
                        }
                    } header: {
                        SectionHeader(group.season)
                    }
                }
                if let failure {
                    Section {
                        Text(failure).foregroundStyle(Palette.error)
                    }
                }
            }
            .inlineTitle(editing != nil ? ParcelHistoryCopy.cropsEdit
                         : forYield ? ParcelHistoryCopy.yieldAdd : ParcelHistoryCopy.cropsAdd)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отказ") { dismiss() }
                        .disabled(saving)
                        .accessibilityInputLabels(A11y.Spoken.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Запази") { Task { await save() } }
                        .disabled(problem != nil || saving)
                        .accessibilityHint(problem ?? "")
                        .accessibilityInputLabels(A11y.Spoken.save)
                }
            }
            .interactiveDismissDisabled(saving || (editing == nil && crop != nil))
            .onAppear {
                guard !started else { return }
                started = true
                if let editing { year = editing.year }
                if let said = starting?.year, Self.years.contains(said) { year = said }
                load(target)
                if let starting { fill(starting) }
            }
            // «Добив»: another year is another row, its crop and yield.
            .onChange(of: year) {
                guard forYield && editing == nil else { return }
                load(target)
                // Also called for the year `onAppear` set above, after it has
                // filled the rest: what the person said must survive that.
                if let starting, year == starting.year { fillCropAndYield(starting) }
            }
        }
    }

    /// «Добив»: kg/дка, and the parcel's total in tonnes when its area is
    /// known. Either is typed; the other follows.
    private var yieldSection: some View {
        Section {
            FieldRow("кг/дка", spoken: "Добив, килограма на декар") {
                TextField("кг/дка", text: $perDcaText, prompt: .fieldPrompt("0"))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .focused($focus, equals: .perDca)
            }
            if let decares = decares {
                FieldRow("Общо, т", spoken: "Добив от целия парцел, тона") {
                    TextField("Общо, т", text: $totalText, prompt: .fieldPrompt("0"))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .focused($focus, equals: .total)
                }
                .onChange(of: totalText) {
                    guard focus == .total else { return }
                    perDcaText = OverheadSheet.amount(totalText).map { Self.text($0 * 1000 / decares) } ?? ""
                }
            }
        } header: {
            InfoHeader("Добив", explains: yieldHint)
        } footer: {
            SectionFooter {
                // What this replaces stays in sight; how to fill it in does not.
                let before = Self.recorded(target, against: starting)
                if !before.isEmpty { Text(before) }
            }
        }
        .onChange(of: perDcaText) {
            guard focus != .total, let decares else { return }
            totalText = yieldValue.map { Self.text($0 * decares / 1000) } ?? ""
        }
    }

    private var yieldHint: String {
        guard let decares else { return "Килограма на декар." }
        return "Въведете килограма на декар или общо за парцела (\(Self.text(decares)) дка); другото се изчислява."
    }

    /// The dates and the note that were said, to check or take out.
    @ViewBuilder
    private func said(_ starting: Starting) -> some View {
        if starting.sownOn != nil || starting.harvestedOn != nil {
            Section {
                if starting.sownOn != nil {
                    Toggle("Дата на сеитба", isOn: $sown)
                    if sown {
                        DatePicker("Засята на", selection: $sownOn, displayedComponents: .date)
                            .tint(Palette.DatePill.tint)
                    }
                }
                if starting.harvestedOn != nil {
                    Toggle("Дата на жътва", isOn: $harvested)
                    if harvested {
                        DatePicker("Прибрана на", selection: $harvestedOn, displayedComponents: .date)
                            .tint(Palette.DatePill.tint)
                    }
                }
            } header: {
                SectionHeader("Кога")
            }
        }
        if !starting.notes.isEmpty {
            Section {
                TextField("Бележка", text: $note, prompt: .fieldPrompt("Бележка (по избор)"), axis: .vertical)
                    .lineLimit(1...6)
                    .onChange(of: note) { _, now in
                        if now.count > Self.maxNote { note = String(now.prefix(Self.maxNote)) }
                    }
            } header: {
                SectionHeader("Бележка")
            }
        }
    }

    /// Over what the year's row holds: what was said, and only that.
    private func fill(_ starting: Starting) {
        fillCropAndYield(starting)
        if let day = starting.sownOn { (sown, sownOn) = (true, day) }
        if let day = starting.harvestedOn { (harvested, harvestedOn) = (true, day) }
        note = starting.notes
    }

    private func fillCropAndYield(_ starting: Starting) {
        if let said = starting.crop { crop = said }
        if let said = starting.yieldKgPerDca {
            perDcaText = Self.text(said)
            if let decares { totalText = Self.text(said * decares / 1000) }
        }
    }

    /// The yield already recorded for that year, said before it is replaced.
    nonisolated static func recorded(_ row: CropSeason?, against starting: Starting?) -> String {
        guard let starting, let stored = row?.yieldKgPerDca?.value, stored != starting.yieldKgPerDca else { return "" }
        return "Досега е записан добив \(text(stored)) кг/дка. "
    }

    private var noteToSend: String? {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// The parcel's area in decares (1 ha = 10 дка), when known.
    private var decares: Decimal? {
        guard let areaHa, areaHa > 0 else { return nil }
        return Decimal(areaHa) * 10
    }

    /// Up to two places, the comma, no grouping: as a farmer types it.
    nonisolated private static func text(_ value: Decimal) -> String {
        var exact = value, rounded = Decimal()
        NSDecimalRound(&rounded, &exact, 2, .plain)
        return OverheadSheet.fieldText(rounded)
    }

    /// The form as `season` has it, or the year's blank when there is none.
    private func load(_ season: CropSeason?) {
        crop = season?.cropType ?? (forYield ? crop : nil)
        perDcaText = season?.yieldKgPerDca.map { Self.text($0.value) } ?? ""
        if let decares, let value = yieldValue { totalText = Self.text(value * decares / 1000) } else { totalText = "" }
    }

    private func save() async {
        guard let crop, problem == nil, !saving else { return }
        saving = true
        failure = nil
        defer { saving = false }
        do {
            if let target {
                var change = CropSeasonChange(from: target, year: year, crop: crop,
                                              yield: yieldValue, keepsYield: !showsYield)
                if sown { change.sownAt = BgDate.midday(sownOn) }
                if harvested { change.harvestedAt = BgDate.midday(harvestedOn) }
                change.notes = noteToSend
                // Nothing changed: nothing sent (the server refuses an empty
                // correction, and would audit one that happened).
                guard !change.isEmpty else { return dismiss() }
                try await ParcelHistoryAPI.updateCropSeason(parcelID: parcelID, seasonID: target.id, change)
            } else {
                _ = try await ParcelHistoryAPI.createCropSeason(
                    parcelID: parcelID,
                    NewCropSeason(year: year, cropType: crop,
                                  sownAt: sown ? BgDate.midday(sownOn) : nil,
                                  harvestedAt: harvested ? BgDate.midday(harvestedOn) : nil,
                                  notes: noteToSend,
                                  yieldKgPerDca: showsYield ? yieldValue : nil))
            }
            onSaved()
            dismiss()
        } catch {
            failure = UserMessage.text(for: error) + " " + ParcelHistoryCopy.unsureNote
        }
    }
}
