import SwiftUI

/// The conversation before its first question: what it is for, and a few
/// questions a farmer asks, each one tap away.
struct AssistantWelcome: View {
    /// The farm keeps its costs in the app.
    let hasCosts: Bool
    /// A mechanisator: only what theirs answers about (#915).
    var isOperator = false
    /// nil while Агрент may not read the farm's records: every one of these
    /// questions is about them.
    let ask: ((String) -> Void)?

    struct Suggestion: Identifiable, Equatable {
        let question: String
        let icon: String
        var id: String { question }
    }

    static func suggestions(hasCosts: Bool, isOperator: Bool = false) -> [Suggestion] {
        if isOperator {
            return [
                .init(question: "Какви задачи имам днес?", icon: "checklist"),
                .init(question: "Какво закъснява?", icon: "clock"),
                .init(question: "Кои парцели са с повишен риск?", icon: "exclamationmark.shield"),
            ]
        }
        return [
            .init(question: "Какво е най-спешно тази седмица?", icon: "checklist"),
            hasCosts ? .init(question: "За какво похарчих най-много този сезон?", icon: "eurosign.circle") : nil,
            .init(question: "Кои парцели са с повишен риск?", icon: "exclamationmark.shield"),
            .init(question: "Каква е цената на пшеницата?", icon: "chart.line.uptrend.xyaxis"),
        ].compactMap { $0 }
    }

    private var intro: String { isOperator ? AssistantText.introForOperator : AssistantText.intro }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.title.weight(.semibold))
                    .foregroundStyle(Palette.Gold.text)
                    .accessibilityHidden(true)
                SectionTitle(SoftHyphens.display(AssistantText.welcome), font: .title2.weight(.semibold))
                    .accessibilityLabel(AssistantText.welcome)
                Text(SoftHyphens.display(intro))
                    .accessibilityLabel(intro)
                    .font(.subheadline)
                    .foregroundStyle(Palette.secondaryText)
            }
            .fixedSize(horizontal: false, vertical: true)
            if let ask {
                VStack(spacing: 8) {
                    ForEach(Self.suggestions(hasCosts: hasCosts, isOperator: isOperator)) { suggestion in
                        AssistantActionRow(title: suggestion.question, icon: suggestion.icon, trailing: "arrow.up") {
                            ask(suggestion.question)
                        }
                    }
                }
            }
        }
        .padding(.top, 12)
    }
}

/// Everything in the conversation that opens something: a suggested question,
/// a page, a prepared form. One look for all of them.
struct AssistantActionRow: View {
    let title: String
    let icon: String
    var note: String?
    /// The note is something to see to, not a description.
    var warns = false
    var trailing = "chevron.right"
    /// At work on it: a wheel in the mark's place, and no second tap.
    var busy = false
    var spoken: [String]?
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Beside words this large a mark leaves them a syllable wide.
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        Button(action: action) {
            layout {
                Image(systemName: icon)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Palette.Gold.text)
                    .frame(minWidth: 26)
                VStack(alignment: .leading, spacing: 3) {
                    // Hyphenated where the largest sizes break it; spoken as written.
                    Text(SoftHyphens.display(title))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    if let note {
                        Text(note)
                            .font(.footnote)
                            .foregroundStyle(warns ? Palette.warning : Palette.secondaryText)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if busy {
                    ProgressView()
                } else if !large {
                    Image(systemName: trailing)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.secondaryText)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(minHeight: 48)
            .background(Palette.Surface.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.Surface.edge, lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityLabel(title)
        .accessibilityHint(note ?? "")
        .accessibilityInputLabels(spoken ?? A11y.spokenNames(title))
    }
}

/// What it is doing, while it does it: the gold mark breathing beside a line
/// that says what is read.
struct AssistantStatus: View {
    let text: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .foregroundStyle(Palette.Gold.text)
                .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion)
                .accessibilityHidden(true)
            if let text {
                Text(text)
                    .foregroundStyle(Palette.secondaryText)
                    .contentTransition(.opacity)
                    .animation(.easeOut(duration: 0.2), value: text)
            }
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}
