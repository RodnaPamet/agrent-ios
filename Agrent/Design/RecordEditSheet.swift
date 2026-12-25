import SwiftUI

/// The frame of a small edit form: the assistant's changes on top, the
/// fields, why it was not saved, «Отказ» and «Запази».
///
/// `save` throws to stay open with the reason in `message(for:)`'s words, and
/// may be tried again as it is: it sends the same change to the same record.
struct RecordEditSheet<Fields: View>: View {
    let title: String
    let lines: [ProposedLines.Line]
    /// Why it cannot be saved yet, or nil.
    let problem: String?
    let message: (Error) -> String
    let save: () async throws -> Void
    @ViewBuilder let fields: Fields

    @State private var saving = false
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PageForm {
                ProposedLinesSection(lines: lines)
                Group {
                    fields
                    if let reason = failure ?? problem {
                        Section {
                            Text(reason)
                                .foregroundStyle(failure == nil ? Palette.secondaryText : Palette.error)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .disabled(saving)
            }
            .scrollDismissesKeyboard(.interactively)
            .inlineTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отказ") { dismiss() }
                        .disabled(saving)
                        .accessibilityInputLabels(A11y.Spoken.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView().accessibilityLabel("Записва се")
                    } else {
                        Button("Запази") { Task { await submit() } }
                            .disabled(problem != nil)
                            .accessibilityHint(problem ?? "")
                            .accessibilityInputLabels(A11y.Spoken.save)
                    }
                }
            }
            .interactiveDismissDisabled(saving)
        }
    }

    private func submit() async {
        guard problem == nil, !saving else { return }
        saving = true
        failure = nil
        defer { saving = false }
        do {
            try await save()
            dismiss()
        } catch {
            let reason = message(error)
            failure = reason
            AccessibilityNotification.Announcement(reason).post()
        }
    }
}
