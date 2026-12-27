import SwiftUI

/// The insurance enquiry, as a form rather than a confirmation.
///
/// ── Why this replaced an alert ──
///
/// The ask used to be a one-tap confirmation over a figure the farmer never
/// saw and could not change. The area a field is INSURED for is not always
/// the area on record — a parcel can be part-sown, part-leased, or simply
/// wrong in the register — and the operator receiving the enquiry has to
/// quote against the right number. So the number is asked for.
///
/// ── The area travels in `message` ──
///
/// The server has no area column: `InsuranceLead` holds parcelId,
/// locationId, message, riskJson and status, so accepting one is a schema
/// change and a migration rather than a validation edit. The figure goes
/// into the free-text `message` that becomes the operator's email, next to
/// the registered area when the two differ — and the difference is the
/// signal, so a bare number in a new column would have lost it.
///
/// ── One submit, no revision ──
///
/// A lead is unique per (parcel, tenant) with no DELETE, no PATCH and no
/// withdraw, so a typed area cannot be corrected once sent. That is why
/// this is a form and not a confirmation: the figure is settled BEFORE the
/// single irreversible write, rather than after it.
struct InsuranceRequestForm: View {
    let parcels: [Parcel]
    let alreadyAsked: Set<String>
    /// The fetched products and tariffs, or nil when they have never been
    /// loaded on this device. Nil is not an error — it is "no preview", which
    /// is a complete state: a message-only ask still works.
    let catalogue: InsuranceCatalogue?

    /// The premium is handed back so the caller can compare it with the
    /// server's. It is what was ON SCREEN, which is the only figure worth
    /// comparing — see `FarmRiskStore.correctionNotice`.
    /// The last is the person's own question, when the form was opened with one.
    let onSubmit: (Parcel, Area?, CreateLead.Quote?, Int?, String?) -> Void

    static let title = "Запитване"
    static let questionTitle = "Въпрос към застрахователя"
    static let notSent = "Запитването не беше изпратено"

    /// What the form opens with when somebody said it first (#907).
    struct Starting: Equatable {
        var productKey: String?
        var covers: [String]?
        var question: String?
        var areaDca: Decimal?
        /// Euro.
        var sumInsured: Decimal?
        var instalments: Int?
    }

    private let sending: Bool
    /// The caller closes the form once the server has answered.
    private let closesItself: Bool
    private let hasQuestion: Bool
    private let starting: Starting
    /// The product the form opened on, to tell a choice from a default.
    @State private var openedOn: String?
    @State private var question: String

    @State private var selectedID: String?
    @State private var areaText: String = ""

    /// THE QUOTE IS OPTIONAL, and starts off.
    ///
    /// A message-only ask is what this form did before the calculator existed
    /// and is still a complete, useful enquiry — an operator reads the field,
    /// its size and what the satellite said, and quotes back. So the figures
    /// are something a farmer opts INTO rather than four more fields standing
    /// between them and asking a question.
    @State private var wantsQuote = false
    @State private var productKey: String?
    @State private var seasonKey: String?
    /// Besides hail, with everything they bring along.
    @State private var covers: [String]
    @State private var deductiblePct = 0
    @State private var aboutOpen = false
    @State private var page: InAppPage?
    @State private var sumInsuredText: String = ""
    /// The premium of an offer in hand, for the state aid alone. Never sent.
    @State private var offerText = ""
    @State private var instalments: Int = 1
    @Environment(\.dismiss) private var dismiss

    /// Opened from a row: that parcel, fixed. Opened from the action
    /// button: whichever parcels can still be asked about.
    init(parcels: [Parcel], alreadyAsked: Set<String>,
         preselected: Parcel? = nil,
         catalogue: InsuranceCatalogue? = nil,
         starting: Starting = Starting(), sending: Bool = false, closesItself: Bool = true,
         onSubmit: @escaping (Parcel, Area?, CreateLead.Quote?, Int?, String?) -> Void) {
        self.parcels = parcels
        self.alreadyAsked = alreadyAsked
        self.catalogue = catalogue
        self.onSubmit = onSubmit
        self.sending = sending
        self.closesItself = closesItself
        hasQuestion = starting.question != nil
        _question = State(initialValue: starting.question ?? "")
        self.starting = starting
        _wantsQuote = State(initialValue: starting.sumInsured != nil || starting.instalments != nil
            || (starting.productKey != nil && catalogue?.hasRules != true))
        _sumInsuredText = State(initialValue: starting.sumInsured.map(NewListingView.fieldText) ?? "")
        _instalments = State(initialValue: min(max(starting.instalments ?? 1, 1), 4))
        // PREFILL FROM WHATEVER IS SELECTED, not from `preselected`.
        //
        // Opened from the action button there is no preselection, so the
        // form fell back to the first askable parcel for the picker and
        // left the area blank beside it — a named field with an empty area
        // and its registered size printed directly underneath, which reads
        // as the app having lost the number.
        // Opens on a parcel with no lead when one exists, since a first
        // ask is the likelier intent — but any parcel can be chosen.
        let opening = preselected
            ?? parcels.first { !alreadyAsked.contains($0.id) }
            ?? parcels.first
        _selectedID = State(initialValue: opening?.id)
        let choice = catalogue?.opening(on: opening?.cropType, saidProduct: starting.productKey, saidCovers: starting.covers)
        _openedOn = State(initialValue: choice?.product)
        _productKey = State(initialValue: choice?.product)
        _seasonKey = State(initialValue: choice?.season)
        _covers = State(initialValue: choice?.covers ?? [])
        _areaText = State(initialValue: starting.areaDca.map(NewListingView.fieldText) ?? Self.areaText(for: opening))
    }

    /// EVERY parcel. `alreadyAsked` marks, it no longer filters.
    ///
    /// This excluded parcels with a lead, because the server refused a
    /// second ask with 409 and letting someone pick one, type an area and
    /// submit was the failure `GET /insurance/leads` existed to prevent.
    /// The constraint is gone (agri-saas f98e39d2) and that endpoint is
    /// informational now — it says what HAS been asked, not what MAY be.
    ///
    /// Filtering here would make the correction the change was made for
    /// unreachable from the phone.
    private var available: [Parcel] { parcels }

    private var selected: Parcel? {
        available.first { $0.id == selectedID }
    }

    /// HECTARES, converted from what was typed in decares.
    ///
    /// The field shows decares because that is what a Bulgarian farm works
    /// in; the wire is hectares and stays hectares. One conversion, here,
    /// at the edge.
    ///
    /// An UNTOUCHED field submits the parcel's exact recorded area rather
    /// than the round trip of its own prefill. `Num.text` shows at most two
    /// decimals, so a parcel of 32,4567 ха prefills as «324,57 дка» and
    /// parsing that back gives 32,457 ха — a silent 0,0007 ха edit by
    /// somebody who typed nothing. Sending the original is the only honest
    /// reading of "they left it alone".
    private var area: Area? {
        guard let typed = Area.parse(decares: areaText) else { return nil }
        if let selected, areaText == Self.areaText(for: selected) {
            return selected.areaHa.map(Area.init(hectares:))
        }
        return typed
    }

    /// Decares, as typed. The AREA parser, so «12,345» is twelve and a bit.
    private var areaDecares: Double? {
        InsurancePremium.areaDecares(areaText)
    }

    /// The MONEY parser, so «100 000» is one hundred thousand.
    private var sumInsuredCents: Int? {
        InsurancePremium.moneyCents(sumInsuredText)
    }

    private var product: InsuranceCatalogue.Product? {
        productKey.flatMap { catalogue?.product(key: $0) }
    }

    /// THE PREVIEW IS REFUSED RATHER THAN SHOWN STALE, in two cases.
    ///
    /// No catalogue: nothing has ever been fetched on this device, so there is
    /// no tariff to price with. Cached counts as fetched — calculating offline
    /// is fine, and only SENDING needs a connection.
    ///
    /// A NEWER ENGINE: the server's `engineVersion` has moved past the one
    /// `InsurancePremium`'s arithmetic was written for, so what this app
    /// computes is no longer what gets stored and emailed. The server session's
    /// own words: "that is the signal to stop previewing or to update."
    ///
    /// A visible refusal beats a silent wrong number — the same reasoning that
    /// shows the server's figure over ours on disagreement. Without this, a
    /// phone left on an old build previews confidently and wrongly forever.
    private var previewRefusal: String? {
        guard let catalogue else {
            return "Изчислението не е налично офлайн, преди да е заредено веднъж. "
                 + "Може да изпратите запитване без изчисление."
        }
        guard catalogue.matchesLocalArithmetic else {
            return "Изчислението в приложението вече не съвпада с това на "
                 + "сървъра. Изпратете запитване без изчисление. "
                 + "Офертата дава застрахователят."
        }
        return nil
    }

    private var estimate: InsurancePremium.Quote? {
        guard wantsQuote, previewRefusal == nil,
              let product, let sumInsuredCents
        else { return nil }
        return InsurancePremium.quote(sumInsuredCents: sumInsuredCents,
                                      tariffBp: product.tariffBp,
                                      instalments: instalments)
    }

    /// Which field could not be read. Named, because "invalid" in front of two
    /// number fields tells a farmer to check both.
    private var unreadableInputNote: String {
        if areaDecares == nil, !areaText.isEmpty {
            return "Площта не се разчита. Използвайте «12,5» за дванадесет и половина декара."
        }
        if sumInsuredCents == nil, !sumInsuredText.isEmpty {
            return "Сумата не се разчита. Използвайте «100 000» или «100,50»."
        }
        return "Въведете площ и застрахователна сума, за да видите прогнозата."
    }

    /// What crosses the wire, or nil for a message-only ask.
    ///
    /// `areaScope` is sent as `custom` only when the farmer changed the area
    /// away from the register — otherwise the scope IS the parcel and the
    /// server's default says so. `crop-at-location` is not produced here: it
    /// requires `coveredParcelCount` and a crop-wide selection this form has no
    /// concept of, and sending the scope without the count is a 400.
    private var wireQuote: CreateLead.Quote? {
        guard wantsQuote, let product, let sumInsuredCents,
              let areaDecares, areaDecares > 0
        else { return nil }

        let recorded = selected?.areaHa.map(Area.init(hectares:))
        let edited = recorded.map { area?.differs(from: $0) == true } ?? false

        return CreateLead.Quote(
            productKey: product.key,
            areaDca: areaDecares,
            sumInsuredCents: sumInsuredCents,
            instalments: instalments,
            areaScope: edited ? CreateLead.Quote.scopeCustom : nil,
            season: season?.key,
            covers: season.map { _ in covers },
            deductiblePct: season.map { _ in deductiblePct }
        )
    }

    private var season: InsuranceCatalogue.Season? {
        product?.seasons?.first { $0.key == seasonKey }
    }

    /// Another crop or sowing keeps the risks it has too, and drops the rest.
    private func choose(_ key: String?, season said: String? = nil) {
        guard let catalogue, catalogue.hasRules else { return }
        let product = key.flatMap { catalogue.product(key: $0) }
        // The parcel's own words say when ITS crop is sown, no other's.
        let words = catalogue.crop(for: selected?.cropType)?.key == key ? selected?.cropType : nil
        let season = product?.seasons?.first { $0.key == said }
            ?? InsuranceCatalogue.season(of: product, cropType: words)
        seasonKey = season?.key
        covers = season?.withIncluded(covers) ?? []
    }

    /// Another parcel brings its own crop. One the insurer's list does not name
    /// takes away only the crop the LAST parcel brought, never one picked here.
    private func followParcel(from before: Parcel?) {
        guard let catalogue, catalogue.hasRules else { return }
        if let crop = catalogue.crop(for: selected?.cropType) {
            productKey = crop.key
            choose(crop.key)
        } else if productKey == catalogue.crop(for: before?.cropType)?.key {
            productKey = nil
            choose(nil)
        }
    }

    /// What was asked for and this crop cannot have, by name.
    private func refused(by season: InsuranceCatalogue.Season, in catalogue: InsuranceCatalogue) -> [String] {
        InsuranceCatalogue.risks(product: starting.productKey, covers: starting.covers)
            .filter { key in !season.covers.contains { $0.key == key } }
            .compactMap { key in catalogue.covers?.first { $0.key == key }?.name }
    }

    /// What was chosen, in words, for an enquiry with no calculation: the
    /// server takes the choice only inside one, and the insurer needs it.
    private var choiceInWords: String? {
        guard wireQuote == nil, let catalogue, catalogue.hasRules else { return nil }
        guard let product, let season else {
            // A draft from before the crops: «срещу градушка» with no crop yet.
            return starting.productKey.flatMap { catalogue.product(key: $0) }
                .flatMap { $0.isCrop ? nil : "За застраховане срещу: \($0.name)." }
        }
        return Self.choice(product: product, season: season, covers: covers, deductiblePct: deductiblePct, in: catalogue)
    }

    static func choice(product: InsuranceCatalogue.Product, season: InsuranceCatalogue.Season, covers: [String],
                       deductiblePct: Int, in catalogue: InsuranceCatalogue) -> String {
        let risks = ([catalogue.always] + covers.map { key in catalogue.covers?.first { $0.key == key } })
            .compactMap { $0?.name }
        var parts = ["За застраховане: \(product.name)."]
        if (product.seasons ?? []).count > 1 { parts.append("Сеитба: \(season.name).") }
        parts.append("Рискове: \(risks.joined(separator: "; ")).")
        if let own = catalogue.deductibles?.first(where: { $0.pct == deductiblePct }) {
            parts.append("Самоучастие: \(own.pct)%.")
        }
        return parts.joined(separator: " ")
    }

    /// WHY SEND CAN BE BLOCKED, or nil when it cannot.
    ///
    /// Only blocks on something the farmer can fix. It deliberately does NOT
    /// block on being offline: this app has no reachability monitor, and one
    /// reporting "connected" says nothing about the server being reachable —
    /// so a disabled button would be wrong in both directions. Sending fails
    /// with «Запитването не беше изпратено» instead, which is honest, and
    /// nothing is ever queued: this POST does not go through the outbox.
    private var sendBlockedReason: String? {
        guard selected != nil else { return "Изберете парцел." }
        guard wantsQuote else { return nil }
        // A REFUSED PREVIEW DOES NOT BLOCK SENDING. The quote simply is not
        // attached, and the ask goes as a message — which is a complete
        // enquiry and what this form did before the calculator existed.
        if previewRefusal != nil { return nil }
        if product == nil { return catalogue?.hasRules == true ? "Изберете култура." : "Изберете покритие." }
        if sumInsuredText.isEmpty { return "Въведете застрахователна сума." }
        return wireQuote == nil ? unreadableInputNote : nil
    }

    var body: some View {
        NavigationStack {
            PageForm {
                if available.isEmpty {
                    RefusalNote(
                        text: "Този блок няма парцели.",
                        icon: "map")
                } else {
                    Section {
                        if available.count == 1, let only = available.first {
                            parcelLine(only)
                        } else {
                            // A pushed page, not a menu: parcel names are
                            // long and a location can hold many of them.
                            // `PagePicker`, not `.navigationLink`, whose page
                            // the system drew on its grouped grey (#164).
                            PagePicker("Парцел", english: "Parcel", selection: $selectedID,
                                       value: selected.map(parcelChoiceLabel) ?? "Изберете",
                                       choices: available.map {
                                           PickerChoice(value: Optional($0.id), label: parcelChoiceLabel($0))
                                       })
                            .onChange(of: selectedID) { before, _ in
                                areaText = Self.areaText(for: selected)
                                followParcel(from: available.first { $0.id == before })
                            }
                        }
                    }

                    if let catalogue, catalogue.hasRules { choiceSections(catalogue) }

                    Section {
                        HStack {
                            TextField("0", text: $areaText, prompt: .fieldPrompt("0"))
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                            Text("дка").foregroundStyle(Palette.secondaryText)
                        }
                        .accessibilityLabel("Площ за застраховане в декари")
                    } header: {
                        SectionHeader("Площ за застраховане")
                    } footer: {
                        SectionFooter {
                            if let recorded = selected?.areaHa.map(Area.init(hectares:)),
                               let area, area.differs(from: recorded) {
                                // Said out loud rather than silently corrected.
                                // A deliberate difference is the reason this
                                // field exists; a typo looks identical, and only
                                // the farmer can tell them apart.
                                Text("По регистър: \(recorded.text).")
                                    .foregroundStyle(Palette.warning)
                            } else if let recorded = selected?.areaHa {
                                Text("По регистър: \(Area(hectares: recorded).text).")
                            }
                        }
                    }

                    if hasQuestion {
                        Section(titled: Self.questionTitle) {
                            TextField(Self.questionTitle, text: $question, prompt: .fieldPrompt(Self.questionTitle),
                                      axis: .vertical)
                                .lineLimit(2...8)
                        }
                    }

                    Section {
                        Toggle("Изчисли премия", isOn: $wantsQuote)
                    } footer: {
                        FoldedNote("Може да изпратите запитване и без изчисление — "
                                   + "тогава оферта дава застрахователят.")
                    }

                    if wantsQuote, let refusal = previewRefusal {
                        Section {
                            Label(refusal, systemImage: "exclamationmark.triangle")
                                .font(.footnote)
                                .foregroundStyle(Palette.warning)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else if wantsQuote, let catalogue {
                        Section {
                            // A pushed page: the insurer's catalogue, which
                            // is fetched and has no fixed length, in two
                            // titled runs. `PagePicker` rather than
                            // `.navigationLink` for the reason «Парцел» is.
                            // Only for an answer cached before the insurer's
                            // rules came: with them the crop is chosen above.
                            if !catalogue.hasRules {
                                PagePicker("Покритие", english: "Coverage", selection: $productKey,
                                           value: product?.name ?? "Изберете",
                                           sections: [
                                               PickerChoiceSection(title: "Култури",
                                                                   choices: coverage(catalogue.products.filter(\.isCrop))),
                                               PickerChoiceSection(title: "Рискове",
                                                                   choices: coverage(catalogue.products.filter { !$0.isCrop })),
                                           ])
                            }

                            // Titled on the row, as every other field is: a
                            // lone «0 €» said what to type but not what it is
                            // (owner, 2026-10-26).
                            FieldRow("Застрахователна сума", spoken: "Застрахователна сума в евро") {
                                HStack {
                                    TextField("0", text: $sumInsuredText, prompt: .fieldPrompt("0"))
                                        .keyboardType(.decimalPad)
                                        .multilineTextAlignment(.trailing)
                                    // The tenant's own symbol, so the app does not
                                    // guess at a currency it was never told.
                                    Text(catalogue.currencySymbol)
                                        .foregroundStyle(Palette.secondaryText)
                                }
                            }

                            // A segmented picker shows no title of its own, so
                            // «Вноски» is written above the four (owner,
                            // 2026-10-26). VoiceOver hears it from the picker,
                            // which is named «Брой вноски», so the line itself
                            // is not read twice.
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Вноски")
                                    .accessibilityHidden(true)
                                Picker("Вноски", selection: $instalments) {
                                    ForEach(1...4, id: \.self) { Text("\($0)").tag($0) }
                                }
                                .pickerStyle(.segmented)
                                .accessibilityLabel("Брой вноски")
                            }
                        } header: {
                            SectionHeader("Изчисление")
                        } footer: {
                            SectionFooter {
                                // «100 000» is one hundred thousand and «12,345»
                                // decares is twelve and a bit: the two fields read
                                // the same characters differently, which is the
                                // server's rule and has to be said rather than
                                // discovered. The area field is above and already
                                // labelled in decares.
                                Text("Въведете стойността на реколтата, която очаквате. При "
                                     + "по-ниска сума обезщетението намалява. «100 000» е сто хиляди, "
                                     + "«100,50» е сто евро и петдесет цента.")
                            }
                        }

                        if let estimate {
                            Section {
                                ValueRow("Прогнозна премия") {
                                    Text(InsurancePremium.eur(estimate.premiumCents))
                                        .fontWeight(.semibold)
                                }
                                if let perDca = areaDecares.flatMap(estimate.perDecareCents) {
                                    ValueRow("На декар") {
                                        Text(InsurancePremium.eur(perDca))
                                    }
                                }
                                if estimate.instalmentsCents.count > 1 {
                                    ValueRow("Вноски") {
                                        Text(estimate.instalmentsCents
                                            .map(InsurancePremium.eur)
                                            .joined(separator: " + "))
                                            .multilineTextAlignment(.trailing)
                                    }
                                }
                            } footer: {
                                SectionFooter {
                                    // AN ESTIMATE, NOT A PRICE, and the distinction
                                    // is load-bearing rather than modest. The
                                    // request carries no price; the server
                                    // recomputes and its figure is what gets stored
                                    // and emailed. The rate itself is provisional:
                                    // the insurer publishes none.
                                    Text("Ориентировъчно, с условна тарифа. Истинската зависи от "
                                         + "културата, мястото, рисковете и самоучастието и я "
                                         + "определя застрахователят. Той потвърждава и броя и "
                                         + "датите на вноските.")
                                }
                            }
                            if let rules = catalogue.stateAid, let product, product.isCrop, let areaDecares {
                                InsuranceStateAidSection(rules: rules, product: product,
                                                         premiumCents: estimate.premiumCents,
                                                         areaDca: areaDecares,
                                                         withFire: covers.contains("fire"),
                                                         offer: $offerText, page: $page)
                            }
                        } else if !sumInsuredText.isEmpty || !areaText.isEmpty {
                            Section {
                                Label(unreadableInputNote,
                                      systemImage: "exclamationmark.triangle")
                                    .font(.footnote)
                                    .foregroundStyle(Palette.warning)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    // No line saying the ask can't be taken back (owner,
                    // 2026-10-26, the web too): the owner dropped it from
                    // the form. A lead still has no DELETE or PATCH. What
                    // stays is the one fact the person can act on: this
                    // parcel was asked about already, and this is a second
                    // ask, not a change to the first.
                    if selected.map({ alreadyAsked.contains($0.id) }) == true {
                        Section {
                            Label("За този парцел вече има запитване. Това ще изпрати ново.",
                                  systemImage: "exclamationmark.triangle")
                                .font(.footnote)
                                .foregroundStyle(Palette.warning)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if let about = catalogue?.about { aboutSection(about) }

                    // Where the enquiry goes (owner, 2026-11-20): to Agrent
                    // first, as a registered insurance agent, and from there
                    // to the partner insurer. The form never said, so a farmer
                    // could only guess who was about to read their figures.
                    // Worded as the web's `ag.risk.ask.description`.
                    Section {
                        EmptyView()
                    } footer: {
                        SectionFooter {
                            Text("Запитването отива първо при Agrent като регистриран "
                                 + "застрахователен агент, а оттам при нашия партньор "
                                 + "agrozastrahovane.bg, който ще се свърже с Вас.")
                        }
                    }
                }
            }
            // «Запитване», not «Запитване за оферта».
            //
            // This bar carries a text button on each side, and the title
            // gets what is left. The longer name truncated to «Запитване
            // за о...» — real width pressure rather than the Bulgarian
            // measurement defect, which `BulgarianLayout` already fixes.
            // The sheet's own content says what the enquiry is for.
            .inlineTitle(Self.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отказ") { dismiss() }
                        .accessibilityInputLabels(A11y.Spoken.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Изпрати") {
                        if let selected {
                            let asked = question.trimmingCharacters(in: .whitespacesAndNewlines)
                            let words = [asked.isEmpty ? nil : asked, choiceInWords].compactMap { $0 }
                            onSubmit(selected, area, wireQuote, estimate?.premiumCents,
                                     words.isEmpty ? nil : words.joined(separator: " "))
                        }
                        if closesItself { dismiss() }
                    }
                    // Blocked only on what a farmer can fix — NOT on being
                    // offline. See `sendBlockedReason`.
                    .disabled(sending || sendBlockedReason != nil)
                    .accessibilityInputLabels(A11y.Spoken.send)
                }
            }
            // A fresh answer can land over a cached one that had no rules.
            .onChange(of: catalogue?.hasRules) { _, rules in
                guard rules == true, let catalogue else { return }
                let choice = catalogue.opening(on: selected?.cropType,
                                               saidProduct: productKey == openedOn ? starting.productKey : productKey,
                                               saidCovers: starting.covers)
                openedOn = choice.product
                productKey = choice.product
                seasonKey = choice.season
                covers = choice.covers
            }
            .sheet(item: $page) { InAppBrowser(url: $0.url).ignoresSafeArea() }
        }
    }

    // MARK: - What is insured, and against what

    @ViewBuilder
    private func choiceSections(_ catalogue: InsuranceCatalogue) -> some View {
        Section {
            PagePicker("Култура", english: "Crop", selection: $productKey, value: product?.name ?? "Изберете",
                       sections: (catalogue.groups ?? []).map { group in
                           PickerChoiceSection(title: group.name,
                                               choices: coverage(catalogue.products.filter { $0.group == group.key }))
                       })
                .onChange(of: productKey) { _, key in choose(key) }
            if let seasons = product?.seasons, seasons.count > 1 {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Кога е сята").accessibilityHidden(true)
                    Picker("Кога е сята", selection: $seasonKey) {
                        ForEach(seasons) { Text($0.name).tag(Optional($0.key)) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: seasonKey) { _, key in choose(productKey, season: key) }
                }
            }
        } footer: {
            SectionFooter {
                Text("Застраховат се всички площи с тази култура в стопанството, не само този парцел.")
            }
        }

        if let season {
            Section {
                if let hail = catalogue.always {
                    InsuranceCoverRow(name: hail.name, text: hail.text, notes: ["Винаги е включена."], isOn: nil)
                }
                ForEach(season.covers) { cover in
                    if let named = catalogue.covers?.first(where: { $0.key == cover.key }) {
                        InsuranceCoverRow(name: named.name, text: named.text, notes: notes(cover, in: catalogue),
                                          isOn: Binding(get: { covers.contains(cover.key) },
                                                        set: { _ in covers = season.toggled(cover.key, in: covers) }))
                    }
                }
            } header: {
                SectionHeader("Рискове")
            } footer: {
                SectionFooter {
                    let missing = refused(by: season, in: catalogue)
                    VStack(alignment: .leading, spacing: 6) {
                        if !missing.isEmpty {
                            Text("Не се застрахова за тази култура: \(missing.joined(separator: ", ")).")
                                .foregroundStyle(Palette.warning)
                        }
                        Text("До срока заявлението трябва да е при застрахователя. Вашата заявка минава "
                             + "първо през Agrent, затова я изпратете няколко дни по-рано.")
                    }
                }
            }

            if let deductibles = catalogue.deductibles, !deductibles.isEmpty {
                Section {
                    Picker("Самоучастие", selection: $deductiblePct) {
                        ForEach(deductibles) { Text($0.name).tag($0.pct) }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    SectionHeader("Самоучастие")
                } footer: {
                    SectionFooter {
                        if let own = deductibles.first(where: { $0.pct == deductiblePct }) { Text(own.text) }
                    }
                }
            }
        }
    }

    /// What goes with it, and until when. A day that has passed is said and does
    /// not refuse: the enquiry goes to a person, who answers for the next harvest.
    private func notes(_ cover: InsuranceCatalogue.Season.Cover, in catalogue: InsuranceCatalogue) -> [String] {
        let with = cover.includes.compactMap { key in catalogue.covers?.first { $0.key == key }?.name }
        return [with.isEmpty ? nil : "Избира се заедно с: \(with.joined(separator: ", ")).",
                Self.deadline(cover.lastDay, today: BgDate.isoDay(Date(), in: FarmRecordAPI.farmCalendar))]
            .compactMap { $0 }
    }

    static func deadline(_ lastDay: String?, today: String) -> String? {
        guard let lastDay else { return "Срок: месец преди жътвата." }
        guard let day = BgDate.parseISODay(lastDay) else { return nil }
        // Both are `yyyy-MM-dd`, so they compare as days.
        return lastDay < today ? "Срокът за тази реколта мина на \(BgDate.fullEndingSentence(day))"
            : "Срок: \(BgDate.fullEndingSentence(day))"
    }

    private func aboutSection(_ about: InsuranceCatalogue.About) -> some View {
        Section {
            FoldingTitle(about.title, font: .headline, open: $aboutOpen)
            if aboutOpen {
                ForEach(about.facts) { fact in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fact.title).font(.subheadline.weight(.medium))
                        Text(SoftHyphens.display(fact.text))
                            .font(.footnote)
                            .foregroundStyle(Palette.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
                ForEach(about.documents) { document in
                    if let url = URL(string: document.url), InAppBrowser.opens(url) {
                        Button(document.title) { page = InAppPage(url: url) }
                    }
                }
                Text(about.source)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// A parcel as «Парцел» offers it. The marker travels with the name, so
    /// a farmer sees which fields they have already asked about while
    /// choosing, rather than after.
    private func parcelChoiceLabel(_ parcel: Parcel) -> String {
        alreadyAsked.contains(parcel.id) ? "\(parcel.name) ✓" : parcel.name
    }

    /// Products as «Култура» and «Покритие» offer them.
    private func coverage(_ products: [InsuranceCatalogue.Product]) -> [PickerChoice<String?>] {
        products.map { PickerChoice(value: Optional($0.key), label: $0.name) }
    }

    private func parcelLine(_ parcel: Parcel) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(parcel.name).font(.subheadline.weight(.medium))
            if let crop = CommodityName.freeText(parcel.cropType) {
                Text(crop).font(.footnote).foregroundStyle(Palette.secondaryText)
            }
        }
    }

    // MARK: - The number

    /// DECARES, which is what the field shows.
    private static func areaText(for parcel: Parcel?) -> String {
        parcel?.areaHa.map { Area(hectares: $0).number } ?? ""
    }
}

/// One risk: its name, what goes with it and until when, what is paid behind
/// «ⓘ», and its switch. With no switch it is always in, and says so.
private struct InsuranceCoverRow: View {
    let name: String
    let text: String
    let notes: [String]
    let isOn: Binding<Bool>?

    @State private var open = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 4))
        VStack(alignment: .leading, spacing: 4) {
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                    ForEach(notes, id: \.self) {
                        Text($0).font(.footnote).foregroundStyle(Palette.secondaryText)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                // The switch says all of it; with none, the words are read here.
                .accessibilityElement(children: .combine)
                .accessibilityHidden(isOn != nil)
                HStack(spacing: 4) {
                    InfoToggle(about: name, open: $open)
                    if let isOn {
                        Toggle(name, isOn: isOn)
                            .labelsHidden()
                            .accessibilityHint(notes.joined(separator: " "))
                    }
                }
            }
            if open { Explanation(lines: [text]) }
        }
    }
}

/// What the enquiry form was opened about.
///
/// A parcel when a row opened it, nil when the action button did and the
/// farmer has yet to choose. Identifiable so `sheet(item:)` carries it,
/// with a fixed id for the nil case so the button presents exactly once.
struct RequestTarget: Identifiable {
    let parcel: Parcel?
    var id: String { parcel?.id ?? "any" }
}
