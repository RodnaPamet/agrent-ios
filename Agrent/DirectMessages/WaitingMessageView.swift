import SwiftUI

/// A message still on the phone, at the end of its conversation: my bubble,
/// and under it that it is on its way or waits for signal, or why it did not go.
struct WaitingMessageView: View {
    let entry: WaitingMessages.Entry
    /// The message it answers, if the conversation has it (`Entry.message`).
    var answering: DirectMessage?
    /// It could not be written down (`WaitingMessages.isUnkept`).
    var unkept = false
    let retry: () -> Void
    let delete: () -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            MessageBubble(message: entry.message(answering: answering), mayRetract: false, onRetract: {})
            Label(entry.status, systemImage: icon)
                .font(.footnote)
                .foregroundStyle(failed ? Palette.error : Palette.secondaryText)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            // Its words are not kept (`KeptMessages`), but that it answers
            // something is the person's own doing, and goes with it.
            if entry.replyToID != nil, entry.replyTo == nil, answering == nil {
                note("В отговор на съобщение от разговора.")
            }
            if unkept, entry.state != .sent {
                note("Не можа да се запази на телефона. Ако затворите Agrent, ще се изгуби.")
            }
            if entry.mayDelete {
                HStack(spacing: 20) {
                    if failed {
                        Button(ChatWords.resend, action: retry)
                            .frame(minHeight: 44)
                            .accessibilityInputLabels(A11y.Spoken.resendMessage)
                    }
                    Button(entry.mayHaveArrived ? ChatWords.forgetWaiting : ChatWords.deleteWaiting, role: .destructive, action: delete)
                        .frame(minHeight: 44)
                        .accessibilityInputLabels(entry.mayHaveArrived
                            ? A11y.Spoken.forgetWaiting : A11y.Spoken.deleteWaiting)
                }
                .font(.footnote)
                .buttonStyle(.borderless)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Palette.secondaryText)
            .multilineTextAlignment(.trailing)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 2)
    }

    private var icon: String {
        switch entry.state {
        case .failed: "exclamationmark.circle"
        case .sent: "checkmark"
        case .waiting, .sending: "clock"
        }
    }

    private var failed: Bool {
        if case .failed = entry.state { return true }
        return false
    }
}
