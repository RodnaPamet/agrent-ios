import SwiftUI

/// The question's bar while it is a conversation: what it is doing now, in words
/// and a sign, and one large button for each thing the person can do. Large,
/// because the hand on it is in a glove or on a wheel that has just stopped.
struct ConversationBar: View {
    let conversation: VoiceConversation
    let dictation: VoiceDictation
    let answering: Bool

    @Environment(\.accessibilityReduceMotion) private var still

    private var phase: VoiceConversation.Phase { conversation.phase(answering: answering) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.title2)
                    .symbolEffect(.variableColor.iterative, isActive: !still)
                    .foregroundStyle(Palette.Gold.text)
                    .frame(width: 32)
                    .accessibilityHidden(true)
                Text(words).font(.headline).foregroundStyle(Palette.Field.text)
            }
            .accessibilityElement(children: .combine)
            AdaptiveRow(spacing: 10) {
                button(VoiceText.endConversation, icon: "xmark", spoken: ["Край", "End"]) { conversation.end() }
                switch phase {
                case .listening:
                    button(VoiceText.done, icon: "checkmark", spoken: ["Готово", "Done"], gold: true) { dictation.finish() }
                case .speaking:
                    button(VoiceText.interrupt, icon: "mic", spoken: ["Прекъсни", "Interrupt"], gold: true) { conversation.interrupt() }
                case .thinking: EmptyView()
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var icon: String {
        switch phase {
        case .listening: "waveform"
        case .thinking: "ellipsis"
        case .speaking: "speaker.wave.2"
        }
    }

    private var words: String {
        switch phase {
        case .listening: VoiceText.listening
        case .thinking: VoiceText.thinking
        case .speaking: VoiceText.speakingNow
        }
    }

    private func button(_ title: String, icon: String, spoken: [String], gold: Bool = false,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.headline)
                .foregroundStyle(gold ? Palette.onAccent : Palette.Field.text)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(gold ? AnyShapeStyle(Palette.Gold.fill) : AnyShapeStyle(Palette.Chip.neutralFill),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityInputLabels(A11y.spokenNames(title, spoken[0], spoken[1]))
    }
}
