import SwiftUI

/// A message still on the phone, at the end of its conversation: my bubble,
/// and under it that it waits for signal, or why it did not go.
struct WaitingMessageView: View {
    let entry: WaitingMessages.Entry
    let retry: () -> Void
    let delete: () -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            MessageBubble(message: entry.message, mayRetract: false, onRetract: {})
            Label(status, systemImage: failed ? "exclamationmark.circle" : "clock")
                .font(.footnote)
                .foregroundStyle(failed ? Palette.error : Palette.secondaryText)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            if entry.mayDelete {
                HStack(spacing: 20) {
                    if failed {
                        Button(ChatWords.resend, action: retry)
                            .frame(minHeight: 44)
                            .accessibilityInputLabels(A11y.Spoken.resendMessage)
                    }
                    Button(ChatWords.deleteWaiting, role: .destructive, action: delete)
                        .frame(minHeight: 44)
                        .accessibilityInputLabels(A11y.Spoken.deleteWaiting)
                }
                .font(.footnote)
                .buttonStyle(.borderless)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var failed: Bool {
        if case .failed = entry.state { return true }
        return false
    }

    private var status: String {
        switch entry.state {
        case .waiting: entry.mayHaveArrived ? "Проверява се дали е изпратено…" : ChatWords.waiting
        case .sending: "Изпраща се…"
        case .failed(let why): why
        }
    }
}
