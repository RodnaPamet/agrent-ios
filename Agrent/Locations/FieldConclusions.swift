import Observation
import SwiftUI

/// What the records of a field mean for work on it, each with «Защо?» (agri-saas
/// #4041; owner, 2026-12-27). The rules are the server's: a waiting period that has
/// not ended, a planned harvest inside one, a spraying that does not agree with the
/// БАБХ register.
struct FieldConclusions: Decodable, Equatable, Sendable {
    let conclusions: [Conclusion]
    /// Not everything was worked out, so there may be more.
    let cut: Bool
    let registerOf: String?

    struct Conclusion: Decodable, Equatable, Sendable {
        let code: String
        var from: String? = nil
        var planned: String? = nil
        /// Another spray there has no period recorded, so `from` is a «not before»
        /// and never permission (agri-saas #4060).
        var periodUnknown: Bool? = nil
        var findings: [RegisterCheck.Finding]? = nil
        let because: [Reason]
    }

    struct Reason: Decodable, Equatable, Sendable {
        let kind: String
        let day: String
        var entryId: String? = nil
        var product: String? = nil
        var periodDays: Int? = nil
        var parcels: [String]? = nil
        var taskId: String? = nil
        var title: String? = nil

        /// The record itself.
        var route: AppRoute? {
            if let taskId { return .taskID(taskId) }
            return entryId.map(AppRoute.journalEntryID)
        }

        /// nil for a kind this build does not know.
        var text: String? {
            let on = FieldConclusions.day(day)
            switch kind {
            case "TASK": return title.map { "Задача „\($0)“ за \(FieldConclusions.dayEnding(day))" }
            case "SPRAY":
                guard let product else { return nil }
                let period = periodDays.map { "\(Plural.bg($0, "ден", "дни")) карантинен срок" } ?? "без записан карантинен срок"
                return "\(product), пръскано на \(on), \(period). Парцели: \((parcels ?? []).joined(separator: ", "))."
            default: return nil
            }
        }
    }

    /// One line a conclusion; the ones this build does not know are left out.
    struct Line: Identifiable, Equatable {
        let id: Int
        let text: String
        /// What the register says, under it.
        let more: [String]
        let because: [Reason]
    }

    var lines: [Line] {
        conclusions.enumerated().compactMap { index, one in
            let text: String? = switch one.code {
            case "HARVEST_WAITS": one.from.map {
                one.periodUnknown == true
                    ? "Карантинният срок не е изтекъл. Прибиране не по-рано от \(Self.day($0)), \(Self.labelFirst)"
                    : "Прибиране от \(Self.day($0)): карантинният срок не е изтекъл."
            }
            case "PLAN_TOO_EARLY": one.planned.flatMap { planned in one.from.map {
                "Планираното за \(Self.day(planned)) прибиране е преди края на карантинния срок. "
                    + (one.periodUnknown == true ? "Не по-рано от \(Self.day($0)), \(Self.labelFirst)" : "Възможно е от \(Self.dayEnding($0))")
            } }
            case "PERIOD_NOT_RECORDED": "Пръскано е, а карантинният срок не е записан. Проверете етикета."
            case "NOT_IN_REGISTER": registerOf.map { "Записано пръскане не съвпада с регистъра на БАБХ от \(Self.dayEnding($0))" }
            default: nil
            }
            guard let text else { return nil }
            return Line(id: index, text: text, more: RegisterCheck.sentences(one.findings ?? []), because: one.because)
        }
    }

    private static let labelFirst = "и то след проверка на етикета: за друго пръскане няма записан срок."
    static let title = "Какво следва от записаното"
    /// No box when nothing follows: one that always says something is not read.
    var saysSomething: Bool { cut || !lines.isEmpty }

    static let checked = "Проверени са записаните пръскания, планираните задачи и регистърът на БАБХ. Незаписаното не се знае."
    static let notAll = "Записите са много и не всичко е проверено."

    /// Closing its sentence: the year's «г.» is the full stop.
    fileprivate static func dayEnding(_ iso: String) -> String { BgDate.parseISODay(iso).map(BgDate.fullEndingSentence) ?? "\(iso)." }
    fileprivate static func day(_ iso: String) -> String { BgDate.parseISODay(iso).map(BgDate.full) ?? iso }
}

enum FieldConclusionsAPI {
    static var path: String { "\(FarmPath.root)/journal/conclusions" }
    static func path(parcelID: String, day: Date) -> String {
        "\(path)?parcelIds=\(URLEscape.queryValue(parcelID))&day=\(BgDate.isoDay(day))"
    }
}

@MainActor
@Observable
final class FieldConclusionsStore {
    private(set) var answer: FieldConclusions?
    private let parcelID: String
    init(parcelID: String) { self.parcelID = parcelID }

    /// Not kept on the phone: it is of today, and an old «nothing» reads as a yes.
    func load() async {
        answer = try? await APIClient.shared.get(FieldConclusionsAPI.path(parcelID: parcelID, day: Date()), as: FieldConclusions.self)
    }
}

/// The rows of the page's box for them.
struct FieldConclusionRows: View {
    let answer: FieldConclusions

    var body: some View {
        ForEach(answer.lines) { FieldConclusionRow(line: $0) }
        if answer.cut { Text(FieldConclusions.notAll).foregroundStyle(Palette.warning) }
        Text(FieldConclusions.checked)
            .font(.footnote)
            .foregroundStyle(Palette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct FieldConclusionRow: View {
    let line: FieldConclusions.Line
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                VStack(alignment: .leading, spacing: 6) {
                    Text(line.text).foregroundStyle(Palette.warning)
                    ForEach(line.more, id: \.self) { Text($0).foregroundStyle(.primary) }
                }
                .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.warning)
            }
            Button { open.toggle() } label: {
                Label("Защо?", systemImage: open ? "chevron.up" : "chevron.down")
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityValue(open ? "Разгънато" : "Свито")
            .accessibilityHint("Записите, на които се основава")
            .accessibilityInputLabels(A11y.spokenNames("Защо", "Why"))
        }
        if open {
            ForEach(Array(line.because.enumerated()), id: \.offset) { _, reason in
                if let text = reason.text {
                    if let route = reason.route {
                        NavigationLink(value: route) { Text(text).fixedSize(horizontal: false, vertical: true) }
                            .accessibilityHint("Отваря записа")
                    } else {
                        Text(text).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}
