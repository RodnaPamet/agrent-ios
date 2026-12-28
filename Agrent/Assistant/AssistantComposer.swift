import SwiftUI

/// The question's bar (owner, 2026-12-26: «smooth and professional»): one
/// rounded field with the paperclip and the send button inside it. One line
/// high until more is written, five at most.
struct AssistantComposer: View {
    @Binding var draft: String
    let canSend: Bool
    let answering: Bool
    /// Changed when something above needs the keyboard's room.
    let letsGo: Int
    let send: () -> Void
    let stop: () -> Void
    /// nil for a mechanisator: a file becomes a record, and they write none (#915).
    let attach: AttachmentButton?
    let dictation: VoiceDictation
    let conversation: VoiceConversation

    @FocusState private var focused: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VoiceNotice(dictation: dictation)
            if let why = conversation.ended {
                Label(why, systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .onAppear { AccessibilityNotification.Announcement(why).post() }
            }
            Group {
                if conversation.on {
                    ConversationBar(conversation: conversation, answering: answering)
                } else if dictation.busy { VoiceBar(dictation: dictation) } else { bar }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            // The tap is on the background, which only the padding exposes: taps
            // on the text still place the cursor.
            .background {
                RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                    .fill(Palette.Field.fill)
                    .onTapGesture { focused = !dictation.busy && !conversation.on }
            }
            .overlay {
                RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                    .strokeBorder(focused || dictation.busy || conversation.on ? Palette.accent : Palette.Field.edge, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .animation(.easeOut(duration: 0.15), value: focused)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(Palette.Surface.page)
        .onChange(of: dictation.heard) {
            // A conversation asks for itself (`ConversationDriver`).
            guard !conversation.on, let words = dictation.takeHeard() else { return }
            let goes = VoiceDictation.goesByItself(over: draft)
            draft = VoiceDictation.joined(draft, words)
            if goes { send() }
        }
    }

    private var bar: some View {
        // At the largest text sizes two buttons beside the field leave it a
        // word wide: there they go under it.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: 0))
        let prompt = SoftHyphens.display(AssistantText.prompt)
        return layout {
            if !typeSize.isAccessibilitySize { attach }
            TextField("Въпрос", text: $draft, prompt: .fieldPrompt(prompt), axis: .vertical)
                .promptRoom(prompt, atMost: 5)
                .foregroundStyle(Palette.Field.text)
                .focused($focused)
                .onChange(of: letsGo) { focused = false }
                .padding(.vertical, 12)
                .padding(.horizontal, typeSize.isAccessibilitySize ? 16 : 0)
                // The paper clip is the room before the words, where there is one.
                .padding(.leading, attach == nil && !typeSize.isAccessibilitySize ? 14 : 0)
                .accessibilityLabel("Въпрос")
            HStack(spacing: 0) {
                if typeSize.isAccessibilitySize {
                    attach
                    Spacer()
                }
                if dictation.offered, !answering {
                    // A conversation begins on an empty field: words begun by hand wait for the hand.
                    if !canSend, VoiceConversation.isOffered(dictation: dictation) { talk }
                    microphone
                }
                // With a microphone there, nothing written leaves nothing to send.
                if !dictation.offered || answering || canSend { action }
            }
        }
    }

    private var microphone: some View {
        Button {
            focused = false
            Task { await dictation.speak() }
        } label: {
            Label(VoiceText.speak, systemImage: "mic")
                .labelStyle(.iconOnly)
                .font(.title3)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityInputLabels(A11y.spokenNames(VoiceText.speak, "Микрофон", "Dictate"))
    }

    private var talk: some View {
        Button {
            focused = false
            Task { await conversation.start() }
        } label: {
            Label(VoiceText.converse, systemImage: "waveform.badge.mic")
                .labelStyle(.iconOnly)
                .font(.title3)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityHint("Агрент слуша отново след всеки отговор. С VoiceOver говорете след сигнала.")
        .accessibilityInputLabels(A11y.spokenNames(VoiceText.converse, "Разговор", "Conversation"))
    }

    private static let radius: CGFloat = 26

    private var action: some View {
        Button(action: answering ? stop : send) {
            Image(systemName: answering ? "stop.fill" : "arrow.up")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(answering || canSend ? AnyShapeStyle(Palette.onAccent) : AnyShapeStyle(Palette.secondaryText))
                .frame(width: 34, height: 34)
                .background(answering || canSend ? Palette.Gold.fill : AnyShapeStyle(Palette.Chip.neutralFill), in: Circle())
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .disabled(!answering && !canSend)
        .animation(.easeOut(duration: 0.15), value: canSend)
        .accessibilityLabel(answering ? AssistantText.stop : AssistantText.ask)
        .accessibilityInputLabels(answering
            ? A11y.spokenNames(AssistantText.stop, "Стоп", "Stop")
            : A11y.spokenNames(AssistantText.ask, "Изпрати", "Ask"))
    }
}
