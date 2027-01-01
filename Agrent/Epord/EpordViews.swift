import SwiftUI

/// The beekeepers' notices for ЕПОРД (#780): the farm's prepared notices,
/// a new one, each ФБ's card, and ЕПОРД itself with «Попълни». Agrent
/// prepares; the farmer submits in ЕПОРД (owner, 2026-12-19, re-confirmed
/// 2026-12-20). Every box is the house's (`FormSection`, `FormListSection`).
enum EpordWords {
    static let title = "Пчелари (ЕПОРД)"
    static let notices = "Уведомления"
    static let none = "Още няма подготвени уведомления."
    static let new = "Ново уведомление"
    static let openPortal = "Отвори ЕПОРД"
    static let when = JournalSections.when
    static let what = JournalSections.what
    static let day = "Ден"
    static let from = "От"
    static let to = "До"
    static let product = "Препарат"
    static let dose = "Доза на декар"
    static let unit = "Мярка"
    static let addProduct = "Добави препарат"
    static let next = "Напред"
    static let prepare = "Подготви"
    static let save = "Запази"
    static let fill = "Попълни"
    static let fillInEpord = "Попълни в ЕПОРД"
    static let submitted = "Подадено в ЕПОРД"
    static let area = "Площ"
    static let crop = "Култура"
    static let parcels = "Парцели"
    static let start = "Начало"
    static let end = "Край"
    static let delete = "Изтрий уведомлението"
    static let deleteNote = "Само подготвеното в Agrent. Подадено в ЕПОРД се отменя там."
    static func block(_ id: String) -> String { "ФБ \(id)" }
    static func submittedCount(_ done: Int, of all: Int) -> String { "Подадени: \(done) от \(all)" }
    static func opensAt(_ date: Date) -> String { "ЕПОРД го приема от \(BgDate.fullEndingSentence(date))" }
    static let tooLate = "ЕПОРД приема уведомление най-късно 72 часа преди третирането."
    static let unavailable = "Физическите блокове не се заредиха от МЗХ. Опитайте след малко."
    static let incomplete = "МЗХ не отговори за всички парцели. Това не са всички блокове. Опитайте пак, преди да запишете."
    static func outside(_ names: [String]) -> String {
        "Не са във физически блок: \(names.joined(separator: ", ")). Проверете ги на картата в ЕПОРД."
    }
    /// What the law bans if these are in flower that day. Never blocks saving.
    static func flowering(_ crops: [String]) -> String {
        "Ако цъфти в този ден (\(crops.joined(separator: ", "))), пръскането е забранено, с какъвто и да е препарат (чл. 33, ал. 1 от Закона за пчеларството). Окосете и цъфтящата растителност между редовете."
    }
    /// The law's hours for insecticides, with the exception. Agrent knows neither
    /// the apiaries nor whether a product is one, so it is said and blocks nothing.
    static func insecticides(_ hours: EpordAPI.InsecticideHours) -> String {
        let sunset = hours.sunset
        if hours.unverified == true {
            return "Ако препаратът е инсектицид: между 10:00 и залез се пръска само когато в радиус 3 км няма регистрирани пчелини и площи с обществен достъп (чл. 4 от Наредба № 13/2016). За парцелите без очертание часът на залез не е проверен; в страната той е най-късно в \(sunset)."
        }
        return "Ако препаратът е инсектицид: между 10:00 и залез (\(sunset)) се пръска само когато в радиус 3 км няма регистрирани пчелини и площи с обществен достъп (чл. 4 от Наредба № 13/2016)."
    }
    static let retry = "Опитай пак"
    static func unplaced(_ names: [String]) -> String { "Без очертание, не са в блок: \(names.joined(separator: ", "))." }
    static let fillHint = "Влезте в ЕПОРД, натиснете «Добави мероприятие» и изберете блока на картата. После «Попълни»."
    static func fillResult(_ r: EpordFill.Result) -> String {
        guard r.formFound else { return "Не виждам формата. Отворете «Добави мероприятие» и изберете блока." }
        if r.missing.isEmpty { return "Попълнено. Проверете и натиснете «Запиши» в ЕПОРД." }
        return "Попълнете сами: \(r.missing.joined(separator: ", ")). Проверете и натиснете «Запиши»."
    }
    static func timeRange(_ start: Date, _ end: Date) -> String {
        "\(BgDate.full(start)), \(BgDate.time(start))–\(BgDate.time(end))"
    }
}

/// The «Пчелари» button's screen: the farm's notices, a new one, ЕПОРД.
struct EpordHubView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var notices: LoadState<[EpordAPI.Notice]> = .loading
    @State private var creating = false
    @State private var portal = false

    var body: some View {
        NavigationStack {
            List {
                FormListSection(EpordWords.notices) {
                    switch notices {
                    case .loading:
                        ProgressView()
                    case .failed(let message):
                        Text(message).foregroundStyle(Palette.error)
                    case .loaded(let list, _) where list.isEmpty:
                        Text(EpordWords.none).foregroundStyle(Palette.secondaryText)
                    case .loaded(let list, _):
                        ForEach(list) { notice in
                            NavigationLink(value: notice.id) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(EpordWords.timeRange(notice.startAt, notice.endAt))
                                        .font(.body.weight(.semibold))
                                    Text(EpordWords.submittedCount(notice.submittedCount, of: notice.blocks.count))
                                        .font(.footnote)
                                        .foregroundStyle(Palette.secondaryText)
                                }
                            }
                        }
                    }
                }
                Button(EpordWords.openPortal, systemImage: "safari") { portal = true }
                    .formPageRow()
            }
            .formList()
            .pageBackground()
            .inlineTitle(EpordWords.title)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(EpordWords.new, systemImage: "plus") { creating = true }
                        .accessibilityInputLabels(A11y.spokenNames(EpordWords.new, "New notice"))
                }
            }
            .navigationDestination(for: String.self) { id in
                if let notice = notices.value?.first(where: { $0.id == id }) {
                    EpordNoticeView(notice: notice) { await load() }
                        .floatingBack()
                }
            }
            .sheet(isPresented: $creating) {
                EpordNewNoticeView { _ in Task { await load() } }
            }
            .sheet(isPresented: $portal) { EpordWebView(notice: nil, block: nil) }
            .task { await load() }
            .refreshable {
                await APIClient.shared.tryRefreshAgain()
                await load()
            }
            .floatingClose { dismiss() }
        }
        .closesForRoutes()
    }

    private func load() async {
        do {
            notices = .loaded(try await EpordAPI.list(), .fresh)
        } catch {
            if notices.value == nil { notices = .failed(UserMessage.text(for: error)) }
        }
    }
}

/// A new notice: when and what, then where (the journal's place picker),
/// then the cards per ФБ to keep.
struct EpordNewNoticeView: View {
    let onSaved: (EpordAPI.Notice) -> Void
    /// From a planned spraying (#822): its day, products and parcels. With
    /// parcels given, «Напред» goes straight to the preview.
    private let prefilledParcels: [String]

    init(prefill: EpordReminder.Prefill? = nil, onSaved: @escaping (EpordAPI.Notice) -> Void) {
        self.onSaved = onSaved
        prefilledParcels = prefill?.parcelIds ?? []
        if let prefill {
            _day = State(initialValue: prefill.day)
            if !prefill.products.isEmpty {
                _products = State(initialValue: prefill.products)
                _doses = State(initialValue: prefill.products.map { $0.dosePerDka > 0 ? EpordFill.number($0.dosePerDka) : "" })
            }
            _chosen = State(initialValue: Set(prefill.parcelIds))
        }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var day = Calendar.current.date(byAdding: .day, value: 4, to: .now) ?? .now
    @State private var fromHour = 7
    @State private var toHour = 12
    @State private var products = [EpordAPI.Product(productName: "", dosePerDka: 0, doseUnit: "мл")]
    @State private var doses: [String] = [""]
    @State private var place = TreatmentPlaceStore()
    @State private var cropKey: String?
    @State private var chosen: Set<String> = []
    @State private var treatedText: [String: String] = [:]
    @State private var path: [Step] = []
    @State private var working = false
    @State private var createKey = CreateKey<EpordAPI.Input>()
    @State private var failure: String?

    /// The preview TRAVELS WITH ITS STEP. It was a separate `@State` read by
    /// the destination, and on the owner's phone (2026-12-21) «Продължи» on
    /// «Къде» opened a blank page with only the system back arrow — the
    /// destination built before it saw the preview, and drew nothing. Carried
    /// in the path, the page has what it shows the moment it exists.
    enum Step: Hashable { case place, preview(EpordAPI.Preview) }

    private var sofia: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Sofia") ?? .current
        return c
    }

    private func at(_ hour: Int) -> Date {
        let parts = sofia.dateComponents([.year, .month, .day], from: day)
        return sofia.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: hour)) ?? day
    }

    private var input: EpordAPI.Input {
        let cleaned = zip(products, doses).compactMap { product, dose -> EpordAPI.Product? in
            let name = product.productName.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, let value = Double(dose.replacingOccurrences(of: ",", with: ".")), value > 0 else { return nil }
            return EpordAPI.Product(productName: name, pppRegistrationNo: nil, dosePerDka: value, doseUnit: product.doseUnit)
        }
        return EpordAPI.Input(startAt: at(fromHour), endAt: at(toHour), parcelIds: Array(chosen), products: cleaned)
    }

    private var whenWhatReady: Bool { toHour > fromHour && !input.products.isEmpty }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    FormSections {
                        FormSection(EpordWords.when) {
                            DatePicker(EpordWords.day, selection: $day, in: Date.now..., displayedComponents: .date)
                                .environment(\.locale, BgDate.locale)
                                .tint(Palette.DatePill.tint)
                            FormRule()
                            Picker(EpordWords.from, selection: $fromHour) {
                                ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
                            }
                            .pickerStyle(.menu)
                            Picker(EpordWords.to, selection: $toHour) {
                                ForEach(1..<25, id: \.self) { Text(String(format: "%02d:00", $0 % 24)).tag($0) }
                            }
                            .pickerStyle(.menu)
                        }
                        FormSection(EpordWords.what) {
                            ForEach(products.indices, id: \.self) { i in
                                if i > 0 { FormRule() }
                                TextField(EpordWords.product, text: $products[i].productName,
                                          prompt: .fieldPrompt(EpordWords.product))
                                HStack {
                                    TextField(EpordWords.dose, text: $doses[i], prompt: .fieldPrompt(EpordWords.dose))
                                        .keyboardType(.decimalPad)
                                    TextField(EpordWords.unit, text: Binding(
                                        get: { products[i].doseUnit ?? "" },
                                        set: { products[i].doseUnit = $0.isEmpty ? nil : $0 }),
                                        prompt: .fieldPrompt(EpordWords.unit))
                                        .frame(maxWidth: 80)
                                }
                            }
                            Button(EpordWords.addProduct, systemImage: "plus") {
                                products.append(EpordAPI.Product(productName: "", dosePerDka: 0, doseUnit: "мл"))
                                doses.append("")
                            }
                            .font(.subheadline)
                        }
                    }
                    Text(Epord.hint)
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                }
                .padding(20)
            }
            .pageBackground()
            .inlineTitle(EpordWords.new)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отказ") { dismiss() }
                        .accessibilityInputLabels(A11y.Spoken.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(EpordWords.next) {
                        // The task's parcels are already chosen: to the preview.
                        if prefilledParcels.isEmpty { path.append(.place) } else { Task { await runPreview() } }
                    }
                        .disabled(!whenWhatReady)
                        .accessibilityInputLabels(A11y.spokenNames(EpordWords.next, "Next"))
                }
            }
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .place:
                    TreatmentPlaceView(store: place, kind: .spray, cropKey: $cropKey, chosen: $chosen,
                                       treatedText: $treatedText, failure: failure,
                                       retryCrops: { await place.load() }) { _ in
                        Task { await runPreview() }
                    }
                    // As the journal's form: a farm that grows one crop has it
                    // chosen, and its parcels read, on arrival.
                    .task {
                        await place.load()
                        if cropKey == nil, let crops = place.state.value, crops.count == 1 {
                            cropKey = crops[0].key
                            await place.loadFields(for: crops[0])
                        }
                    }
                    .floatingBack()
                case .preview(let preview):
                    EpordPreviewView(preview: preview, input: input, working: working, failure: failure,
                                     onSave: { Task { await save() } }, onRetry: { Task { await retryPreview() } })
                    .floatingBack()
                }
            }
        }
    }

    private func runPreview() async {
        working = true
        failure = nil
        defer { working = false }
        do {
            path.append(.preview(try await EpordAPI.preview(input)))
        } catch {
            failure = UserMessage.text(for: error)
        }
    }

    /// Asks МЗХ again from the preview itself, and shows the new answer in its place.
    private func retryPreview() async {
        working = true
        failure = nil
        defer { working = false }
        do {
            let fresh = try await EpordAPI.preview(input)
            // The person may have gone back while it was asked.
            guard case .preview = path.last else { return }
            path[path.count - 1] = .preview(fresh)
        } catch {
            failure = UserMessage.text(for: error)
        }
    }

    private func save() async {
        working = true
        failure = nil
        defer { working = false }
        do {
            let notice = try await EpordAPI.create(input, idempotencyKey: createKey.key(for: input))
            createKey.succeeded()
            onSaved(notice)
            dismiss()
        } catch {
            createKey.failed(error)
            failure = UserMessage.text(for: error)
        }
    }
}

/// The notice as ЕПОРД will take it: one box per ФБ.
struct EpordPreviewView: View {
    let preview: EpordAPI.Preview
    let input: EpordAPI.Input
    let working: Bool
    let failure: String?
    let onSave: () -> Void
    let onRetry: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                windowNote
                let flowering = BeeCrops.visited(among: preview.blocks.flatMap(\.crops))
                if !flowering.isEmpty {
                    Text(EpordWords.flowering(flowering))
                        .font(.footnote).foregroundStyle(Palette.warning)
                }
                if let hours = preview.insecticideHours {
                    Text(EpordWords.insecticides(hours))
                        .font(.footnote).foregroundStyle(Palette.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                FormSections {
                    ForEach(preview.blocks) { block in
                        EpordBlockFacts(block: block, startAt: input.startAt, endAt: input.endAt, products: preview.products)
                    }
                }
                if !preview.unplaced.isEmpty {
                    Text(EpordWords.unplaced(preview.unplaced.map(\.name)))
                        .font(.footnote).foregroundStyle(Palette.warning)
                }
                if let outside = preview.outsideBlocks, !outside.isEmpty {
                    Text(EpordWords.outside(outside.map(\.name)))
                        .font(.footnote).foregroundStyle(Palette.warning)
                }
                if let failure { Text(failure).foregroundStyle(Palette.error) }
            }
            .padding(20)
        }
        .pageBackground()
        .inlineTitle(EpordWords.prepare)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(EpordWords.save, action: onSave)
                    .disabled(!preview.canSave || working)
                    .accessibilityInputLabels(A11y.spokenNames(EpordWords.save, "Save"))
            }
        }
    }

    @ViewBuilder private var windowNote: some View {
        // Said also when some blocks came back: without it one box looks complete.
        if preview.blocksUnavailable {
            VStack(alignment: .leading, spacing: 10) {
                Text(preview.blocks.isEmpty ? EpordWords.unavailable : EpordWords.incomplete)
                    .foregroundStyle(Palette.warning)
                Button(action: onRetry) {
                    HStack(spacing: 8) {
                        Text(EpordWords.retry)
                        if working { ProgressView() }
                    }
                }
                .disabled(working)
                .accessibilityInputLabels(A11y.Spoken.retry)
            }
        }
        if preview.window.state == "tooLate" {
            Text(EpordWords.tooLate).foregroundStyle(Palette.error)
        } else if preview.window.state == "tooEarly" {
            Text(EpordWords.opensAt(preview.window.opensAt)).foregroundStyle(Palette.warning)
        }
    }
}

/// One ФБ's box: what ЕПОРД's form asks, in its order.
struct EpordBlockFacts<Footer: View>: View {
    let block: EpordAPI.Block
    let startAt: Date
    let endAt: Date
    let products: [EpordAPI.Product]
    @ViewBuilder var footer: Footer

    var body: some View {
        FormSection(EpordWords.block(block.blockId)) {
            FormFact(label: EpordWords.start, value: "\(BgDate.full(startAt)), \(BgDate.time(startAt))")
            FormRule()
            FormFact(label: EpordWords.end, value: "\(BgDate.full(endAt)), \(BgDate.time(endAt))")
            FormRule()
            FormFact(label: EpordWords.area, value: "\(EpordFill.number(block.areaDka).replacingOccurrences(of: ".", with: ",")) дка")
            FormRule()
            FormFact(label: EpordWords.crop, value: block.crops.isEmpty ? "—" : block.crops.joined(separator: ", "))
            ForEach(products, id: \.self) { p in
                FormRule()
                FormFact(label: p.productName,
                         value: "\(EpordFill.number(p.dosePerDka).replacingOccurrences(of: ".", with: ",")) \(p.doseUnit ?? "")/дка")
            }
            FormRule()
            FormFact(label: EpordWords.parcels, value: block.parcels.map(\.name).joined(separator: ", "))
            footer
        }
    }
}

extension EpordBlockFacts where Footer == EmptyView {
    init(block: EpordAPI.Block, startAt: Date, endAt: Date, products: [EpordAPI.Product]) {
        self.init(block: block, startAt: startAt, endAt: endAt, products: products) { EmptyView() }
    }
}

/// A kept notice: its boxes, each with «Попълни в ЕПОРД» and «Подадено».
struct EpordNoticeView: View {
    @State var notice: EpordAPI.Notice
    let onChange: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var filling: EpordAPI.Block?
    @State private var failure: String?
    @State private var confirmingDelete = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if notice.window.state == "tooEarly" {
                    Text(EpordWords.opensAt(notice.window.opensAt)).foregroundStyle(Palette.warning)
                }
                FormSections {
                    ForEach(notice.blocks) { block in
                        EpordBlockFacts(block: block, startAt: notice.startAt, endAt: notice.endAt, products: notice.products) {
                            FormRule()
                            Button(EpordWords.fillInEpord, systemImage: "square.and.pencil") { filling = block }
                                .prominentButton()
                            Toggle(EpordWords.submitted, isOn: Binding(
                                get: { block.submittedAt != nil },
                                set: { on in Task { await mark(block, on) } }))
                        }
                    }
                }
                if let failure { Text(failure).foregroundStyle(Palette.error) }
            }
            .padding(20)
        }
        .pageBackground()
        .inlineTitle(EpordWords.timeRange(notice.startAt, notice.endAt))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(EpordWords.delete, systemImage: "trash", role: .destructive) { confirmingDelete = true }
            }
        }
        .confirmationDialog(EpordWords.delete, isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button(EpordWords.delete, role: .destructive) { Task { await delete() } }
        } message: {
            Text(EpordWords.deleteNote)
        }
        .sheet(item: $filling) { block in EpordWebView(notice: notice, block: block) }
    }

    private func mark(_ block: EpordAPI.Block, _ on: Bool) async {
        do {
            notice = try await EpordAPI.mark(notice.id, block: block.blockId, submitted: on)
            await onChange()
        } catch {
            failure = UserMessage.text(for: error)
        }
    }

    private func delete() async {
        do {
            try await EpordAPI.delete(notice.id)
            await onChange()
            dismiss()
        } catch {
            failure = UserMessage.text(for: error)
        }
    }
}
