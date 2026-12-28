import SwiftUI

/// «Нужно ли е уведомление в ЕПОРД?» on a planned spraying (#822).
///
/// Owner, 2026-12-21: «a reminder that appears once a journal is filled — it
/// asks the farmer if ЕПОРД form is needed as well». The journal records only
/// sprayings already DONE (the PRZ rule, «Датата не може да е в бъдещето»),
/// and ЕПОРД takes a notice 3 to 15 days BEFORE the spraying — so the owner
/// put the question on the planned spraying instead: a task whose field
/// operation is «Пръскане», due in that window. «Да» opens «Ново
/// уведомление» filled from the task. «Не сега» hides it for that task;
/// «Не питай повече» turns it off, and «Напомняне за ЕПОРД» in «Профил» turns
/// it back on.
enum EpordReminder {
    static let offKey = "epordReminderOff"
    static let laterKey = "epordReminderLater"

    static let question = "Нужно ли е уведомление в ЕПОРД?"
    static let yes = "Подготви уведомление"
    static let later = "Не сега"
    static let never = "Не питай повече"
    static let switchTitle = "Напомняне за ЕПОРД"
    static let switchNote = "При планирано пръскане 3 до 15 дни напред Agrent пита дали е нужно уведомление за пчеларите в ЕПОРД."

    static func explain(_ due: Date) -> String {
        "Пръскането е планирано за \(BgDate.fullEndingSentence(due)) ЕПОРД приема уведомления от 3 до 15 дни преди него."
    }

    /// ЕПОРД's window, in whole days before the spraying.
    static let window = 3...15

    static var sofia: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Sofia") ?? .current
        return calendar
    }

    /// The task library's «Пръскане» is typed PEST_CONTROL and sets no field
    /// operation (#830), so it is a spraying too — as the server's
    /// notification job counts it (agri-saas #3654).
    static let sprayingFarmTaskType = "PEST_CONTROL"

    /// Whether a task asks the question: a spraying, not finished or
    /// cancelled, due in ЕПОРД's window counted in Sofia days.
    static func applies(operation: FieldOperationType?, farmTaskType: String? = nil,
                        status: WorkItemStatus, dueAt: Date?, now: Date = .now) -> Bool {
        let spraying = operation == .spray || farmTaskType == sprayingFarmTaskType
        guard spraying, let dueAt else { return false }
        switch status {
        case .resolved, .closed, .canceled: return false
        default: break
        }
        let calendar = sofia
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: dueAt)).day ?? -1
        return window.contains(days)
    }

    /// Whether to show it on this task now: it applies, the farmer has not
    /// turned it off, and has not put this task off.
    static func shows(taskID: String, operation: FieldOperationType?, farmTaskType: String? = nil,
                      status: WorkItemStatus, dueAt: Date?,
                      now: Date = .now, defaults: UserDefaults = .standard) -> Bool {
        guard !defaults.bool(forKey: offKey) else { return false }
        guard !(defaults.stringArray(forKey: laterKey) ?? []).contains(taskID) else { return false }
        return applies(operation: operation, farmTaskType: farmTaskType, status: status, dueAt: dueAt, now: now)
    }

    /// The server's answer from `/api/auth/me` (#831): it owns the setting,
    /// and `offKey` is its cache on this phone. nil — a server from before the
    /// field — leaves the device's own value alone.
    static func adoptServer(_ enabled: Bool?, defaults: UserDefaults = .standard) {
        guard let enabled else { return }
        defaults.set(!enabled, forKey: offKey)
    }

    static func putOff(_ taskID: String, defaults: UserDefaults = .standard) {
        var later = defaults.stringArray(forKey: laterKey) ?? []
        guard !later.contains(taskID) else { return }
        later.append(taskID)
        // Bounded: an id only matters while its task is in the window.
        defaults.set(Array(later.suffix(200)), forKey: laterKey)
    }

    /// What the notice starts from: the task's parcels, and each product
    /// once with its dose per decare.
    struct Prefill: Equatable, Sendable, Identifiable {
        var id: Date { day }
        let day: Date
        let parcelIds: [String]
        let products: [EpordAPI.Product]
    }

    static func prefill(due: Date, lines: [OperationLine]) -> Prefill {
        var parcels: [String] = []
        var products: [EpordAPI.Product] = []
        for line in lines {
            if !parcels.contains(line.parcel.id) { parcels.append(line.parcel.id) }
            guard let name = line.product?.name, !products.contains(where: { $0.productName == name }) else { continue }
            let (dose, unit) = perDecare(line.doseValue.map { NSDecimalNumber(decimal: $0.value).doubleValue },
                                         symbol: line.doseUnit?.symbol)
            products.append(EpordAPI.Product(productName: name, pppRegistrationNo: nil,
                                             dosePerDka: dose ?? 0, doseUnit: unit))
        }
        return Prefill(day: due, parcelIds: parcels, products: products)
    }

    /// A dose as ЕПОРД's «Доза на декар» takes it: the amount per decare and
    /// its unit alone («мл/дка» → «мл»). Per hectare is a tenth per decare.
    /// Any other basis leaves the dose for the farmer to type.
    static func perDecare(_ value: Double?, symbol: String?) -> (Double?, String?) {
        guard let symbol else { return (value, nil) }
        let parts = symbol.split(separator: "/", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2 else { return (value, symbol) }
        switch parts[1].lowercased() {
        case "дка": return (value, parts[0])
        case "ха", "ha": return (value.map { $0 / 10 }, parts[0])
        default: return (nil, parts[0])
        }
    }
}

/// `PUT /api/account/epord-reminder {enabled}` (agri-saas #3654): the
/// person's own setting, which the server's notification job reads. Read back
/// from `/api/auth/me` as `epordReminder`; there is no GET.
enum EpordReminderAPI {
    static let path = "/api/account/epord-reminder"

    static func set(_ enabled: Bool) async throws -> Bool {
        struct Body: Encodable { let enabled: Bool }
        struct Answer: Decodable { let enabled: Bool }
        let data = try await APIClient.shared.putReturningData(path, body: Body(enabled: enabled))
        return try await APIClient.shared.decode(data, as: Answer.self).enabled
    }
}

/// The setting as «Профил» and «Не питай повече» change it: shown at once,
/// written to the server, and put back with the reason if the server refuses —
/// `ChannelDigestSwitch`'s shape. A success writes the device cache too, so
/// the task card agrees before the next `/me`.
@MainActor
@Observable
final class EpordReminderSetting {
    private(set) var on: Bool
    private(set) var saving = false
    private(set) var failure: String?
    var showsFailure = false

    private let send: @MainActor (Bool) async throws -> Bool
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard,
         send: @escaping @MainActor (Bool) async throws -> Bool = { try await EpordReminderAPI.set($0) }) {
        self.defaults = defaults
        self.on = !defaults.bool(forKey: EpordReminder.offKey)
        self.send = send
    }

    /// A fresh `/me` answered: its value stands, unless a write is out.
    func adopt(_ value: Bool?) {
        guard let value, !saving else { return }
        on = value
    }

    func set(_ wanted: Bool) async {
        guard wanted != on, !saving else { return }
        let before = on
        on = wanted
        saving = true
        defer { saving = false }
        do {
            on = try await send(wanted)
            defaults.set(!on, forKey: EpordReminder.offKey)
            failure = nil
        } catch {
            on = before
            failure = UserMessage.text(for: error)
            showsFailure = true
        }
    }

    static let failedTitle = "Настройката не е запазена"
}

/// «Напомняне за ЕПОРД» in «Профил»: on by default; «Не питай повече» turns
/// it off, and this turns it back on — for this person on every phone and for
/// the server's notifications, since #831.
struct EpordReminderSwitch: View {
    @State private var setting = EpordReminderSetting()
    @State private var me = CurrentUserStore.shared
    @State private var isOn = true

    var body: some View {
        Toggle(isOn: $isOn) {
            Label(EpordReminder.switchTitle, systemImage: Epord.symbol)
        }
        .disabled(setting.saving)
        .accessibilityInputLabels(A11y.spokenNames(EpordReminder.switchTitle, "ЕПОРД", "Beekeepers reminder"))
        .onChange(of: isOn) { Task { await setting.set(isOn) } }
        .onChange(of: setting.on) { isOn = setting.on }
        .task(id: me.user?.epordReminder) {
            setting.adopt(me.user?.epordReminder)
            isOn = setting.on
        }
        .alert(EpordReminderSetting.failedTitle, isPresented: $setting.showsFailure,
               presenting: setting.failure) { _ in
            Button("Затвори", role: .cancel) {}
        } message: { failure in
            Text(failure)
        }
    }
}

/// The question on a planned spraying's page (#822).
struct EpordReminderCard: View {
    let due: Date
    let prepare: () -> Void
    let later: () -> Void
    let never: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(EpordReminder.question, systemImage: Epord.symbol)
                .font(.headline)
                .foregroundStyle(Palette.Gold.text)
            Text(EpordReminder.explain(due))
                .font(.subheadline)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Button(EpordReminder.yes, systemImage: "square.and.pencil", action: prepare)
                .prominentButton()
            HStack {
                Button(EpordReminder.later, action: later)
                Spacer()
                Button(EpordReminder.never, action: never)
            }
            .font(.subheadline)
        }
        .padding(14)
        .background(Palette.Surface.card, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
    }
}
