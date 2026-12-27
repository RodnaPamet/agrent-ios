import SwiftUI

/// «Задачи» narrowed to one status or one due window: what the assistant was
/// asked for (#909). The rows are already on the phone, so nothing is read
/// again; the screen shows the filter with a way to clear it.
struct TaskFilter: Equatable, Sendable {
    /// The web's windows (`due-window.ts`): finished tasks are in none.
    /// «Днес» and «утре» are whole days, so a task due this morning is still
    /// today's in the afternoon, though it is late as well.
    enum Due: String, CaseIterable, Sendable {
        case overdue
        case today
        case tomorrow
        case next7d

        var label: String {
            switch self {
            case .overdue: "Просрочени"
            case .today: "Днес"
            case .tomorrow: "Утре"
            case .next7d: "Следващите 7 дни"
            }
        }
    }

    var status: WorkItemStatus?
    var due: Due?

    init(status: WorkItemStatus? = nil, due: Due? = nil) {
        self.status = status
        self.due = due
    }

    init(asked: [String: String]) {
        status = asked["taskStatus"].flatMap(WorkItemStatus.init(rawValue:)).flatMap { $0 == .unknown ? nil : $0 }
        due = asked["due"].flatMap(Due.init(rawValue:))
    }

    var isActive: Bool { status != nil || due != nil }

    func includes(_ item: WorkItemSummary, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        if let status, item.status != status { return false }
        guard let due else { return true }
        guard let dueAt = item.dueAt, !item.status.isFinished else { return false }
        switch due {
        case .overdue: return dueAt < now
        case .today: return calendar.isDate(dueAt, inSameDayAs: now)
        case .tomorrow:
            guard let next = calendar.date(byAdding: .day, value: 1, to: now) else { return false }
            return calendar.isDate(dueAt, inSameDayAs: next)
        case .next7d: return dueAt >= now && dueAt <= now.addingTimeInterval(7 * 24 * 60 * 60)
        }
    }

    var facts: [String] {
        [status.map { "Статус: \($0.label)" }, due.map { "Срок: \($0.label)" }].compactMap(\.self)
    }
}

/// The filter over the list, as the diary shows its own
/// (`JournalFilterSummary`).
struct TaskFilterSummary: View {
    let filter: TaskFilter
    let clear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(filter.facts, id: \.self) { Text($0) }
            }
            .font(.subheadline)
            .foregroundStyle(Palette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(A11y.sentence(["Филтри"] + filter.facts))

            Button(action: clear) {
                Text("Изчисти филтрите")
                    .multilineTextAlignment(.leading)
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
            }
            .font(.subheadline)
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
