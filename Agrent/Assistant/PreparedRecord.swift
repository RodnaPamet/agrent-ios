import SwiftUI

/// A record read before its edit form opens: the form compares the
/// assistant's changes with what the record says NOW, not with what it said
/// when the question was asked.
///
/// The record is kept once it is in, and never read again under somebody who
/// is typing over it.
struct PreparedRecord<Record: Sendable, Form: View>: View {
    let title: String
    let read: () async throws -> Record
    @ViewBuilder let form: (Record) -> Form

    @State private var record: Record?
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let record {
            form(record)
        } else {
            NavigationStack {
                Group {
                    if let failure {
                        ErrorState(message: failure) { await load() }
                    } else {
                        ProgressView().accessibilityLabel("Зареждане на записа")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .pageBackground()
                .inlineTitle(title)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Отказ") { dismiss() }
                            .accessibilityInputLabels(A11y.Spoken.cancel)
                    }
                }
            }
            .task { await load() }
        }
    }

    private func load() async {
        failure = nil
        do {
            record = try await read()
        } catch {
            guard !Task.isCancelled else { return }
            failure = (error as? RecordGone)?.text ?? UserMessage.text(for: error)
        }
    }
}

/// The record was read and there is nothing to open: withdrawn, ended, or not
/// the person's any more. Said in words, for the server sent no error.
struct RecordGone: Error {
    let text: String
}
