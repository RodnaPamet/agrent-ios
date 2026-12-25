import SwiftUI

/// A field under its name, as «Нова задача»'s: a filled one no longer shows
/// its prompt. The field itself carries the name to VoiceOver.
struct StockTextField: View {
    let label: String
    @Binding var text: String
    let example: String

    init(_ label: String, text: Binding<String>, example: String) {
        self.label = label
        _text = text
        self.example = example
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.secondaryText)
                .accessibilityHidden(true)
            TextField(label, text: $text, prompt: .fieldPrompt(example), axis: .vertical)
                .promptRoom(example)
                // With a prompt of its own a growing field loses its title:
                // VoiceOver read only the example, never what the field is.
                .accessibilityLabel(label)
        }
    }
}

/// A quiet line inside a box.
struct StockFormNote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Palette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The same, for what will go wrong unless something is changed.
struct StockFormWarning: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.footnote)
            .foregroundStyle(Palette.warning)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Why it was not saved, or that nobody knows and what to do about it.
struct StockWriteFailureRow: View {
    let failure: StockWriteFailure
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                // Beside the icon «Сървърът» was cut to «Сървъръ-т» at the
                // largest size; the box's heading already says what this is.
                if typeSize.isAccessibilitySize {
                    Text(failure.message)
                } else {
                    Label(failure.message,
                          systemImage: failure.isUnknown ? "questionmark.circle" : "exclamationmark.triangle")
                }
            }
            .foregroundStyle(Palette.error)
            .fixedSize(horizontal: false, vertical: true)
            if failure.isUnknown {
                StockFormNote(StockWriteFailure.unknownNote)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension StockWriteFailure {
    /// True because the retry carries the same key: the server answers it
    /// with the first try's result.
    static let unknownNote = "Може вече да е записано. Натиснете „Опитай пак“: няма да се запише втори път."
}
