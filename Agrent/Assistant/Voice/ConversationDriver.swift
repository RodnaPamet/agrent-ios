import SwiftUI

/// Moves a conversation on: what was heard is asked, the answer is said, and the
/// microphone opens after it (#913).
///
/// One for each conversation, and outside the chat for the farm's: the chat
/// closes for a page an answer opens, and what comes next came to nobody. Two of
/// them would each ask the same question.
struct ConversationDriver: ViewModifier {
    let conversation: VoiceConversation
    let store: AssistantStore
    var isActive = true
    /// The page the person is on, once the chat has closed.
    let page: @MainActor () -> AssistantPageContext?
    /// Opens the page an answer asked for with the chat closed.
    var openPage: @MainActor (AssistantScreenTarget) -> Void = { _ in }
    /// Brings the closed chat back, for what an answer prepared: its card and
    /// «Запази» are nowhere else.
    var showChat: @MainActor () -> Void = {}

    @State private var speaker = AnswerSpeaker.shared
    @Environment(\.scenePhase) private var scenePhase

    /// Where its sign has to be seen. A new place is a new count (`watch`).
    private enum Place { case none, chat, outside }
    private var place: Place {
        guard isActive, conversation.on else { return .none }
        return conversation.isWatched ? .outside : .chat
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: conversation.dictation.heard) {
                guard isActive else { return }
                conversation.ask(store, from: conversation.chatIsUp ? conversation.context : page())
            }
            .onChange(of: store.asking) { _, asking in
                guard isActive else { return }
                guard !asking else { return conversation.forgetWhy() }
                let needsChat = conversation.needsChat(store)
                conversation.answerCame(store)
                if needsChat { showChat() }
            }
            .onChange(of: speaker.speaking) { before, now in
                guard isActive else { return }
                if now != nil { conversation.startedSpeaking() } else if before != nil, !store.asking { conversation.stoppedSpeaking() }
            }
            .onChange(of: conversation.dictation.phase) { _, phase in
                if isActive { conversation.dictationFailed(phase) }
            }
            // The chat opens its own while it is up.
            .onChange(of: store.pageToOpen) {
                guard isActive, conversation.on, !conversation.chatIsUp, let target = store.pageToOpen else { return }
                openPage(target)
            }
            .onChange(of: scenePhase) { _, phase in
                if isActive, phase == .background { conversation.stopForGood() }
            }
            // Said once, however many screens draw the strip. In the chat its bar says it.
            .onChange(of: conversation.trouble) { _, why in
                if isActive, !conversation.chatIsUp, let why { AccessibilityNotification.Announcement(why).post() }
            }
            // The keyboard is over the strip.
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                if isActive { conversation.endUnseen() }
            }
            .task(id: place) { if place != .none { await watch() } }
    }

    /// Three looks in a row, for the time a sheet takes to open or close.
    private func watch() async {
        var missed = 0
        while missed < 3 {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            missed = conversation.isSeen ? 0 : missed + 1
        }
        conversation.endCovered()
    }
}

extension AppRouter {
    /// The page the person sees, for a question asked with the chat closed. None
    /// over a menu's page, as from ✨ there (`OnScreen.page`).
    var pageInSight: AssistantPageContext? {
        menuSheet == nil && menuPage == nil ? OnScreen.shared.page(over: tab) : nil
    }

    /// The page an answer asked for with the chat closed. The website's pages and
    /// an expense open over the chat, so it comes back for them and opens them
    /// itself. An answer that prepared something opens none: its card is in the
    /// chat, which comes back for it, and the page is a button there.
    func openFromConversation(_ target: AssistantScreenTarget, store: AssistantStore, farm: String? = FarmPath.openSlug) {
        guard !store.hasPrepared else { return store.pageTaken() }
        let isWeb = target.web.flatMap { FarmWebAddress.page($0, farm: farm) } != nil
        if isWeb { return openForFile(from: pageInSight) }
        guard target.unavailable(for: .current(self)) == nil, let opening = target.opening else { return store.pageTaken() }
        if case .cost = opening { return openForFile(from: pageInSight) }
        store.pageTaken()
        store.leftForPage()
        open(opening, params: target.params)
    }

    func open(_ opening: AssistantDestination.Opening, params: [String: String]) {
        switch opening {
        case .surface(let surface):
            ScreenAsk.shared.request(params, on: surface)
            open(surface: surface)
        case .route(let route): open(route)
        case .page(let page): open(page: page)
        case .cost: break // Shown over the conversation.
        }
    }
}
