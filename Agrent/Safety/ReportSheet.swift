import SwiftUI

/// «Сигнализирай» (agrent-ios #755): a reason, words if the person wants to
/// add any, and one send. The web's `ReportDialog`, as a sheet.
struct ReportSheet: View {
    let subject: ReportSubject

    @Environment(\.dismiss) private var dismiss
    @State private var reason: ReportReason?
    @State private var detail = ""
    @State private var sending = false
    @State private var sent = false
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            PageForm {
                if sent {
                    Section {
                        Label(SafetyText.sent, systemImage: "checkmark.seal")
                            .fixedSize(horizontal: false, vertical: true)
                    } header: {
                        SectionHeader(SafetyText.sentHeader)
                    }
                } else {
                    Section {
                        ForEach(subject.reasons) { option in
                            ChoiceRow(title: option.title, chosen: reason == option) { reason = option }
                        }
                    } header: {
                        SectionHeader(SafetyText.reasonHeader)
                    } footer: {
                        SectionFooter(SafetyText.reportIntro)
                    }
                    Section {
                        TextField(SafetyText.detailHeader, text: $detail,
                                  prompt: .fieldPrompt(SafetyText.detailPrompt), axis: .vertical)
                            .lineLimit(3...8)
                    } header: {
                        SectionHeader(SafetyText.detailHeader)
                    } footer: {
                        SectionFooter(SafetyText.detailHint)
                    }
                    if let failure {
                        Section {
                            Text(failure)
                                .foregroundStyle(Palette.error)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .inlineTitle(SafetyText.reportTitle)
            .toolbar {
                if sent {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Готово") { dismiss() }
                            .accessibilityInputLabels(A11y.Spoken.done)
                    }
                } else {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Отказ") { dismiss() }
                            .accessibilityInputLabels(A11y.Spoken.cancel)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            Task { await send() }
                        } label: {
                            if sending { ProgressView() } else { Text(SafetyText.send) }
                        }
                        .disabled(reason == nil || sending)
                        .accessibilityLabel(SafetyText.send)
                        .accessibilityInputLabels(A11y.Spoken.send)
                    }
                }
            }
            // A sent report is not taken back by a swipe that lands half-way.
            .interactiveDismissDisabled(sending)
        }
    }

    private func send() async {
        guard let reason, !sending else { return }
        sending = true
        failure = nil
        defer { sending = false }
        do {
            try await SafetyAPI.report(subject, reason: reason, detail: detail)
            sent = true
            AccessibilityNotification.Announcement(SafetyText.sent).post()
        } catch {
            failure = UserMessage.text(for: error)
        }
    }
}
