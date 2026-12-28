import SwiftUI

/// The conversation over a page (#913): what it is doing now, and the way out of
/// it. In the place of «Назад към разговора», which its words are while it goes on.
///
/// It does not step aside while the page scrolls, as ✨ does: an open microphone
/// is always shown.
struct ConversationStrip: View {
    let conversation: VoiceConversation
    let answering: Bool
    /// Back to the chat. Nil over a page that would lose what was typed in it.
    var open: (() -> Void)?

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    private var phase: VoiceConversation.Phase { conversation.phase(answering: answering) }

    var body: some View {
        HStack(spacing: 8) {
            if conversation.on {
                state(phase.words, icon: phase.icon, name: voiceOver ? phase.name : phase.words)
                if voiceOver || phase.hasAction {
                    ConversationAction(conversation: conversation, phase: phase, labelled: false)
                }
                button(VoiceText.endConversation, spoken: ["Край", "End"]) { conversation.end() }
            } else if let why = conversation.trouble {
                state(why, icon: "info.circle")
                button("Затвори", spoken: ["Затвори", "Close"]) { conversation.putAway() }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(Palette.Field.fill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Palette.Gold.fill, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        // Chrome over a page: a long press shows its words large.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .background(ConversationSign(conversation: conversation))
        .accessibilityElement(children: .contain)
        .accessibilityAction(.magicTap) { conversation.act() }
    }

    @ViewBuilder
    private func state(_ words: String, icon: String, name: String? = nil) -> some View {
        let label = ConversationState(words: words, icon: icon)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        if let open {
            Button(action: open) { label.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel(name ?? words)
                .accessibilityHint(VoiceText.backToChatHint)
                .accessibilityInputLabels(A11y.spokenNames(AssistantText.backToChat, "Разговор", "Conversation"))
                .accessibilityShowsLargeContentViewer { Label(words, systemImage: icon) }
        } else {
            label
                .accessibilityLabel(name ?? words)
                .accessibilityShowsLargeContentViewer { Label(words, systemImage: icon) }
        }
    }

    private func button(_ title: String, spoken: [String], action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Palette.Field.text)
                .padding(.horizontal, 16)
                .frame(minHeight: 56)
                .background(Palette.Chip.neutralFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityInputLabels(A11y.spokenNames(title, spoken[0], spoken[1]))
        .accessibilityShowsLargeContentViewer { Text(title) }
    }
}

/// The strip under a page of the website, which covers the chat.
struct ConversationUnderPage: View {
    let conversation: VoiceConversation
    let store: AssistantStore

    var body: some View {
        if conversation.showsOutside {
            ConversationStrip(conversation: conversation, answering: store.asking)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
        }
    }
}

/// The sign and the words of what it is doing.
struct ConversationState: View {
    let words: String
    let icon: String
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title2)
                .symbolEffect(.variableColor.iterative, isActive: !still)
                .foregroundStyle(Palette.Gold.text)
                .frame(width: 32)
                .accessibilityHidden(true)
            Text(words)
                .font(.headline)
                .foregroundStyle(Palette.Field.text)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The gold button: «Готово» while it listens, «Прекъсни» while it speaks.
///
/// Beside VoiceOver it is «Микрофон» all along: a name that changed under the
/// person's finger would be read aloud, into the microphone it has just opened.
struct ConversationAction: View {
    let conversation: VoiceConversation
    let phase: VoiceConversation.Phase
    let labelled: Bool
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        Button { conversation.act() } label: {
            label
                .font(.headline)
                .foregroundStyle(Palette.onAccent)
                .frame(maxWidth: labelled ? .infinity : nil, minHeight: 56)
                .frame(minWidth: 56)
                .background(Palette.Gold.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityInputLabels(A11y.spokenNames(title, english))
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: icon) }
    }

    @ViewBuilder
    private var label: some View {
        if labelled { Label(title, systemImage: icon) } else { Image(systemName: icon) }
    }

    private var title: String {
        if voiceOver { return VoiceText.microphone }
        return switch phase {
        case .listening: VoiceText.done
        case .speaking: VoiceText.interrupt
        case .waiting, .thinking, .soon: VoiceText.microphone
        }
    }

    private var english: String {
        switch phase {
        case .listening: "Done"
        case .speaking: "Interrupt"
        case .waiting, .thinking, .soon: "Microphone"
        }
    }

    private var icon: String { phase == .listening ? "checkmark" : "mic" }
}

extension VoiceConversation.Phase {
    var icon: String {
        switch self {
        case .listening: "waveform"
        case .thinking: "ellipsis"
        case .speaking: "speaker.wave.2"
        case .waiting: "mic.slash"
        case .soon: "ear"
        }
    }

    /// For VoiceOver: the same before the microphone opens and while it is open,
    /// so that the change is not read aloud into it.
    var name: String { self == .listening || self == .soon ? VoiceText.afterTheTone : words }

    /// There is something to do now besides ending it.
    var hasAction: Bool { self != .thinking && self != .soon }

    var words: String {
        switch self {
        case .listening: VoiceText.listening
        case .thinking: VoiceText.thinking
        case .speaking: VoiceText.speakingNow
        case .waiting: VoiceText.notListening
        case .soon: VoiceText.soon
        }
    }
}

// MARK: - Whether it can be seen

/// Marks where the strip is drawn, for `isSeen`.
private struct ConversationSign: UIViewRepresentable {
    let conversation: VoiceConversation

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        conversation.signs.add(view)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}

extension VoiceConversation {
    /// The strip is on the screen the person is looking at: a form, a picker or
    /// another sheet over it hides it. A menu or a question in the middle of the
    /// screen does not.
    var isSeen: Bool {
        guard let front = PresentedSheets.front() else { return false }
        return signs.allObjects.contains { $0.window != nil && $0.isDescendant(of: front.view) }
    }
}

extension PresentedSheets {
    /// The controller of the topmost sheet, or the app's own when there is none.
    static func front() -> UIViewController? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        guard var front = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController else { return nil }
        while let next = sheet(over: front) { front = next }
        return front
    }

    private static func sheet(over controller: UIViewController) -> UIViewController? {
        var toVisit = [controller]
        while let visited = toVisit.popLast() {
            if let shown = visited.presentedViewController, !shown.isBeingDismissed, covers(shown) { return shown }
            toVisit.append(contentsOf: visited.children)
        }
        return nil
    }

    private static func covers(_ controller: UIViewController) -> Bool {
        if let alert = controller as? UIAlertController { return alert.preferredStyle == .actionSheet }
        switch controller.modalPresentationStyle {
        case .popover, .custom, .none: return false
        default: return true
        }
    }
}
