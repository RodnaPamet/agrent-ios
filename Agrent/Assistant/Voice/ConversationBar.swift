import SwiftUI

/// The question's bar while it is a conversation: what it is doing now, in words
/// and a sign, and one large button for each thing the person can do. Large,
/// because the hand on it is in a glove or on a wheel that has just stopped.
struct ConversationBar: View {
    let conversation: VoiceConversation
    let answering: Bool

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    private var phase: VoiceConversation.Phase { conversation.phase(answering: answering) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ConversationState(words: phase.words, icon: phase.icon)
                .accessibilityLabel(voiceOver ? phase.name : phase.words)
            AdaptiveRow(spacing: 10) {
                Button { conversation.end() } label: {
                    Label(VoiceText.endConversation, systemImage: "xmark")
                        .font(.headline)
                        .foregroundStyle(Palette.Field.text)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(Palette.Chip.neutralFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityInputLabels(A11y.spokenNames(VoiceText.endConversation, "Край", "End"))
                // Beside VoiceOver it stays, so that its place is not lost.
                if voiceOver || phase.hasAction {
                    ConversationAction(conversation: conversation, phase: phase, labelled: true)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ConversationSign(conversation: conversation))
        .accessibilityElement(children: .contain)
        .accessibilityAction(.magicTap) { conversation.act() }
    }
}
