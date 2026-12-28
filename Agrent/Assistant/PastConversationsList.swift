import SwiftUI

/// «Минали разговори» from the assistant itself, behind ≡ beside «Затвори»
/// (owner, 2026-12-27). The same conversations as in «Какво помни Агрент»,
/// where they were the only way in: Админ, Профил, and down the page.
///
/// A chosen one takes the place of the one on screen, in the same sheet, and
/// the next question continues it. The one that was there is not lost: the
/// server keeps every exchange, and it is in this list.
struct PastConversationsList: View {
    let store: AssistantStore

    @State private var past = PastConversationsStore()
    /// The one being read. A later tap wins, and leaving opens none.
    @State private var opening: String?
    @State private var refusal: String?
    /// Swiped away here, unless brought back.
    @State private var forgotten: Set<String> = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            content
                .pageBackground()
                .inlineTitle(AssistantMemoryText.conversationsTitle)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if let gone = past.undoable {
                        ForgottenBar(sentence: AssistantMemoryText.forgotten(gone)) {
                            forgotten.remove(gone.id)
                            past.undo()
                        }
                    }
                }
                .floatingClose { dismiss() }
        }
        .task { await past.load() }
        .onDisappear {
            opening = nil
            past.flush()
            // Deleted, it cannot be continued: what is asked next is new.
            if let current = store.conversationId, forgotten.contains(current) { store.newConversation() }
        }
        .alert(AssistantMemoryText.notForgotten, isPresented: Binding { past.failure != nil } set: { if !$0 { past.failure = nil } },
               presenting: past.failure) { _ in
            Button("Затвори", role: .cancel) { past.failure = nil }
        } message: { Text($0) }
        .closesForRoutes()
    }

    @ViewBuilder
    private var content: some View {
        switch past.state {
        case .loading:
            ProgressView("Зареждане…").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ErrorState(message: message) { await past.load() }
        case .loaded where past.items.isEmpty:
            EmptyState(AssistantMemoryText.noConversationsTitle, icon: "bubble.left.and.bubble.right",
                       message: AssistantMemoryText.noConversationsMessage)
        case .loaded:
            List {
                if let refusal {
                    Section {
                        Text(refusal)
                            .font(.subheadline)
                            .foregroundStyle(Palette.error)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .pageRow()
                }
                Section {
                    ForEach(past.items) { conversation in
                        Button { open(conversation) } label: {
                            PastConversationRow(conversation: conversation, isOpen: conversation.id == store.conversationId,
                                                isOpening: conversation.id == opening)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(AssistantMemoryText.openHint(onlyToRead: false))
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            ForgetButton {
                                if opening == conversation.id { opening = nil }
                                forgotten.insert(conversation.id)
                                past.forgetSaying(conversation)
                            }
                        }
                    }
                } footer: {
                    SectionFooter(AssistantMemoryText.swipeToDelete)
                }
                .pageRow()
            }
            .listStyle(.insetGrouped)
            .pageBackground()
            .refreshable { await PullToRefresh.bounded { await past.load() } }
        }
    }

    private func open(_ conversation: AssistantMemoryAPI.Conversation) {
        // As it is, with its buttons and an answer still coming: the stored
        // one has neither.
        guard conversation.id != store.conversationId else { return dismiss() }
        opening = conversation.id
        refusal = nil
        Task {
            do {
                let read = try await AssistantMemoryAPI.pastConversation(conversation.id)
                guard opening == conversation.id else { return }
                AnswerSpeaker.shared.stop()
                store.resume(read)
                dismiss()
            } catch {
                guard opening == conversation.id else { return }
                opening = nil
                let said = UserMessage.text(for: error)
                refusal = said
                AccessibilityNotification.Announcement(said).post()
                // Deleted meanwhile, from the website say: its row goes too.
                if case APIClient.APIError.http(404, _, _, _, _) = error { past.replace(conversation.id) { _ in nil } }
            }
        }
    }
}

/// The person's first question, then when and how long. A tap opens it to
/// read and continue (#525).
struct PastConversationRow: View {
    let conversation: AssistantMemoryAPI.Conversation
    /// The one on screen behind the list.
    var isOpen = false
    var isOpening = false

    var body: some View {
        let opening = conversation.opening.map { "«\($0)»" } ?? AssistantMemoryText.noOpening
        let turns = Plural.bg(conversation.turns, "реплика", "реплики")
        let when = conversation.lastTurnAt.map { BgDate.rowDay($0) }
        let farm = AssistantMemoryAPI.Farm.elsewhere(conversation.farm).map(AssistantText.fromFarm)
        let state = isOpening ? "Зареждане…" : isOpen ? AssistantText.openNow : nil
        VStack(alignment: .leading, spacing: 4) {
            Text(opening)
                .font(.body)
                .foregroundStyle(conversation.opening == nil ? Palette.secondaryText : .primary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            MetaRow {
                if let when {
                    Text(when)
                    MetaSeparator()
                }
                Text(turns)
            }
            .font(.footnote)
            .foregroundStyle(Palette.secondaryText)
            ForEach([farm, state].compactMap { $0 }, id: \.self) {
                Text($0)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(A11y.sentence([opening, when, turns, farm, state]))
    }
}

/// «Изтрий» on a swiped point or conversation.
struct ForgetButton: View {
    let action: () -> Void

    var body: some View {
        Button(role: .destructive, action: action) {
            Label(TreatmentRemoval.actionTitle, systemImage: "trash")
        }
        .accessibilityInputLabels(A11y.Spoken.deleteTreatment)
    }
}

extension ForgettableList {
    /// Swiped (VoiceOver lists it among the row's actions): gone from the
    /// list, said with the way back, and forgotten when the window closes,
    /// longer under VoiceOver or Switch Control. No question first, unlike a
    /// register record: one remembered sentence or one chat is not a record
    /// anyone must keep, and «Отмени» is there for five seconds.
    func forgetSaying(_ item: Item) {
        let assisted = UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning
        forget(item, window: assisted ? TreatmentRemoval.assistedWindow : nil)
        var said = AttributedString(AssistantMemoryText.forgottenAnnouncement)
        said.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(said).post()
    }
}

/// What has just been deleted, with the way back.
struct ForgottenBar: View {
    let sentence: String
    let undo: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(sentence)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Button(TreatmentRemoval.undoTitle, action: undo)
                .fontWeight(.semibold)
                .accessibilityInputLabels(A11y.Spoken.undo)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidBar(hairline: .top)
    }
}
