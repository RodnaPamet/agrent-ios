import SwiftUI

/// New words for a message already sent (agri-saas #3859).
///
/// A sheet of its own rather than the composer: the field may hold a message
/// not sent yet, and one that changes what it does under the same arrow is
/// how an answer ends up written over an old message.
struct ChatEditSheet: View {
    let original: String
    /// Saves, and answers nil, or what went wrong in words.
    let save: (String) async -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var saving = false
    @State private var failure: String?

    init(original: String, save: @escaping (String) async -> String?) {
        self.original = original
        self.save = save
        _text = State(initialValue: original)
    }

    /// The words to save, or nil: none, too many, or the same ones.
    private var changed: String? {
        guard case .sendable(let words) = MessageBody.validate(text), words != original else { return nil }
        return words
    }

    var body: some View {
        NavigationStack {
            PageForm {
                Section {
                    TextField("Съобщение", text: $text, prompt: .fieldPrompt("Напишете съобщение…"), axis: .vertical)
                        .lineLimit(3...12)
                        .disabled(saving)
                } footer: {
                    SectionFooter("Другата страна ще види, че съобщението е редактирано.")
                }
                if let counter = ChatPolicy.counter(for: text) {
                    Section {
                        Text(counter.over ? "\(counter.text) — съобщението е твърде дълго" : counter.text)
                            .font(.footnote)
                            .foregroundStyle(counter.over ? Palette.error : Palette.secondaryText)
                            .accessibilityLabel(counter.over
                                ? "\(counter.spoken). Съобщението е твърде дълго."
                                : counter.spoken)
                    }
                }
                if let failure {
                    Section {
                        Text(failure)
                            .foregroundStyle(Palette.error)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .inlineTitle("Редактиране")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отказ") { dismiss() }
                        .disabled(saving)
                        .accessibilityInputLabels(A11y.Spoken.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if saving { ProgressView() } else { Text("Запази") }
                    }
                    .disabled(changed == nil || saving)
                    .accessibilityLabel("Запази")
                    .accessibilityInputLabels(A11y.Spoken.save)
                }
            }
            // A swipe does not throw away words already changed.
            .interactiveDismissDisabled(saving || text != original)
        }
    }

    private func submit() async {
        guard let words = changed, !saving else { return }
        saving = true
        failure = nil
        defer { saving = false }
        failure = await save(words)
        if failure == nil { dismiss() }
    }
}

/// The message being answered, above the field, until it is sent or let go.
struct ChatQuoteBar: View {
    let quote: ChatQuote
    let disabled: Bool
    let clear: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: quote.heading)
                    .font(.footnote.weight(.semibold))
                Text(verbatim: quote.text)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
            }
            .lineLimit(1)
            .padding(.leading, 8)
            .overlay(alignment: .leading) { Capsule().fill(Palette.accentDeep).frame(width: 2) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(quote.spoken)
            Spacer(minLength: 0)
            Button(action: clear) {
                Label(ChatWords.clearQuote, systemImage: "xmark.circle.fill")
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .disabled(disabled)
            .accessibilityLabel(ChatWords.clearQuote)
            .accessibilityInputLabels(A11y.Spoken.clearQuote)
        }
    }
}
