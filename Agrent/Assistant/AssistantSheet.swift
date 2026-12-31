import SwiftUI

/// The assistant's conversation (#483), over the screen it was opened from.
///
/// ── The whole height (owner, 2026-12-26) ──
///
/// It opened on half the screen. There the keyboard moved the sheet, and once
/// it had gone the bar with the question stood under the title, cut in half,
/// with the page behind showing through. A conversation needs the room.
///
/// It opens a page the person asked for (#909), and fills a form for them to
/// check. A link INSIDE the answer's text stays text: a web page path opens
/// nothing here.
struct AssistantSheet: View {
    let store: AssistantStore
    let context: AssistantPageContext?
    /// A prepared entry the person chose to open: the launcher closes this
    /// sheet and opens «Нов запис» with it (#483 phase 2).
    var open: (PreparedEntry) -> Void = { _ in }
    /// A question the app wrote from the farm's facts waits for the second
    /// answer (`AssistantFarmDataAsk`), asked here in the intro's place.
    var asksFarmData = false
    /// The check before sending could not read the answer: tried again here.
    var checkAgain: (() -> Void)? = nil
    /// Where a file sent to the app waits (#911), when this opened for one.
    var incoming: IncomingFiles? = nil
    /// «Разговор» asked for from outside the app (#913), for the same sheet.
    var call: ConversationCall? = nil
    /// No question is asked from here (`PastConversationSheet`).
    var onlyToRead = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingSoilGuide = false
    @State private var showingSettings = false
    /// «Минали разговори», behind ≡ (owner, 2026-12-27).
    @State private var showingPast = false
    @State private var webPage: OpenedWebPage?
    /// An expense asked for by name (agri-saas #3927).
    @State private var openedCost: OpenedCost?
    /// The file on the paperclip (#911).
    @State private var attachment = AttachmentStore()
    /// Speaking instead of typing (#912).
    private var dictation: VoiceDictation { talk.dictation }
    /// Hands-free: it listens again after each answer (#913). The farm's, for
    /// the farm's conversation, so that it goes on over a page an answer opens.
    @Environment(VoiceConversation.self) private var farmTalk: VoiceConversation?
    @Environment(AssistantStore.self) private var farmStore: AssistantStore?
    /// For a conversation of the sheet's own: it ends with the sheet.
    @State private var ownTalk = VoiceConversation()
    /// The question that was spoken, until its answer is read (#913).
    @State private var spokenTurn: UUID?
    /// The question whose conversation something over it ended (`speakBack`).
    @State private var coveredTurn: UUID?
    @State private var people = CurrentUserStore.shared
    @State private var consent = AIConsent.shared
    /// Counted up to put the keyboard away (`ComposerField.letsGo`).
    @State private var keyboardAway = 0
    /// The router is closing the chat to show a page: the answer goes on.
    @State private var leavingForPage = false
    /// The turn whose page waits for a form the person has open.
    @State private var held: UUID?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppRouter.self) private var router: AppRouter?

    /// Asked first (#852): until the person agrees to send AI requests to
    /// the provider, the question stands in the conversation's place.
    var body: some View {
        AIConsentGate(settings: offersSettings ? $showingSettings : nil) { conversation }
            // Turned on or off there: the microphone and the voice follow at once.
            .sheet(isPresented: $showingSettings, onDismiss: { Task { await checkVoice() } }) { AssistantSettingsSheet() }
            .modifier(ConversationDriver(conversation: talk, store: store, isActive: !isFarms, page: { context }))
    }

    /// `MainTabView` moves that one on, and this sheet its own.
    private var isFarms: Bool { farmTalk != nil && farmStore === store }
    private var talk: VoiceConversation { isFarms ? farmTalk ?? ownTalk : ownTalk }

    private var offersSettings: Bool {
        AssistantSettingsSheet.isOffered(flagOn: FeatureFlags.shared.isOn(VoiceAPI.flag), person: people.user)
    }

    /// Not while a question the app wrote waits for its answer: it would be
    /// asked in the old conversation.
    ///
    /// Not for a mechanisator (#915): one from a role they had before cannot be
    /// gone on with here, and the server begins a new one. «Профил» has them.
    private var offersPast: Bool { FeatureFlags.shared.isOn(AssistantMemoryAPI.flag) && !asksFarmData && !isOperator }

    private var isOperator: Bool { BottomTabsStore.shared.isOperator }

    private var conversation: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        if store.earlierLeftOut {
                            Text(AssistantText.earlierLeftOut)
                                .font(.footnote)
                                .foregroundStyle(Palette.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if store.turns.isEmpty, asksFarmData {
                            AssistantFarmDataAsk(checkAgain: checkAgain)
                        } else if store.turns.isEmpty, attachment.attached == nil {
                            AssistantWelcome(hasCosts: person.hasCosts, isOperator: isOperator, ask: Self.maySend(consent) ? { question in
                                store.draft = question
                                ask()
                            } : nil)
                        }
                        ForEach(store.turns) { turn in
                            AssistantTurnView(turn: turn, store: store, follow: follow, open: open,
                                              openPage: { openPage($0, from: turn.id) }, held: held == turn.id,
                                              reply: replying(to: turn),
                                              onSaved: { store.markSaved($0) }, onForm: { coverTalk() })
                                .padding(.top, 12)
                                .id(turn.id)
                        }
                        if attachment.attached != nil || attachment.refusal != nil {
                            AttachmentRow(store: attachment).id(Self.attachmentID)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                }
                // Scrolling is reading: at the largest text sizes the
                // keyboard left two lines of an answer, and what it prepared
                // (#905) was under it. The question being typed stays.
                .scrollDismissesKeyboard(.immediately)
                .onChange(of: store.turns) {
                    guard let last = store.turns.last else { return }
                    show(last, in: proxy)
                }
                // What it prepared is what comes next, so the keyboard goes
                // out of its way. Watched on its own: an answer changes the
                // turns several times in one frame, and SwiftUI does not call
                // `onChange` for every one. The one it left out was this one.
                .onChange(of: prepared) {
                    guard prepared != nil, let last = store.turns.last else { return }
                    keyboardAway += 1
                    show(last, in: proxy)
                }
                .onChange(of: attachment.attached?.phase) { showAttachment(in: proxy) }
                .onChange(of: attachment.refusal) { showAttachment(in: proxy) }
                // Pages to choose from are a tap, not a sentence: at the
                // largest text the keyboard covered every one of them.
                .onChange(of: choosing) {
                    guard choosing != nil else { return }
                    keyboardAway += 1
                }
                // Asked for by name, so opened at once — while the chat is on
                // screen. One the person has closed keeps the button only.
                .onChange(of: store.pageToOpen) {
                    guard let page = store.pageToOpen, let turn = store.turns.last else { return }
                    store.pageTaken()
                    // Among the old ones they are choosing: the button stays.
                    // And in a conversation, which says «докоснете „Запази“» of
                    // the card that is here.
                    let reader = router.map { AssistantReader.current($0) } ?? AssistantReader()
                    if Self.opensByItself(page, for: reader, choosingAPast: showingPast),
                       !(talk.on && store.hasPrepared) { openPage(page, from: turn.id) }
                }
                // Brought back over a page for what was prepared: it is there.
                .task {
                    if talk.on, store.hasPrepared, let last = store.turns.last { show(last, in: proxy) }
                }
            }
            .pageBackground()
            .safeAreaInset(edge: .bottom, spacing: 0) { composer }
            .task(id: incoming?.waiting?.id) {
                switch incoming?.take() {
                // Never read for a mechanisator (#915): no form takes it.
                case .success? where isOperator: attachment.refuse(AttachmentText.nothingToDo)
                case .success(let file)?: await attachment.take(file, words: store.draft, person: person)
                case .failure(let refusal)?: attachment.refuse(refusal.message)
                case nil: break
                }
            }
            #if DEBUG
            .task {
                guard UITestSeam.attachesAPhoto, attachment.attached == nil else { return }
                let paper = UIGraphicsImageRenderer(size: CGSize(width: 60, height: 80)).image { context in
                    UIColor.white.setFill()
                    context.fill(CGRect(x: 0, y: 0, width: 60, height: 80))
                }
                if let file = AttachedFile.photo(paper) { await attachment.take(file, words: "", person: person) }
            }
            #endif
            .sheet(item: Bindable(attachment).opened, onDismiss: attachment.formClosed) { form in
                if let file = attachment.attached?.file {
                    AttachedFormSheet(form: form, file: file, onSaved: attachment.markSaved)
                }
            }
            .inlineTitle(AssistantText.title)
            .toolbar {
                // In the header, not the lower left as elsewhere: that corner
                // is the conversation's, and the disc stood on its words.
                // One group, so ≡ is always to its right (owner, 2026-12-27).
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button(FloatingCornerButton.close, systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly)
                        .accessibilityInputLabels(A11y.spokenNames(FloatingCornerButton.close, "Close"))
                    if offersPast {
                        Button(AssistantMemoryText.conversationsTitle, systemImage: "line.3.horizontal") { showingPast = true }
                            .labelStyle(.iconOnly)
                            .accessibilityInputLabels(A11y.spokenNames(AssistantMemoryText.conversationsTitle, "Разговори",
                                                                       "Past conversations"))
                    }
                }
                BarActions([offersSettings ? AssistantSettingsSheet.gear($showingSettings) : nil])
                // A fresh conversation: the next question no longer follows
                // the ones on screen (#507). The server keeps them all. A «+»,
                // last, as on every screen (#846), so the gear beside it is not
                // put behind «⋯». Always there (owner, 2026-12-27): it was
                // only once something had been asked, and nobody found it.
                ScreenAction(title: AssistantText.newConversation,
                             spoken: A11y.spokenNames(AssistantText.newConversation, "New conversation"),
                             disabled: store.turns.isEmpty || onlyToRead) {
                    AnswerSpeaker.shared.stop()
                    store.newConversation()
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Palette.Surface.page)
        .sheet(isPresented: $showingSoilGuide) {
            // A sheet's root to the router (#714): a notification tapped while
            // the guide is up opens on it.
            SoilGuideView().environment(\.routedSurface, nil).environment(\.sheetStack, true)
        }
        .sheet(isPresented: $showingPast) { PastConversationsList(store: store) }
        .sheet(item: $webPage) { FarmWebPage(title: $0.title, page: $0.page) }
        .sheet(isPresented: Bindable(dictation).asking) { VoiceConsentSheet { Task { await dictation.agreed() } } }
        .task {
            await checkVoice()
            if call?.take() == true { await talk.startForCall() }
            // Asked for with the chat closed, and shown only over it.
            if isFarms, talk.on, let page = store.pageToOpen, let turn = store.turns.last {
                store.pageTaken()
                openPage(page, from: turn.id)
            }
        }
        .confirmationDialog(VoiceText.farmOffTitle, isPresented: Bindable(dictation).askingFarm, titleVisibility: .visible) {
            Button(VoiceText.farmOn) { Task { await dictation.enableForFarm() } }
            Button(VoiceText.notNow, role: .cancel) {}
        } message: { Text(VoiceText.farmNote) }
        // The answer is whole, or there is none: a spoken question hears it.
        .onChange(of: store.asking) { _, asking in
            if asking {
                // Ended before the answer, a conversation's question still hears it.
                if talk.on { spokenTurn = store.turns.last?.id }
            } else if talk.on { spokenTurn = nil } else { speakBack() }
        }
        .sheet(isPresented: Bindable(talk).asking) { VoiceConsentSheet { Task { await talk.start() } } }
        // Wiped by hand: what is typed next was not spoken.
        .onChange(of: store.draft) { _, draft in if draft.isEmpty { _ = dictation.takeDictated() } }
        // Once for the sheet: a card that has just been saved is gone by then.
        .writeFeedback(OneTapSaves.shared.feedback)
        .onChange(of: OneTapSaves.shared.saved) { before, now in
            if now.count > before.count { AccessibilityNotification.Announcement(AssistantText.saved).post() }
        }
        .onChange(of: dictation.phase) { _, phase in
            if phase == .recording { AnswerSpeaker.shared.stop() }
        }
        // Nothing is listened to from the background, nor after the chat closed.
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { talk.end(); dictation.cancel(); AnswerSpeaker.shared.stop() }
        }
        .onDisappear {
            // Closed for a page, the farm's conversation goes on over it. One of
            // the sheet's own has nowhere to go: its answer is heard to the end.
            if leavingForPage, !isFarms { talk.leave() }
            talk.chatClosed(forPage: leavingForPage && isFarms)
            if !talk.on { dictation.cancel() }
            // Closed for a page it opened, it finishes what it was saying.
            if !leavingForPage { AnswerSpeaker.shared.stop() }
        }
        .sheet(item: $openedCost) { CostEditByHand(recordID: $0.id) }
        // Whatever covers the conversation: the answer is heard to its end, and nobody is listened to under it.
        .onChange(of: isCovered) { _, covered in
            if covered { coverTalk() }
        }
        .onAppear {
            leavingForPage = false
            held = nil
            talk.chatOpened(from: context)
            store.cameBack()
        }
        // Put away by the person. Closed for a page, it goes on answering.
        .onDisappear { if !leavingForPage { store.stop() } }
        // A link or a notification closes it to show where it leads (#714) —
        // its own links and pages too. The conversation stays in the store,
        // and ✨ says «Назад към разговора».
        .closesForRoutes {
            leavingForPage = true
            store.leftForPage()
        }
    }

    private func checkVoice() async {
        await dictation.check(flagOn: FeatureFlags.shared.isOn(VoiceAPI.flag),
                              mayManage: people.user?.permissions?.canAdmin == true, talking: { talk.on })
        // Before the voice is stopped: its end would open the microphone.
        talk.voiceChecked()
        AnswerSpeaker.shared.offer(dictation.speaks)
    }

    /// A page the answer opens (#909), through the router as `follow` does.
    /// Never over a form: the router waits for that, and the turn says so.
    private func openPage(_ target: AssistantScreenTarget, from turn: UUID) {
        if let web = target.web, let page = FarmWebAddress.page(web, farm: FarmPath.openSlug) {
            // Over the conversation: it belongs to no tab of the app.
            webPage = OpenedWebPage(title: target.label, page: page)
            return
        }
        guard let router, target.unavailable(for: .current(router)) == nil,
              let opening = target.opening(onOneScreen: router.onOneScreen) else { return }
        if case .cost(let id) = opening {
            openedCost = OpenedCost(id: id)
            return
        }
        if router.waitsForAForm { held = turn }
        router.open(opening, params: target.params)
    }

    /// A link the person tapped: its screen, or the one record it names,
    /// opened as a notification's link opens it.
    ///
    /// Through the router, which closes this sheet first — and any sheet
    /// under it that is not the link's own screen — and shows the link once
    /// they have gone (#714). Closed here instead, the sheet would still be
    /// on its way down while the link's screen was presented: a second
    /// presentation in flight, which is what the router's wait avoids.
    private func follow(_ link: AssistantLink) {
        if Self.opensSoilGuide(link) {
            // Over the conversation, like a prepared expense: the person
            // reads the topic and comes back to the answer. No router needed.
            showingSoilGuide = true
            return
        }
        guard let router else { return }
        if let surface = link.surface, router.bar.contains(surface) || router.menu.contains(surface) {
            router.open(surface: surface)
        } else if let screen = link.screen(inFarm: FarmPath.openSlug) {
            router.open(screen)
        }
    }

    /// «Почва» — an answer drawn from the soil guide links its web page; the
    /// phone has the same guide under «Знания» and opens that instead.
    static func opensSoilGuide(_ link: AssistantLink) -> Bool {
        link.page == SoilGuideAPI.webPage
    }

    /// The links this phone can follow from here: a screen on the bar or in
    /// the menu — «Задачи» is only there since #714, and the router opens a
    /// menu screen as the menu does — or a record it has a screen for, or
    /// the soil guide (opened over the sheet).
    static func followable(_ links: [AssistantLink], bar: [AppSurface], menu: [AppSurface] = [],
                           farm: String?) -> [AssistantLink] {
        links.filter { link in
            if let surface = link.surface { return bar.contains(surface) || menu.contains(surface) }
            return link.screen(inFarm: farm) != nil || opensSoilGuide(link)
        }
    }

    /// The question at the top with its answer under it, so an answer is read
    /// from its beginning and does not run away while it is written; or the
    /// first button to what it prepared. The button in
    /// the middle, with some of the answer over it and the note under it: at
    /// the largest sizes the note alone fills the screen, and a promotion or
    /// a warning can stand under it at any size. A one-tap card is read before
    /// it is saved, and at those sizes is taller than the screen: from its top.
    private func show(_ turn: AssistantStore.Turn, in proxy: ScrollViewProxy) {
        withAnimation {
            proxy.scrollTo(turn.id, anchor: .top)
            // Not there for somebody who may not write: the question stands.
            if let first = turn.prepared.first {
                let isRead = typeSize.isAccessibilitySize && OneTap(first.proposal) != nil
                proxy.scrollTo(AssistantTurnView.preparedID(first.id), anchor: isRead ? .top : .center)
            }
        }
    }

    /// The last turn, when its answer offers pages or answers to choose from.
    private var choosing: UUID? {
        store.turns.last.flatMap { $0.choices.isEmpty && $0.replies.isEmpty ? nil : $0.id }
    }

    /// The first form of the last turn, when its answer came with any.
    private var prepared: UUID? { store.turns.last?.prepared.first?.id }

    /// Sent, and the keyboard goes: what comes next is to be read.
    private func ask() {
        AnswerSpeaker.shared.stop()
        let spoken = dictation.takeDictated()
        store.send(context: context)
        spokenTurn = spoken ? store.turns.last?.id : nil
        keyboardAway += 1
    }

    /// Only the last question still waits for an answer.
    private func replying(to turn: AssistantStore.Turn) -> ((String) -> Void)? {
        guard !store.asking, turn.id == store.turns.last?.id else { return nil }
        return { reply($0) }
    }

    /// A tapped answer is asked as it is written; what was begun by hand stays.
    private func reply(_ words: String) {
        AnswerSpeaker.shared.stop()
        store.send(spoken: words, context: context)
        keyboardAway += 1
    }

    /// Something went up over the conversation. An answer still on its way is
    /// spoken all the same when it comes (`speakBack`).
    private func coverTalk() {
        if talk.on, store.asking { coveredTurn = store.turns.last?.id }
        talk.leave()
    }

    /// Reads the answer to a question that was spoken, once, where the farm has
    /// the AI voice on. VoiceOver has a voice of its own and reads the same
    /// words. A conversation says every answer, so one is said also when the page
    /// it opened has just ended the conversation. Ended by «Край», it is not.
    private func speakBack() {
        guard let turn = store.turns.last, turn.id == spokenTurn else { return }
        spokenTurn = nil
        guard turn.id == coveredTurn || AnswerSpeaker.speaksBack && !UIAccessibility.isVoiceOverRunning,
              VoiceConsent.shared.givenToVoice, let text = turn.aloud else { return }
        AnswerSpeaker.shared.speak(text, for: turn.id)
    }

    private var isCovered: Bool {
        openedCost != nil || webPage != nil || showingSoilGuide || showingSettings || showingPast || attachment.opened != nil
    }

    @ViewBuilder
    private var composer: some View {
        if let why = Self.insteadOfTheComposer(otherFarm: store.otherFarm, onlyToRead: onlyToRead) {
            Text(why)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .solidBar(hairline: .top)
        } else {
            AssistantComposer(draft: Bindable(store).draft, canSend: store.canSend, answering: store.asking,
                              letsGo: keyboardAway, send: ask, stop: store.stopByPerson,
                              attach: isOperator ? nil : attach, dictation: dictation, conversation: talk)
        }
    }

    /// A page the answer names opens without a tap: one this person can be
    /// shown, unless they are choosing among their past conversations.
    static func opensByItself(_ page: AssistantScreenTarget, for reader: AssistantReader, choosingAPast: Bool) -> Bool {
        !choosingAPast && page.unavailable(for: reader) == nil
            && (page.web != nil || page.opening(onOneScreen: reader.onOneScreen) != nil)
    }

    /// What stands where the question is typed, when none can be asked here: it
    /// would begin a new conversation under the old words. One that is only
    /// read promises no other way to go on with it.
    static func insteadOfTheComposer(otherFarm: String?, onlyToRead: Bool) -> String? {
        onlyToRead ? AssistantText.onlyToRead : otherFarm.map(AssistantText.otherFarm)
    }

    /// The suggested questions are the app's own words and are answered from
    /// the farm's records, so they wait for both answers.
    static func maySend(_ consent: AIConsent) -> Bool { !consent.needsConsent && consent.farmDataOn }

    private static let attachmentID = "attachment"

    /// The file's own row, once there is something to say about it.
    private func showAttachment(in proxy: ScrollViewProxy) {
        guard attachment.attached != nil || attachment.refusal != nil else { return }
        withAnimation { proxy.scrollTo(Self.attachmentID, anchor: .top) }
    }

    /// What decides which forms an attached file can go to.
    private var person: AttachedFile.Person {
        let surfaces = (router?.bar ?? []) + (router?.menu ?? [])
        return .init(mayWrite: people.user?.mayWrite ?? false, hasCosts: surfaces.contains(.calculator), hasStock: surfaces.contains(.inventory),
                     hasPlantHints: FeatureFlags.shared.isOn(PhotoHintAPI.flag))
    }

    private var attach: AttachmentButton {
        AttachmentButton { file in
            keyboardAway += 1
            Task { await attachment.take(file, words: store.draft, person: person) }
        } refuse: {
            attachment.refuse($0)
        }
    }
}

/// One question and what came of it.
private struct AssistantTurnView: View {
    let turn: AssistantStore.Turn
    let store: AssistantStore
    let follow: (AssistantLink) -> Void
    let open: (PreparedEntry) -> Void
    let openPage: (AssistantScreenTarget) -> Void
    /// Its page waits for a form the person has open.
    let held: Bool
    /// Asks with one of the answers offered. nil once the talk went on.
    let reply: ((String) -> Void)?
    /// The form that was saved, by its own id: an answer can hold several.
    let onSaved: (UUID) -> Void
    /// A form or a document went up over the conversation.
    let onForm: () -> Void
    @State private var people = CurrentUserStore.shared
    @Environment(AppRouter.self) private var router: AppRouter?
    /// A prepared expense the person chose to open. Over the conversation,
    /// not instead of it: unlike «Нов запис» it belongs to no tab, and the
    /// person may want to ask the next thing once it is saved.
    @State private var costReview: PreparedCost?
    /// A prepared delivery, over the conversation too (#905).
    @State private var delivery: PreparedDelivery?
    /// Whose delivery is up, for when it goes: by then `delivery` is nil.
    @State private var openedDelivery: UUID?
    /// One of the daily forms (#907), over the conversation as well.
    @State private var opened: PreparedForm?
    /// The simple ones, saved from here (owner, 2026-12-26).
    @State private var oneTap = OneTapSaves.shared

    /// The button to a prepared record inside a turn, to scroll to.
    static func preparedID(_ form: UUID) -> String { "prepared-\(form.uuidString)" }

    var body: some View {
        content
            .onChange(of: opened != nil || delivery != nil || costReview != nil) { _, up in if up { onForm() } }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            // The question, on the right, as a sent message is.
            Text(turn.question)
                .font(.body)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Palette.Chip.neutralFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.leading, 48)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("Вие: \(turn.question)")

            switch turn.phase {
            case .working(let status):
                AssistantStatus(text: status)
            case .streaming(let text):
                // Provisional (#587): drawn as it arrives, replaced by the
                // whole answer. VoiceOver hears that it is being written and
                // reads the answer once, when it is whole, not each sentence.
                VStack(alignment: .leading, spacing: 12) {
                    AssistantAnswerView(text: text)
                    AssistantStatus(text: nil)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(AssistantText.writing)
            case .answered(let text, let links, let note, _, let promotions, let documents):
                // Paragraphs, lists and tables as blocks (owner, 2026-11-01:
                // tables reached the screen as rows of «|»). VoiceOver hears
                // the words, never the Markdown marks.
                AssistantAnswerView(text: text)
                ForEach(AssistantSheet.followable(links, bar: router?.bar ?? [], menu: router?.menu ?? [],
                                                  farm: FarmPath.openSlug),
                        id: \.self) { link in
                    AssistantActionRow(title: link.label, icon: link.surface?.icon ?? "arrow.up.forward.square") { follow(link) }
                }
                // The page it opened, to go back to, or the few it asks
                // about (#909).
                ForEach((turn.open.map { [$0] } ?? []) + turn.choices, id: \.self, content: page)
                if let reply, !turn.replies.isEmpty { AssistantReplies(replies: turn.replies, onPick: reply) }
                if held {
                    Label(AssistantText.waitsForAForm, systemImage: "hourglass")
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // The prepared records: the usual forms, filled, for the
                // person to check and save, each with its own button and its
                // own «Записано» (#907). Only for someone who may save it, and
                // only drafts this phone has a form for.
                ForEach(turn.prepared.filter { $0.proposal.mayBeShown(to: people.user) }) { prepared($0) }
                // A ДНЕВНИК offered as a download (#661, owner 2026-11-17):
                // made when tapped, from what is recorded. It needs no write
                // right but the export's (agri-saas #3877).
                ForEach(documents.filter { !$0.isExport || people.user?.mayExport ?? true }, id: \.self) { document in
                    AssistantDocumentButton(document: document, onShown: onForm)
                }
                ReadAloudButton(turn: turn)
                if let note {
                    Label(note, systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(Palette.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // Under the advice and apart from it, each its own block
                // marked «Промоция» (#508). Not a proposal: nothing opens a
                // form from it.
                ForEach(promotions) { promotion in
                    AssistantPromotionView(promotion: promotion)
                }
            case .unanswered(let sentence):
                Label(sentence, systemImage: "info.circle")
                    .font(.subheadline)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // With no crops passed it reads them itself, as from «Документи».
        .sheet(item: $costReview) { cost in
            InvoiceReviewView(form: cost.form, crops: [], onSaved: { onSaved(cost.id) })
        }
        .sheet(item: $delivery) {
            if let openedDelivery { store.closeDelivery(for: openedDelivery) }
        } content: { delivery in
            StockReceiptView(form: delivery.form, onSaved: { onSaved(delivery.id) })
        }
        .sheet(item: $opened) { form in
            PreparedFormSheet(proposal: form.proposal) { onSaved(form.id) }
        }
    }

    /// A page to open, or why it cannot be: a button that did nothing would
    /// say neither.
    @ViewBuilder
    private func page(_ target: AssistantScreenTarget) -> some View {
        if let router, let why = target.unavailable(for: .current(router)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(target.label).font(.subheadline.weight(.medium))
                Text(why).font(.footnote)
            }
            .foregroundStyle(Palette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
        } else if let router, target.opening != nil || target.web != nil {
            AssistantActionRow(title: target.label, icon: "arrow.up.forward.square") { openPage(target) }
            if ScreenAsk.leavesOut(target, onOneScreen: router.onOneScreen) {
                Text(AssistantText.filterLeftOut)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// One thing the answer prepared: «Нов запис» (owner, 2026-10-31), an
    /// expense (owner, 2026-11-20), a delivery (#905) or a daily form (#907)
    /// — or, once it is saved, that it is.
    @ViewBuilder
    private func prepared(_ form: PreparedForm) -> some View {
        let entry = form.proposal.entry()
        let cost = form.proposal.costReview()
        if store.waiting.contains(form.id), entry != nil {
            Label(AssistantText.waiting, systemImage: "tray.and.arrow.up")
                .font(.subheadline)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
        } else if store.saved.contains(form.id) || oneTap.saved.contains(form.id) {
            saved(form)
        } else if let entry {
            preparedButton(form.id, AssistantText.openEntry, icon: "square.and.pencil", spoken: "Нов запис",
                           note: AssistantText.preparedNote) {
                open(PreparedEntry(id: form.id, draft: entry))
            }
        } else if let cost {
            let source = form.id.uuidString
            let unanswered = InvoiceForms.shared.unanswered(from: source)
            preparedButton(form.id, AssistantText.openCost, icon: "eurosign.circle", spoken: "Разход",
                           note: unanswered == nil ? AssistantText.preparedCostNote : AssistantText.costUnknown,
                           warns: unanswered != nil) {
                costReview = PreparedCost(id: form.id, form: unanswered
                    ?? InvoiceForm(cost, source: source, nonce: source))
            }
        } else if let receipt = form.proposal.delivery {
            let unknown = store.deliveryIsUnknown(form.id)
            preparedButton(form.id, AssistantText.openDelivery, icon: AppSurface.inventory.icon, spoken: "Доставка",
                           note: unknown ? AssistantText.deliveryUnknown : AssistantText.preparedDeliveryNote,
                           warns: unknown) {
                openedDelivery = form.id
                delivery = PreparedDelivery(id: form.id, form: store.deliveryForm(for: form.id, fields: receipt))
            }
        } else if let action = OneTap(form.proposal) {
            OneTapCard(form: form, action: action) { opened = form }
                .id(Self.preparedID(form.id))
        } else if let card = PreparedFormCard(form.proposal) {
            preparedButton(form.id, card.title, icon: card.icon, spoken: card.spoken, note: card.note) {
                opened = form
            }
        }
    }

    /// «Записано» — and which one, when the answer prepared several: three
    /// lines saying the same word would not tell what is still to be saved.
    private func saved(_ form: PreparedForm) -> some View {
        let name = turn.prepared.count > 1 ? PreparedFormCard.name(form.proposal) : nil
        let words = PreparedFormCard.isSent(form.proposal)
            ? name.map(AssistantText.sent(_:)) ?? AssistantText.sent
            : name.map(AssistantText.saved(_:)) ?? AssistantText.saved
        return Label(words, systemImage: "checkmark.circle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Palette.success)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
    }

    private func preparedButton(_ id: UUID, _ title: String, icon: String, spoken: String, note: String,
                                warns: Bool = false, action: @escaping () -> Void) -> some View {
        AssistantActionRow(title: title, icon: icon, note: note, warns: warns,
                           spoken: A11y.spokenNames(title, spoken), action: action)
            .id(Self.preparedID(id))
    }
}

/// A prepared entry on its way into «Нов запис», under the id of the form
/// it is: saved, its place says «Записано», or that it waits.
struct PreparedEntry: Identifiable {
    let id: UUID
    let draft: TreatmentDraft
}

/// A page of the website, over the conversation (#910).
private struct OpenedWebPage: Identifiable {
    let title: String
    let page: String
    var id: String { page }
}

private struct OpenedCost: Identifiable {
    let id: String
}

private struct PreparedCost: Identifiable {
    let id: UUID
    let form: InvoiceForm
}

private struct PreparedDelivery: Identifiable {
    let id: UUID
    let form: StockReceiptForm
}

/// The model's answer as the sheet shows it: its inline Markdown (bold, a
/// list's words) kept, its links kept as their words. A link here would be
/// a web page path, which opens nothing in the app; phase 2 brings the
/// screens it means.
enum AssistantRendering {
    static func answer(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible)
        guard var rendered = try? AttributedString(markdown: text, options: options) else {
            return AttributedString(text)
        }
        for run in rendered.runs where run.link != nil {
            rendered[run.range].link = nil
        }
        return rendered
    }
}

extension AssistantStore.Turn {
    /// What is said of it: the answer with its note, or why there is none.
    var aloud: String? {
        switch phase {
        case .answered(let text, _, let note, _, _, _): SpokenAnswer.text(text, note: note)
        case .unanswered(let why): SpokenAnswer.text(why)
        case .working, .streaming: nil
        }
    }
}

/// «Прочети на глас» under an answer, where the farm has the AI voice on.
private struct ReadAloudButton: View {
    let turn: AssistantStore.Turn
    @State private var speaker = AnswerSpeaker.shared
    @State private var consent = VoiceConsent.shared
    @State private var asking = false

    private var reading: Bool { speaker.speaking == turn.id }

    var body: some View {
        if speaker.offered, let text = turn.aloud {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    if reading { speaker.stop() } else if consent.givenToVoice { speaker.speak(text, for: turn.id) } else { asking = true }
                } label: {
                    Label(reading ? VoiceText.stopReading : VoiceText.readAloud, systemImage: reading ? "stop.circle" : "speaker.wave.2")
                        .font(.footnote)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityInputLabels(reading
                    ? A11y.spokenNames(VoiceText.stopReading, "Спри", "Stop reading")
                    : A11y.spokenNames(VoiceText.readAloud, "Прочети", "Read aloud"))
                if let failure = speaker.failure, failure.turn == turn.id {
                    Text(failure.text)
                        .font(.footnote)
                        .foregroundStyle(Palette.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // The answer's text goes to Google: agreed to first, once.
            .sheet(isPresented: $asking) { VoiceConsentSheet { speaker.speak(text, for: turn.id) } }
        }
    }
}
