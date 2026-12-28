import SwiftUI

/// One personal conversation (#593): the messages, the composer, and a
/// request's «Приеми» / «Откажи».
///
/// Borrows Борса's conversation where it can — ChatKit's engine and bubbles,
/// the same scroll and older-page rules — and leaves out what a listing's
/// thread has and this does not: role, close, block.
///
/// ── NOT FIRED ──
///
/// Built, wired, and never sent. Opening this screen marks the conversation
/// read, which the other person can see; answering a request is final.
/// Nothing here is tapped against production from development.
struct DirectConversationView: View {
    @State private var store: DirectConversationStore
    private let title: String

    @State private var confirmingDecline = false
    @State private var reporting: ReportSubject?
    @State private var openPhoto: ChatPhotoSubject?
    @State private var openLink: InAppPage?
    @State private var editing: DirectMessage?
    @State private var choosingPhoto = false
    @State private var confirmingBlock = false
    @State private var flags = FeatureFlags.shared

    @Environment(\.scenePhase) private var scenePhase
    @Environment(BottomChrome.self) private var chrome: BottomChrome?
    @Environment(AppRouter.self) private var router: AppRouter?
    @Environment(\.routedSurface) private var surface
    @Environment(\.preparedMessage) private var prepared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(conversationID: String, title: String?) {
        _store = State(initialValue: DirectConversationStore(conversationID: conversationID, title: title))
        self.title = DirectWords.name(title ?? WaitingMessages.shared.name(of: conversationID))
    }

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .inlineTitle(shownTitle)
        .pageBackground()
        .toolbar {
            if blockable != nil {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        SafetyMenuItems(report: nil, block: { confirmingBlock = true })
                    } label: {
                        Label("Действия", systemImage: "ellipsis.circle")
                    }
                    .accessibilityLabel("Действия")
                    .accessibilityInputLabels(A11y.spokenNames("Действия", "Actions"))
                }
            }
        }
        .personBlockConfirmation(isPresented: $confirmingBlock, userID: blockable)
        .sheet(item: $reporting, content: ReportSheet.init)
        .sheet(item: $openPhoto) { ChatPhotoViewer(subject: $0, photos: store.photos) }
        .sheet(item: $openLink) { InAppBrowser(url: $0.url).ignoresSafeArea() }
        .sheet(item: $editing) { message in
            ChatEditSheet(original: message.body ?? "") { await store.edit(message, to: $0) }
        }
        .onChange(of: covered) { _, over in
            store.chat.covered = over
            if !over { Task { await store.chat.uncovered() } }
        }
        .writeFeedback(store.sendFeedback)
        .onAppear { if prepared != nil { store.keepsWithoutSignal = false } }
        .onAppear { if let text = prepared?.take(over: store.draft) { store.draft = text } }
        .onChange(of: store.sendFeedback) { _, feedback in prepared?.heard(feedback) }
        .onAppear { UsageEvents.shared.screen(.directConversation) }
        .task(id: scenePhase == .active) {
            guard scenePhase == .active else { return }
            await store.run()
        }
        // A message in THIS conversation, said by the live stream (#605).
        .onReceive(NotificationCenter.default.publisher(for: LiveUpdates.frameNotification)) { note in
            guard let frame = note.object as? LiveUpdates.Frame, frame.kind == .dm,
                  frame.id == store.conversationID else { return }
            Task { await store.refresh() }
        }
        // The page read next shows it where the server put it, and takes it
        // off the phone's list (`WaitingMessages.opened`).
        .onChange(of: store.sentCount) { before, now in
            if now > before { Task { await store.refresh() } }
        }
        .onChange(of: store.nowWaiting?.id) {
            guard let entry = store.nowWaiting else { return }
            AccessibilityNotification.Announcement(entry.status).post()
        }
        // Said, because the field was free long ago. And the conversation may
        // have closed since it was read.
        .onChange(of: store.handedBack) { before, now in
            guard now.count > before.count, let why = now.last else { return }
            AccessibilityNotification.Announcement(why).post()
            Task { await store.refresh() }
        }
        .onChange(of: store.unavailable) { _, unavailable in
            guard unavailable else { return }
            AccessibilityNotification.Announcement(ConversationAvailability.title).post()
        }
        .alert("Да откажете ли разговора?", isPresented: $confirmingDecline) {
            Button("Откажи разговора", role: .destructive) { Task { await store.respond(accept: false) } }
            Button("Отказ", role: .cancel) {}
        } message: {
            Text("Това е окончателно. Същият човек няма да може да ви пише отново.")
        }
    }

    /// One of this screen's own sheets, the assistant, or a sheet of the
    /// app's over the bar hides the messages (`ChatEngine.covered`).
    private var covered: Bool {
        reporting != nil || openPhoto != nil || openLink != nil || editing != nil || choosingPhoto
            || chrome?.isCovered == true || router?.covers(surface) == true
    }

    /// Who this is with: the server's name for them once the page is read
    /// (agri-saas #3772), until then the one the inbox row or push carried.
    /// The navigation title, so VoiceOver reads it on arrival.
    private var shownTitle: String { store.page?.counterparty?.label ?? title }

    /// The other person, once they have written and while blocking is on.
    private var blockable: String? {
        guard flags.isOn(SafetyAPI.blockFlag) else { return nil }
        return store.page?.counterpartUserID
    }

    @ViewBuilder
    private var content: some View {
        if store.unavailable {
            if store.waiting.isEmpty {
                EmptyState(ConversationAvailability.title, icon: "lock", message: ConversationAvailability.message)
            } else {
                // What I wrote and did not go is still mine to discard.
                waitingAlone(ConversationAvailability.message, icon: "lock")
            }
        } else if store.conversation != nil {
            messageList
                .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        } else if let failure = store.loadFailure, store.writesUnread || !store.waiting.isEmpty {
            waitingAlone(
                store.chat.loadUnanswered ? "\(failure) Съобщенията ще се покажат, когато има връзка." : failure,
                icon: store.chat.loadUnanswered ? "wifi.slash" : "exclamationmark.circle")
                .safeAreaInset(edge: .bottom, spacing: 0) { if store.mayCompose { footer } }
        } else if let failure = store.loadFailure {
            ErrorState(message: failure) { await store.refresh() }
        } else {
            ProgressView("Зареждане…").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Messages

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    olderControl
                    if store.messages.isEmpty, store.waiting.isEmpty {
                        RefusalNote(
                            text: store.mayCompose && store.state == .request
                                ? DirectWords.firstMessageNote
                                : "Все още няма съобщения.",
                            icon: "bubble.left.and.bubble.right"
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.top, 24)
                    }
                    ForEach(store.messages) { message in
                        VStack(alignment: .trailing, spacing: 4) {
                            bubble(message)
                            if let receipt = store.receipt(under: message) {
                                Text(receipt.text())
                                    .font(.caption)
                                    .foregroundStyle(Palette.secondaryText)
                            }
                        }
                        .id(message.id)
                    }
                    waitingMessages
                    notice
                    Color.clear.frame(height: 0).id(Self.end)
                }
                .padding(.horizontal)
                .padding(.vertical, 12)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: store.messages.last?.id) { old, new in
                guard new != nil else { return }
                scrollToEnd(proxy, animated: old != nil)
            }
            .onChange(of: store.waiting.count) { old, new in
                if new > old { scrollToEnd(proxy, animated: true) }
            }
            .onChange(of: store.state) { scrollToEnd(proxy, animated: true) }
        }
    }

    private var waitingMessages: some View {
        ForEach(store.waiting) { entry in
            WaitingMessageView(entry: entry, answering: store.answered(by: entry), unkept: store.waitingUnkept,
                               retry: { store.resend(entry) }, delete: { store.delete(entry) })
        }
    }

    /// The conversation with nothing of it to show but what I wrote and has
    /// not gone (#145).
    private func waitingAlone(_ why: String, icon: String) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                RefusalNote(text: why, icon: icon)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                waitingMessages
            }
            .padding(.horizontal)
            .padding(.vertical, 12)
        }
        .defaultScrollAnchor(store.unavailable ? .top : .bottom)
        .scrollDismissesKeyboard(.interactively)
    }

    /// No «Премахни» in the first version (owner, 2026-11-13).
    /// «Сигнализирай» on the other person's live messages. Each action is
    /// worked out before the view: nil is what hides it.
    private func bubble(_ message: DirectMessage) -> some View {
        let open = store.isAccepted && !message.deleted
        let report: (() -> Void)? = message.mine || message.deleted
            ? nil : { reporting = .directMessage(message.id) }
        let react: ((String) -> Void)? = open
            ? { emoji in Task { await store.react(to: message, with: emoji) } } : nil
        let answer: (() -> Void)? = open ? { reply(to: message) } : nil
        let edit: (() -> Void)? = store.mayEdit(message) ? { editing = message } : nil
        return MessageBubble(
            message: message, mayRetract: false, onRetract: {}, onReport: report,
            photos: store.photos,
            onOpenPhoto: {
                openPhoto = ChatPhotoSubject(
                    id: message.id, from: message.speaker.caption(name: message.displayName))
            },
            onReact: react, onReply: answer, onEdit: edit,
            onOpenLink: { openLink = InAppPage(url: $0) })
    }

    /// Said, because the quote appears above the field, away from the
    /// message VoiceOver is on.
    private func reply(to message: DirectMessage) {
        store.reply(to: message)
        guard let quote = store.replyTo?.asQuote else { return }
        AccessibilityNotification.Announcement(quote.spoken).post()
    }

    private static let end = "direct-conversation-end"

    private func scrollToEnd(_ proxy: ScrollViewProxy, animated: Bool) {
        if animated && !reduceMotion {
            withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(Self.end, anchor: .bottom) }
        } else {
            proxy.scrollTo(Self.end, anchor: .bottom)
        }
    }

    /// Where the request stands, as the conversation's last line, like
    /// Борса's closed and blocked notes: a state, never red.
    @ViewBuilder
    private var notice: some View {
        if let text = noticeText {
            RefusalNote(text: text, icon: store.state == .declined ? "hand.raised" : "person.badge.clock")
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var noticeText: String? {
        if store.state == .declined { return DirectWords.declinedNote }
        if store.awaitingMyAnswer { return DirectWords.requestNote }
        if store.waitingForAnswer { return DirectWords.waitingNote }
        return nil
    }

    @ViewBuilder
    private var olderControl: some View {
        if store.conversation?.canLoadOlder == true {
            VStack(alignment: .leading, spacing: 6) {
                if store.loadingOlder {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Зареждане…").font(.footnote).foregroundStyle(Palette.secondaryText)
                    }
                } else {
                    Button("Зареди по-стари съобщения") { Task { await store.loadOlder() } }
                        .frame(minHeight: 44)
                }
                if let failure = store.olderFailure {
                    Text(failure)
                        .font(.footnote)
                        .foregroundStyle(Palette.error)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let failure = store.actionFailure {
                Text(failure)
                    .font(.footnote)
                    .foregroundStyle(Palette.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if store.awaitingMyAnswer {
                answerButtons
            } else if store.mayCompose {
                if let quote = store.replyTo?.asQuote {
                    ChatQuoteBar(quote: quote, disabled: store.sending) { store.reply(to: nil) }
                }
                if let photo = store.photo {
                    ChatPhotoPreview(photo: photo, sending: store.sending) { store.photo = nil }
                } else if let failure = store.photoFailure {
                    Text(failure)
                        .font(.footnote)
                        .foregroundStyle(Palette.error)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ChatComposer(draft: $store.draft, sending: store.sending, canSend: store.canSend,
                             sendFailure: store.sendFailure) {
                    if store.isAccepted {
                        ChatPhotoButton(disabled: store.sending, preparing: $store.preparingPhoto, covering: $choosingPhoto,
                                        take: { store.attach($0) },
                                        refuse: { store.photoFailure = $0 })
                    }
                } send: {
                    await store.send()
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidBar(hairline: .top)
    }

    /// Accepting opens the conversation at once; declining asks first,
    /// because it is final.
    private var answerButtons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { accept; decline }
            VStack(alignment: .leading, spacing: 8) { accept; decline }
        }
        .disabled(store.acting)
    }

    private var accept: some View {
        Button("Приеми") { Task { await store.respond(accept: true) } }
            .prominentButton()
            .accessibilityInputLabels(A11y.spokenNames("Приеми", "Accept"))
    }

    private var decline: some View {
        Button("Откажи", role: .destructive) { confirmingDecline = true }
            .frame(minHeight: 44)
            .accessibilityInputLabels(A11y.spokenNames("Откажи", "Decline"))
    }
}
