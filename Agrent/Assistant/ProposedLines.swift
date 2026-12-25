import Foundation
import SwiftUI

/// What the assistant changed in an edit form, said over its fields (#907).
/// Shared by every correction, so all of them treat a record that moved on
/// the same way.
struct ProposedLines: Equatable {
    struct Line: Equatable, Identifiable {
        /// The changed field's name.
        let id: String
        let text: String
        /// The record holds something else than the assistant read: the field
        /// was left alone and the person is told.
        var isStale = false
    }

    private(set) var all: [Line] = []

    mutating func add(_ field: String, _ text: String) {
        all.append(Line(id: field, text: text))
    }

    /// Something said that is not in the form, or needs another look.
    mutating func warn(_ field: String, _ text: String) {
        all.append(Line(id: field, text: text, isStale: true))
    }

    /// Whether the change may be laid over the field. Not when the record
    /// already says it, and not when somebody changed the field since the
    /// assistant read it: their value stays, with a line about it.
    mutating func takes(_ change: AssistantProposal.FieldChange, over current: AssistantProposal.Value,
                        as name: String) -> Bool {
        guard let from = change.from else { return true }
        let now = current.settled
        if now == change.to?.settled { return false }
        guard now != from.settled else { return true }
        all.append(Line(id: change.field, text: "\(name) вече е с друга стойност. Проверете.", isStale: true))
        return false
    }
}

extension AssistantProposal.Value {
    /// One spelling per value: blank text is nothing, and spaces around a
    /// text are not a difference.
    fileprivate var settled: Self {
        guard case .text(let text) = self else { return self }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? .empty : .text(trimmed)
    }

    var number: Decimal? { if case .number(let number) = self { number } else { nil } }
}

/// «Промени от Агрент», over the fields of an edit form. A page of boxes puts
/// the same rows in a box of its own.
struct ProposedLinesSection: View {
    let lines: [ProposedLines.Line]

    var body: some View {
        if !lines.isEmpty {
            Section {
                ProposedLineRows(lines: lines)
            } header: {
                SectionHeader(AssistantText.changesHeading)
            }
        }
    }
}

struct ProposedLineRows: View {
    let lines: [ProposedLines.Line]

    var body: some View {
        ForEach(lines) { line in
            Label(line.text, systemImage: line.isStale ? "exclamationmark.triangle" : "pencil")
                .foregroundStyle(line.isStale ? Palette.warning : Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
