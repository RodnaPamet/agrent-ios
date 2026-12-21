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
        "Пръскането е планирано за \(BgDate.full(due)). ЕПОРД приема уведомления от 3 до 15 дни преди него."
    }

    /// ЕПОРД's window, in whole days before the spraying.
    static let window = 3...15

    static var sofia: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Sofia") ?? .current
        return calendar
    }

    /// Whether a task asks the question: a spraying, not finished or
    /// cancelled, due in ЕПОРД's window counted in Sofia days.
    static func applies(operation: FieldOperationType?, status: WorkItemStatus, dueAt: Date?,
                        now: Date = .now) -> Bool {
        guard operation == .spray, let dueAt else { return false }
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
    static func shows(taskID: String, operation: FieldOperationType?, status: WorkItemStatus, dueAt: Date?,
                      now: Date = .now, defaults: UserDefaults = .standard) -> Bool {
        guard !defaults.bool(forKey: offKey) else { return false }
        guard !(defaults.stringArray(forKey: laterKey) ?? []).contains(taskID) else { return false }
        return applies(operation: operation, status: status, dueAt: dueAt, now: now)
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

/// «Напомняне за ЕПОРД» in «Профил»: on by default; «Не питай повече» turns
/// it off, and this turns it back on. This phone's choice, as «Тема» is.
struct EpordReminderSwitch: View {
    @AppStorage(EpordReminder.offKey) private var off = false

    var body: some View {
        Toggle(isOn: Binding(get: { !off }, set: { off = !$0 })) {
            Label(EpordReminder.switchTitle, systemImage: Epord.symbol)
        }
        .accessibilityInputLabels(A11y.spokenNames(EpordReminder.switchTitle, "ЕПОРД", "Beekeepers reminder"))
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
