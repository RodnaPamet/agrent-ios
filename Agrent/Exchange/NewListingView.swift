import SwiftUI

/// Post an offer to the board.
///
/// ── NEVER RETRIED, and this is the strictest write in the app ──
///
/// The route honours no idempotency and there is no natural key, so a
/// replay puts a SECOND OFFER on a board every tenant in the platform can
/// see, under this farm's name. Withdrawing it is a public act.
///
/// That is the cost form's problem with an audience: a duplicated cost is
/// wrong on one farm's books, a duplicated offer is wrong in front of
/// everyone else's. So the button disables on press and does not return
/// while the request is in flight, a TIMEOUT is reported as UNKNOWN rather
/// than as failure, and nothing here offers "try again".
///
/// ── NOT FIRED ──
///
/// Built, wired, and never sent. Publishing to other tenants is the
/// owner's act, the same standing decision as `createListing`.
///
/// ── The same form edits your own listing (#478) ──
///
/// The pencil on your listing opens it with the listing's stored values
/// (`ExchangeListingEdit`), every field editable (owner, 2026-10-31), and
/// «Запази» replaces them all (`ExchangeAPI.updateListing`). A save is
/// safer to repeat than a post: the server refuses a second one as
/// `LISTING_MODIFIED`, so a lost answer says "may have saved" and nothing
/// worse. An expired listing given a later date, or none, is active again.
struct NewListingView: View {
    let onPosted: () -> Void
    private let editing: Editing?

    /// Your own listing, and what to do with the server's answer.
    struct Editing {
        let listingID: String
        let edit: ExchangeListingEdit
        /// The listing is EXPIRED: a later date, or none, reactivates it.
        let isExpired: Bool
        let onSaved: (OwnExchangeListing) -> Void
    }

    @Environment(\.dismiss) private var dismiss

    @State private var side: ExchangeSide = .sell
    @State private var kind: ExchangeKind = .culture
    @State private var commodity = "wheat"
    @State private var quantityText = ""
    @State private var priceText = ""
    @State private var regionCode = ""
    @State private var descriptionText = ""
    @State private var sellerDisplayName = ""
    @State private var sellerContact = ""
    @State private var hasExpiry = false
    @State private var publishAsFarm = false
    @State private var flags = FeatureFlags.shared
    @State private var expiresAt = Date().addingTimeInterval(60 * 60 * 24 * 30)

    @State private var sending = false
    @State private var failure: Failure?
    @State private var createKey = CreateKey<CreateExchangeListing>()

    /// What the form opens with when somebody said it first (#907). A value
    /// that was not said keeps the form's own.
    struct Starting: Equatable {
        var side: ExchangeSide?
        var kind: ExchangeKind?
        var commodity: String?
        var quantityTonnes: Decimal?
        var pricePerTonne: Decimal?
        var regionCode: String?
        var details: String?
        var expiresOn: Date?
    }

    private let starting: Starting?
    /// What the assistant changed in a saved listing, over its fields.
    private let proposed: ProposedLines

    init(starting: Starting? = nil, onPosted: @escaping () -> Void) {
        self.onPosted = onPosted
        self.editing = nil
        self.starting = starting
        proposed = ProposedLines()
        guard let starting else { return }
        if let side = starting.side { _side = State(initialValue: side) }
        if let kind = starting.kind { _kind = State(initialValue: kind) }
        if let commodity = starting.commodity { _commodity = State(initialValue: commodity) }
        _quantityText = State(initialValue: starting.quantityTonnes.map(Self.fieldText) ?? "")
        _priceText = State(initialValue: starting.pricePerTonne.map(Self.fieldText) ?? "")
        _regionCode = State(initialValue: starting.regionCode ?? "")
        _descriptionText = State(initialValue: starting.details ?? "")
        _hasExpiry = State(initialValue: starting.expiresOn != nil)
        if let day = starting.expiresOn { _expiresAt = State(initialValue: day) }
    }

    init(editing: Editing, proposed changes: [AssistantProposal.FieldChange] = []) {
        starting = nil
        let filled = Self.filled(editing.edit, with: changes)
        proposed = filled.lines
        self.onPosted = {}
        self.editing = editing
        let edit = editing.edit
        _side = State(initialValue: edit.side)
        _kind = State(initialValue: edit.kind)
        _commodity = State(initialValue: edit.commodity)
        _quantityText = State(initialValue: Self.fieldText(filled.quantity))
        _priceText = State(initialValue: filled.price.map(Self.fieldText) ?? "")
        _regionCode = State(initialValue: edit.regionCode)
        _descriptionText = State(initialValue: filled.details)
        _sellerDisplayName = State(initialValue: edit.sellerDisplayName ?? "")
        _sellerContact = State(initialValue: edit.sellerContact ?? "")
        _publishAsFarm = State(initialValue: edit.publishAsFarm ?? false)
        let stored = BgDate.parseInstantOrDay(edit.expiresAt)
        _hasExpiry = State(initialValue: stored != nil)
        if let stored { _expiresAt = State(initialValue: stored) }
    }

    /// The stored values with the assistant's changes over them, and a line for
    /// each. One somebody has changed since stays as it is, and is said.
    static func filled(_ edit: ExchangeListingEdit, with changes: [AssistantProposal.FieldChange])
        -> (quantity: Decimal, price: Decimal?, details: String, lines: ProposedLines) {
        var quantity = edit.quantityTonnes.value
        var price = edit.pricePerTonne?.value
        var details = edit.description ?? ""
        var lines = ProposedLines()
        for change in changes {
            switch change.field {
            case "quantityTonnes":
                guard let to = change.to?.number,
                      lines.takes(change, over: .number(quantity), as: "Количеството") else { continue }
                lines.add(change.field, "Количество: \(fieldText(quantity)) т → \(fieldText(to)) т")
                quantity = to
            case "pricePerTonne":
                guard let to = change.to,
                      lines.takes(change, over: price.map { .number($0) } ?? .empty, as: "Цената") else { continue }
                let words = { (value: Decimal?) in value.map { "\(fieldText($0)) €/т" } ?? "по договаряне" }
                lines.add(change.field, "Цена: \(words(price)) → \(words(to.number))")
                price = to.number
            case "description":
                guard let to = change.to?.text,
                      lines.takes(change, over: .text(details), as: "Описанието") else { continue }
                lines.add(change.field, "Ново описание")
                details = to
            default:
                lines.warn(change.field, "Има и промяна, която тази форма няма. Проверете отговора.")
            }
        }
        return (quantity, price, details, lines)
    }

    /// A stored decimal as the field shows it: the comma a Bulgarian
    /// keyboard types, no grouping, so `decimal(_:)` reads it straight back.
    nonisolated static func fieldText(_ value: Decimal) -> String {
        NSDecimalNumber(decimal: value).description(withLocale: WireDecimal.wireLocale)
            .replacingOccurrences(of: ".", with: ",")
    }

    /// The ten, and an edited or prepared listing's own crop when it is none of them:
    /// a listing posted before the picker, or from the web, keeps its crop
    /// rather than having the picker show the first of the ten.
    private var commodityOptions: [String] {
        guard let own = editing?.edit.commodity ?? starting?.commodity, !Self.canonicalCommodities.contains(own) else {
            return Self.canonicalCommodities
        }
        return Self.canonicalCommodities + [own]
    }

    /// The 28 oblasts by their names, and a stored listing's own code when it is
    /// none of them, so opening the form does not change it (#957).
    static func regionCodes(with own: String) -> [String] {
        let known = BulgarianRegion.names.sorted {
            $0.value.compare($1.value, locale: BgDate.locale) == .orderedAscending
        }.map(\.key)
        return own.isEmpty || known.contains(own) ? known : known + [own]
    }

    static func regionName(_ code: String) -> String { BulgarianRegion.name(code: code) ?? code }

    /// An edited listing's stored expiry, while the form still holds its
    /// day: the server's own instant, to go back as it came. Re-deriving it
    /// from the picked DAY would move it to midnight, which on the listing's
    /// last day is already in the past.
    private var keptExpiry: String? {
        guard hasExpiry, let raw = editing?.edit.expiresAt, let stored = BgDate.parseInstantOrDay(raw),
              BgDate.isoDay(stored) == BgDate.isoDay(expiresAt) else { return nil }
        return raw
    }

    /// The expiry as it goes out.
    private var expiresAtWire: String? {
        guard hasExpiry else { return nil }
        return keptExpiry ?? "\(BgDate.isoDay(expiresAt))T00:00:00.000Z"
    }

    /// A future expiry is a server rule, mirrored — for a CHANGED one only
    /// (agri-saas #2543): an untouched expiry is accepted whatever the clock
    /// says, so a price changed on a listing's last day is not refused over
    /// a date nobody moved.
    private var expiryInThePast: Bool {
        hasExpiry && keptExpiry == nil && expiresAt <= Date()
    }

    private enum Failure: Equatable {
        case refused(String)
        case unknown(String)
    }

    /// Both accept a comma or a full stop. A Bulgarian keyboard produces
    /// "12,5" and the wire wants 12.5; this device also reports en_BG, so
    /// neither separator can be assumed.
    private func decimal(_ text: String) -> Decimal? {
        WireDecimal.typed(text)
    }

    private var draft: CreateExchangeListing? {
        guard let quantity = decimal(quantityText) else { return nil }
        return CreateExchangeListing(
            side: side.rawValue,
            kind: kind.rawValue,
            commodity: commodity,
            quantityTonnes: quantity,
            pricePerTonne: decimal(priceText),
            regionCode: regionCode.trimmingCharacters(in: .whitespaces),
            description: descriptionText.isEmpty ? nil : descriptionText,
            sellerDisplayName: sellerDisplayName.isEmpty ? nil : sellerDisplayName,
            sellerContact: sellerContact.isEmpty ? nil : sellerContact,
            // A FULL ISO INSTANT, which is what the route actually wants.
            //
            // This has been through three shapes. It began as
            // `.formatted(.iso8601.year().month().day()…)`, which defaults to
            // `.gmt` — so an expiry picked as 25.09 went out as `2026-09-24Z`,
            // the wrong DAY, because Bulgaria is UTC+3 and a `DatePicker` in
            // `.date` mode keeps the time of day it opened with.
            //
            // I fixed the day and kept the `…Z` shape, on the grounds that
            // `POST /exchange/listings` had no documented request schema and it
            // had been accepting that form. Answered 2026-09-26: the column is
            // a plain `DateTime` and the read side returns `format: date-time`,
            // and `2026-09-25Z` is NOT a valid ISO instant — it has no time
            // component. It parsed by luck of the parser rather than by
            // contract, which is exactly the kind of thing that works until a
            // library is upgraded.
            //
            // So: the instant. `BgDate.isoDay` still decides WHICH DAY, in the
            // device's zone, because that is the part a seller picked.
            expiresAt: expiresAtWire,
            publishAsFarm: flags.isOn(FarmBrandAPI.flag) && publishAsFarm ? true : nil
        )
    }

    private var canSend: Bool {
        guard !sending, let draft else { return false }
        // A future expiry is a server rule, mirrored: the schema refuses a
        // past one, and learning that after a request that cannot be
        // retried is the wrong order.
        if expiryInThePast { return false }
        return draft.problems.isEmpty
    }

    var body: some View {
        NavigationStack {
            PageForm {
                ProposedLinesSection(lines: proposed.all)
                Section {
                    // `MenuPicker` for all three: the system menu picker cuts
                    // a Bulgarian value short in the row (#160).
                    MenuPicker("Страна", selection: $side, value: side.label) {
                        ForEach(ExchangeSide.allCases.filter { $0 != .unknown }, id: \.self) {
                            Text($0.label).tag($0)
                        }
                    }
                    MenuPicker("Вид", selection: $kind, value: kind.label) {
                        ForEach(ExchangeKind.allCases.filter { $0 != .unknown }, id: \.self) {
                            Text($0.label).tag($0)
                        }
                    }
                    // A PICKER, not a text field. `commodity` transforms
                    // through `normalizeCommodity` server-side and a miss
                    // is a 400 quoting the whole canonical list — and the
                    // web's own modal maps the same array to its options,
                    // so driving both from one set is what makes them
                    // incapable of drifting. It also stops the phone
                    // posting a slug the board cannot filter on.
                    MenuPicker("Култура", selection: $commodity,
                               value: CommodityName.canonical(commodity) ?? commodity) {
                        ForEach(commodityOptions, id: \.self) { slug in
                            Text(CommodityName.canonical(slug) ?? slug).tag(slug)
                        }
                    }
                }

                Section(titled: "Количество и цена") {
                    FieldRow("Тонове") {
                        TextField("0", text: $quantityText, prompt: .fieldPrompt("0"))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    FieldRow("Цена / т") {
                        TextField("по избор", text: $priceText, prompt: .fieldPrompt("по избор"))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    // NO CURRENCY PICKER. `priceCurrency` is a
                    // `z.literal('EUR')` — the exchange is single-currency
                    // by design and used to accept BGN and USD before
                    // being deliberately narrowed. Offering a choice that
                    // does not exist would be a 400 dressed as a feature.
                    ValueRow("Валута") {
                        Text("EUR").foregroundStyle(Palette.secondaryText)
                    }
                }

                Section {
                    PagePicker("Област", english: "Region", selection: $regionCode,
                               value: regionCode.isEmpty ? "Изберете" : Self.regionName(regionCode),
                               choices: Self.regionCodes(with: regionCode).map {
                                   PickerChoice(value: $0, label: Self.regionName($0))
                               })
                }

                Section(titled: "Описание") {
                    TextEditor(text: $descriptionText).frame(minHeight: 90)
                }

                Section {
                    TextField("Име за показване", text: $sellerDisplayName, prompt: .fieldPrompt("Име за показване"))
                    TextField("Контакт", text: $sellerContact, prompt: .fieldPrompt("Контакт"))
                } header: {
                    SectionHeader("Продавач")
                } footer: {
                    SectionFooter {
                        // Said on the screen, because the server keeping it
                        // private does not stop an operator assuming it is
                        // public and declining to fill it in.
                        Text("Контактът НЕ се показва в обявата. Разкрива се само на купувач, чието запитване приемете.")
                    }
                }

                // P6.7, behind the flag every P6 surface is behind. Always
                // enabled, as on the web: whether the farm's page is public
                // takes an admin-only read, and a member who can post may not
                // have it. The server takes the choice either way and shows
                // it once the page is public, so the footer carries the
                // condition instead of the switch.
                if flags.isOn(FarmBrandAPI.flag) {
                    Section {
                        Toggle("Публикувай от името на стопанството", isOn: $publishAsFarm)
                            .accessibilityInputLabels(A11y.spokenNames(
                                "Публикувай от името на стопанството", "От името на стопанството", "Publish as farm"))
                    } footer: {
                        SectionFooter(Self.publishAsFarmNote)
                    }
                }

                Section {
                    Toggle("Срок на валидност", isOn: $hasExpiry)
                    if hasExpiry {
                        DatePicker("Валидна до", selection: $expiresAt,
                                   in: Date()..., displayedComponents: .date)
                            // The date while its calendar is open — see
                            // `Palette.DatePill` (#164).
                            .tint(Palette.DatePill.tint)
                    }
                } footer: {
                    // Owner, 2026-10-31: a later date reactivates an expired
                    // listing, and so does no date at all.
                    SectionFooter {
                        if editing?.isExpired == true {
                            Text(Self.reactivationNote)
                        }
                    }
                }

                if let problem = problemText { Section { Text(problem).font(.footnote).foregroundStyle(Palette.secondaryText) } }
                if let failure { Section { failureView(failure) } }
            }
            .inlineTitle(editing == nil ? "Нова обява" : Self.editTitle)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отказ") { dismiss() }
                        .disabled(sending)
                        .accessibilityInputLabels(A11y.Spoken.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if sending {
                        ProgressView()
                    } else {
                        if editing == nil {
                            Button("Публикувай") { Task { await post() } }
                                .disabled(!canSend)
                                .accessibilityInputLabels(A11y.Spoken.publish)
                        } else {
                            Button("Запази") { Task { await post() } }
                                .disabled(!canSend)
                                .accessibilityInputLabels(A11y.Spoken.save)
                        }
                    }
                }
            }
            .interactiveDismissDisabled(sending)
        }
    }

    static let editTitle = "Редактиране"

    static let reactivationNote =
        "Обявата е изтекла. С по-късна дата или без срок тя отново става активна."

    /// What a lost answer means for a save: it may have taken, and a second
    /// one changes nothing because the server refuses it.
    static let editUnknownNote = "Връзката прекъсна, преди сървърът да отговори. Промените може да са "
        + "записани. Отворете обявата отново, за да видите какво е в нея."

    /// The web's words (`exchange.publishAsFarmConsent`, agri-saas #1922).
    static let publishAsFarmNote = "Офертата се показва с публичното име на стопанството и с връзка към "
        + "страницата му. Прилага се само докато страницата на стопанството е публична — ако я оттеглите, "
        + "офертата отново става анонимна."

    @ViewBuilder
    private func failureView(_ failure: Failure) -> some View {
        switch failure {
        case .refused(let message):
            VStack(alignment: .leading, spacing: 6) {
                Text(message).foregroundStyle(Palette.error)
                Text(editing == nil ? "Обявата НЕ е публикувана." : "Промените НЕ са записани.")
                    .font(.footnote).foregroundStyle(Palette.secondaryText)
            }
        case .unknown(let message):
            // No retry button, deliberately. A second attempt after a lost
            // response is how one offer becomes two on a board every
            // tenant can see.
            VStack(alignment: .leading, spacing: 6) {
                Label("Неясен резултат", systemImage: "questionmark.circle")
                    .foregroundStyle(Palette.error)
                Text(message).font(.footnote).foregroundStyle(Palette.secondaryText)
                if editing != nil {
                    Text(Self.editUnknownNote)
                        .font(.footnote).foregroundStyle(Palette.secondaryText)
                } else {
                    Text("""
                        Връзката прекъсна, преди сървърът да отговори. Обявата може \
                        да е публикувана. Проверете „Моите обяви“, преди да я \
                        въведете отново — повторното публикуване създава втора обява, \
                        видима за всички стопанства.
                        """)
                        .font(.footnote).foregroundStyle(Palette.secondaryText)
                }
            }
        }
    }

    private var problemText: String? {
        guard !quantityText.isEmpty else { return nil }
        guard let draft else { return "Количеството не е разчетено." }
        if expiryInThePast { return "Срокът трябва да е в бъдещето." }
        switch draft.problems.first {
        case .quantityOutOfRange: return "Количеството трябва да е между 0 и 1 000 000 т."
        case .priceOutOfRange: return "Цената е извън допустимия диапазон."
        case .regionMissing: return "Регионът е задължителен."
        case .expiryInThePast: return "Срокът трябва да е в бъдещето."
        case nil: return nil
        }
    }

    private func post() async {
        guard let draft, !sending else { return }
        sending = true
        failure = nil
        defer { sending = false }
        do {
            if let editing {
                let saved = try await ExchangeAPI.updateListing(editing.listingID, UpdateExchangeListing(
                    fields: draft,
                    // Always said, and kept as stored for a person whose
                    // form does not show the switch.
                    publishAsFarm: publishAsFarm,
                    updatedAt: editing.edit.updatedAt
                ))
                editing.onSaved(saved)
            } else {
                _ = try await ExchangeAPI.createListing(draft, idempotencyKey: createKey.key(for: draft))
                createKey.succeeded()
                onPosted()
            }
            dismiss()
        } catch let error as URLError {
            failure = .unknown(UserMessage.text(for: error))
        } catch {
            createKey.failed(error)
            failure = .refused(UserMessage.text(for: error))
        }
    }

    /// The canonical ten, in the order a Bulgarian grain farm meets them.
    /// The input commodities (`diesel`, `urea`, …) are NOT here: they are
    /// in the same slug space and are not things a farm posts a tonnage of
    /// on this board.
    static let canonicalCommodities = [
        "wheat", "maize", "barley", "sunflower", "rapeseed",
        "oats", "rye", "soybean", "peas", "lentils",
    ]
}
