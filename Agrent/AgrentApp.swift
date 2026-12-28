import AuthenticationServices
import SwiftUI

@main
struct AgrentApp: App {
    /// The APNs token arrives only through an application delegate (#272).
    @UIApplicationDelegateAdaptor(PushAppDelegate.self) private var pushDelegate
    @State private var auth = AuthClient()
    /// Watched for one thing here: a pending account deletion, which takes a
    /// signed-in session to the recovery screen (#281).
    @State private var me = CurrentUserStore.shared
    /// «Тема», chosen in Админ (`AppTheme`): applied once here, for the
    /// window and so every sheet it presents.
    @AppStorage(AppTheme.storageKey) private var theme: AppTheme = .automatic

    /// BEFORE ANY SCENE EXISTS, because the defect it fixes is paid by the
    /// first Bulgarian string UIKit measures — and on this app that can be
    /// the confirmation button on a write with no undo. See
    /// `BulgarianLayout`.
    init() {
        // Before everything, so a crash in the start-up below is reported
        // too. Starts nothing in a build without a DSN (#494).
        CrashReporting.start()
        // Then, before any text is laid out: Bulgarian at the head of the
        // app's language list, so every piece of text this app draws is
        // set in Bulgarian letterforms on any phone (#205). Ahead of
        // `BulgarianLayout`, so its priming measures those shapes.
        BulgarianLetterforms.install()
        BulgarianLayout.install()
        // Before any scene too: the appearance proxy styles only the bars
        // created after it is set. See `SolidChrome`.
        SolidChrome.install()
        // Before any scene, for a different reason: before the first request.
        // Purges what older builds left in Cache.db and replaces
        // `URLCache.shared` with a zero-capacity one. See `NoURLCache` (#134).
        NoURLCache.install()
        // A document preview, a generated ДНЕВНИК, a СЕУ or GPS pack and a
        // voice recording are on disk only while they are open, so at a launch
        // nothing can be reading them: whatever is there was left by an app
        // that died under it, and can name a third party or the farm's
        // producer (#684, #246). `SessionReset` clears them at a sign-out;
        // this covers a phone that was never signed out.
        PreviewFile.removeAll()
        FarmRecordAPI.removeGenerated()
        ExportsAPI.removeKept()
        VoiceNoteRecorder.removeLeftovers()
        // The app switcher's picture of a signed-in session.
        AppSwitcherCover.shared.install()
    }

    /// Which screen the app opens on.
    ///
    /// In Release, and in every debug run that was not launched with the
    /// seam's argument, this is `auth.state` and nothing else — the same
    /// expression the `switch` below has always been written against.
    ///
    /// Under `UITestSeam` it is `.signedIn`, because a runner's simulator has
    /// an empty Keychain and `AuthClient.init` therefore leaves the state at
    /// `.signedOut`. `auth` is left ALONE rather than driven into a signed-in
    /// state: `AuthClient` owns its own state machine and the seam has no
    /// business reaching into it.
    ///
    /// Изход IS special-cased, in `AuthClient.signOut`, and the reason is
    /// worth having here too. This property returns `.signedIn` for as long
    /// as the seam is on, so a sign-out changes nothing on screen — while on
    /// the owner's signed-in simulator, which is where the screenshot harness
    /// actually runs, it would have cleared a real Google session. Invisible
    /// and unrecoverable without a browser. That is the one place the seam
    /// has to reach into the auth path, and it reaches in to do LESS.
    private var openingState: AuthClient.State {
        #if DEBUG
        if UITestSeam.isActive { return .signedIn }
        #endif
        return auth.state
    }

    var body: some Scene {
        WindowGroup {
            Group {
                switch openingState {
                case .signedIn:
                    // Which farm, before any of it — see `FarmGate`.
                    FarmGate()
                case .accessKeyRequired:
                    // A new account nobody has let in: nothing until a key is
                    // spent — see `AccessKeyAPI` (agri-saas #3463).
                    AccessKeyView()
                case .ageConfirmationRequired:
                    // An account made before the 18+ rule, asked to declare
                    // while the server's flag says so — see
                    // `AgeConfirmationAPI` (agri-saas OD33).
                    AgeConfirmationView()
                case .termsPending:
                    // Nothing of a farm or a person can be read until the
                    // terms are accepted — see `TermsAPI` (#193).
                    TermsAcceptanceView()
                case .codeRequired:
                    // Apple sign-in at a farm that requires a second factor:
                    // nothing is signed in until the code is (#274).
                    SecondFactorView()
                case .deletionPending(let erasesAt):
                    // The account is frozen until the person restores it or
                    // leaves (#281).
                    DeletionPendingView(erasesAt: erasesAt)
                case .suspended(let erasesAt):
                    // A moderator's suspension: every route refuses this
                    // account, so nothing of a farm opens (#283).
                    SuspendedView(erasesAt: erasesAt)
                default:
                    SignInView()
                }
            }
            .environment(auth)
            // «Отвори с Agrent» (#911). At the root: the file can come before
            // anybody has signed in, and waits for them.
            .onOpenURL { IncomingFiles.shared.receive($0) }
            // A session opened on stored tokens learns of a pending deletion
            // from the first `/me` it reads; a sign-in decides for itself.
            // Keyed on the state too, so ANY way into `.signedIn` is checked —
            // not only a change of the field, which a path that skipped
            // `stateAfterSignIn` would never make.
            .onChange(of: auth.state == .signedIn ? me.user?.deletion : nil, initial: true) { _, deletion in
                if let deletion { auth.deletionPendingSeen(deletion) }
            }
            // A link ended in the person's Apple account ends the session
            // that was made with it (agri-saas #3881).
            .modifier(AppleCredentialWatch(auth: auth))
            // Ochre, not the system blue and emphatically not green: green on
            // the parcel map is DATA — it encodes whether a parcel is sown —
            // so an accent in that family would read as one more state.
            .tint(Palette.accent)
            // Light, dark, or the phone's own (owner, 2026-10-29). At the
            // root, which sets the window's style: a sheet follows it too.
            .preferredColorScheme(theme.colorScheme)
            // Every literal in this app is hard-coded Bulgarian, but dates
            // were formatting against the DEVICE locale, which reports en-BG
            // here — so an all-Bulgarian journal printed "11 September".
            // Same root cause as the English error strings fixed earlier, in
            // a place nobody thought to look because the numbers were already
            // right: en-BG gives European digits and separators, so only the
            // month NAMES gave it away.
            //
            // Set once at the root rather than per call site: a formatter
            // somebody forgets is exactly how this came back a second time.
            .environment(\.locale, Locale(identifier: "bg_BG"))
            // BULGARIAN LETTERFORMS ON EVERY PHONE (#205; owner, 2026-10-08).
            //
            // Since #201 the bundle's only language is `bg`, so text that
            // goes through localisation — every literal `Text("…")` — set in
            // SF Pro's Bulgarian shapes (д like a g, т like an m), while text
            // from a `String` followed the PHONE's language list. On a phone
            // that lists no Bulgarian, one screen carried both.
            //
            // `BulgarianLetterforms` (in `init`) is what fixes that everywhere,
            // sheets and alerts included. This is the explicit layer for
            // SwiftUI's text on the main screens, which holds even if the
            // system ever stops honouring the app's own language list.
            .typesettingLanguage(Locale.Language(identifier: "bg"))
        }
    }
}

/// At most five tabs, and that is a ceiling rather than a coincidence: iOS
/// collapses a sixth and everything after it into a "More" list, which buries
/// real features behind an extra tap and reads as a bug to an operator.
/// «Дом» takes the first for everyone but a mechanisator, and the person
/// chooses the other four (owner, 2026-12-03, #714; `BottomTabsStore`).
///
/// The auth gate stays in `AgrentApp` above — this type only routes.
struct MainTabView: View {
    @State private var tabs = BottomTabsStore.shared
    @State private var outbox = OutboxStore.shared
    @State private var unread = ExchangeUnreadStore.shared
    /// «Известия»'s unread count, for its badge when it is on the bar (#471).
    @State private var notifications = NotificationsStore.shared
    @State private var foreground = ForegroundReturn()
    /// Here, not shared: `FarmGate` rebuilds this view per farm, so every
    /// farm's tabs start at their roots, on «Дом» (see `AppRouter`).
    @State private var router = AppRouter(tabs: BottomTabsStore.shared)
    /// The farm's one conversation with the assistant (#909), here for the
    /// same reason as the router: every farm's starts empty, and nobody
    /// reads the last person's.
    @State private var assistant = AssistantStore()
    /// «Разговор» with it (#913), which goes on over the pages it opens.
    @State private var talk = VoiceConversation()
    /// A file sent from another app (#911).
    @State private var incoming = IncomingFiles.shared
    @State private var noPlaceForFile = false
    @State private var whyNoPlace = ""
    /// «Разговор», asked for from the Action button (#913).
    @State private var call = ConversationCall.shared
    @State private var noConversation = false
    @State private var whyNoConversation = ""
    /// A record the assistant filled over a file's sheet, opened once it has
    /// gone (as `AssistantLauncher` does over a screen).
    @State private var pendingEntry: PreparedEntry?
    @State private var entry: PreparedEntry?
    /// A tapped notification, opened once these are its farm's tabs (#368).
    @State private var inbox = PushInbox.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AuthClient.self) private var auth

    /// Борса's unread threads; «Известия»'s unread notifications (#471).
    private func badge(for surface: AppSurface) -> Int {
        switch surface {
        case .exchange: unread.count
        case .notifications: notifications.unreadCount
        default: 0
        }
    }

    private func openForFile() async {
        let asked = incoming.waiting?.id
        let offer = await AssistantAPI.offerOnceKnown()
        // Another file, or another account, came meanwhile.
        guard asked != nil, incoming.waiting?.id == asked else { return }
        if offer == .yes, !tabs.isOperator { return router.openForFile() }
        incoming.forget()
        whyNoPlace = offer == .unknown ? AttachmentText.noConnection : tabs.isOperator ? AttachmentText.nothingToDo : AttachmentText.noAssistant
        noPlaceForFile = true
    }

    private func openForCall() async {
        let asked = call.since
        let offer = await AssistantAPI.offerOnceKnown()
        guard asked != nil, call.since == asked else { return }
        if offer == .yes { return router.openForFile() }
        call.forget()
        whyNoConversation = offer == .no ? AssistantText.notForYou : AssistantText.noConnection
        noConversation = true
    }

    /// Every other role's app: the bar and its screens.
    private var tabView: some View {
        // Selection through the router (#194): a re-tap of the selected
        // tab arrives as a write of the same value, which pops it.
        TabView(selection: $router.tab) {
            ForEach(tabs.bottomTabs) { surface in
                surface.screen
                    // The root's `RoutedStack` keeps its path in the
                    // router under this surface.
                    .environment(\.routedSurface, surface)
                    .tabItem {
                        if surface == AppSurface.start {
                            // A clear icon under the gold ring (#802), so «Дом»
                            // sits on the other labels' line.
                            Label { Text(surface.label) } icon: { Image(uiImage: HomeRing.placeholder) }
                        } else {
                            Label(surface.label, systemImage: surface.icon)
                        }
                    }
                    // How many conversations have something unread
                    // (PARITY GAP 7) — THREADS, not messages; 0 draws no
                    // badge. The web has none; the owner asked for one.
                    // When Борса is not on the bar the app menu's row
                    // carries the count instead.
                    .badge(badge(for: surface))
                    .tag(surface)
            }
        }
        .onChange(of: tabs.bottomTabs) { _, bar in router.adoptBar(bar, menu: tabs.overflow) }
        // A press the bar takes and does not act on is finished by the
        // app (#305) — see `TabBarPressObserver`.
        .background {
            TabBarPressCatcher(router: router)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        // The gold «Дом» ring over the bar's middle item (owner, 2026-12-20,
        // #802), and the farm's logo in it.
        .background {
            HomeRingInstaller(bar: tabs.bottomTabs)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        .task(priority: .utility) { await FarmLogoStore.shared.load() }
        // Five quick presses on one bar button: the seed burst (owner,
        // 2026-12-19), when «Функции» has it on.
        .overlay { SeedBurstOverlay() }
        .onAppear {
            router.onBarPress = { [tabs, assistant] surface in
                SeedBurst.shared.press(surface, on: tabs.bottomTabs)
                assistant.cameBack()
            }
        }
    }

    var body: some View {
        // Built from the saved order rather than written out, so the bar
        // and the menu's overflow are two views of one list and cannot
        // disagree about what is where.
        //
        // The five-slot ceiling stays — see `AppSurface.capacity`. It is
        // enforced in the store rather than here, because the editor has
        // to know it too and a limit spelled in two places is a limit that
        // will eventually be two different numbers.
        VStack(spacing: 0) {
            OutboxBanner()
            if tabs.isOperator {
                // A MECHANISATOR's whole app is one screen (#465, owner
                // 2026-10-29): the farm's map and their tasks, no bar. The
                // menu keeps what the bar would have left over.
                MechanisatorHomeView()
                    .environment(\.routedSurface, MechanisatorHomeView.surface)
            } else {
                tabView
            }
        }
        // A route whose tab is not on the bar opens its screen as the menu
        // would (#714): a task on «Задачи», which the phone keeps in the menu.
        // Only once nothing else is up — the router closes those first, or
        // waits for a form (`AppRouter.open`). Inside `.environment(router)`,
        // which the sheet's stack needs.
        .sheet(item: $router.menuSheet) { sheet in
            sheet.surface.menuScreen(opening: sheet.route)
        }
        // And a page that is on no tab (#909), which the assistant opens by
        // name: Админ, «Машини», «Потребители».
        .sheet(item: $router.menuPage) { sheet in
            MenuPageScreen(page: sheet.page)
        }
        .sheet(item: $router.fileSheet, onDismiss: {
            entry = pendingEntry
            pendingEntry = nil
        }) { sheet in
            AssistantSheet(store: assistant, context: sheet.page, open: { prepared in
                pendingEntry = prepared
                // Before the sheet goes, so nothing under it reads as seen
                // between the two.
                router.recordFormIsUp = true
                router.fileSheet = nil
            }, incoming: incoming, call: call)
        }
        .sheet(item: $entry, onDismiss: FarmRecordAPI.removeGenerated) { entry in
            TreatmentEntryFlow(recorder: LiveTreatmentRecorder(), prefill: entry.draft,
                               onSaved: { assistant.markSaved(entry.id) },
                               onWaiting: { assistant.markWaiting(entry.id) })
        }
        .onChange(of: pendingEntry != nil || entry != nil) { _, up in router.recordFormIsUp = up }
        .alert(AttachmentText.fileFromElsewhere, isPresented: $noPlaceForFile) {
            Button("Затвори", role: .cancel) {}
        } message: {
            Text(whyNoPlace)
        }
        .onChange(of: incoming.waiting?.id, initial: true) { _, id in
            if id != nil { Task { await openForFile() } }
        }
        .alert(AssistantText.title, isPresented: $noConversation) {
            Button("Затвори", role: .cancel) {}
        } message: {
            Text(whyNoConversation)
        }
        .onChange(of: call.since, initial: true) { _, since in
            if since != nil { Task { await openForCall() } }
        }
        .environment(router)
        .environment(assistant)
        .environment(talk)
        .modifier(ConversationDriver(conversation: talk, store: assistant, page: { router.pageInSight },
                                     openPage: { router.openFromConversation($0, store: assistant) },
                                     showChat: { router.openForFile(from: router.pageInSight) }))
        // Another farm, or signed out: an answer on its way is not wanted, and
        // nobody is listened to.
        .onDisappear {
            assistant.stop()
            talk.stopForGood()
        }
        // A link to a farm's page (`/f/{handle}`) opens its screen (#536).
        // The app claims `/f/*` only once this has shipped (agri-saas, on
        // the owner's word); a link this phone has no screen for is not
        // handled here and stays the system's.
        .onOpenURL { url in
            if let handle = PublicProfileLink.handle(from: url) { router.open(.publicFarm(handle: handle)) }
        }
        // The router keeps one stack for the operator's screen, so a link
        // opens on it whatever the route's own tab would have been — and no
        // menu, so no route opens a menu screen over it.
        .onChange(of: tabs.isOperator, initial: true) { wasOperator, isOperator in
            assistant.roleChanged(wasOperator: wasOperator, isOperator: isOperator)
            if isOperator {
                router.adoptBar([MechanisatorHomeView.surface])
            } else {
                router.adoptBar(tabs.bottomTabs, menu: tabs.overflow)
            }
        }
        // `FarmGate` has opened the link's farm, or it was open already.
        // Initial too: after a farm switch, these tabs are built for the
        // link and find it waiting.
        .onChange(of: inbox.current, initial: true) { _, _ in
            guard let farm = FarmStore.shared.activeFarm?.slug,
                  let link = inbox.take(in: farm) else { return }
            router.open(AppRoute(link))
        }
        // Drained on launch and on every return to the foreground — which
        // is when a farmer who recorded something in a field has most
        // likely just found signal. Waiting for them to press a button
        // would make the queue their job rather than the app's.
        .onChange(of: scenePhase) { _, phase in
            // What the usage page has waiting goes as the app leaves the
            // screen (#493): the last chance before a pocket or a kill.
            if phase == .background {
                Task { await UsageEvents.shared.flush() }
                // No live connection from a phone in a pocket (#605).
                LiveUpdates.shared.stop()
            }
            if phase == .active {
                if auth.state == .signedIn { WaitingMessages.shared.resume() }
                // Another admin may have changed the farm's logo (#802).
                Task { await FarmLogoStore.shared.load() }
                Task {
                    await outbox.flush()
                    Task.detached { await OfflinePrefetch.warm() }
                }
                // The badge, on every return: a reply that came in while the
                // phone was in a pocket is exactly what it is for. No push
                // exists to say so sooner.
                Task { await unread.refresh() }
                Task { await ChannelUnreadStore.shared.refresh() }
                if auth.state == .signedIn { LiveUpdates.shared.start() }
                // And the notifications' count, on the same return.
                Task { await notifications.refresh() }
            }
            #if DEBUG
            // A UI test's notification, tapped on the way back (#714). Read
            // ahead of the gate below, which spends the return as it answers.
            if phase == .active, foreground.hasLeft { UITestSeam.cameBack() }
            #endif
            // Who, and with which flags, on every RETURN (owner decision
            // 2026-10-02): the only way a flag flip reaches an app that is
            // already open, since nothing polls while it is. Not the first
            // `.active` of a launch — `.task` below is already reading `/me`
            // then — and not while signed out, where there is nobody to ask
            // about. `foreground` decides which `.active` is a return.
            if foreground.isReturn(to: phase), auth.state == .signedIn {
                Task { await CurrentUserStore.shared.refresh() }
                // The farm list is read on the same return by `FarmGate`,
                // which is there in every state; the tabs are not.
            }
        }
        .task {
            // Personal messages with no signal (#145), before anything waits.
            WaitingMessages.shared.resume()
            // NOT AWAITED, and caching it was not enough.
            //
            // `/api/auth/me` was the only uncached read in the app, so on
            // a cold launch with no signal it waited out the request
            // timeout — measured at 16.0s on a real phone — and it was the
            // FIRST thing this task awaited, so everything behind it
            // waited too.
            //
            // Caching fixed the second launch and not the first: the cache
            // is written only after a successful fetch, so a farmer whose
            // first launch of the day is already in a field still paid the
            // full timeout. The blocking is the defect; the cache miss
            // merely exposes it.
            //
            // Nothing on this screen needs the answer. The tab bar has a
            // working default (`AppSurface.fallback`) and adopts the saved
            // order whenever it arrives; the spray sheet resolves the user
            // separately for its own gate. So it resolves alongside, not in
            // front.
            Task {
                // The store adopts the bar itself now — see
                // `CurrentUserStore.commit` — so a foreground refresh does too.
                _ = await CurrentUserStore.shared.load()
                // Once more, for a session whose person was not known yet.
                if auth.state == .signedIn { WaitingMessages.shared.resume() }
                // AFTER the user resolves, so a MECHANISATOR — who has no
                // Борса — is not sent to collect a 403 for a badge.
                await unread.refresh()
                await notifications.refresh()
                await ChannelUnreadStore.shared.refresh()
                LiveUpdates.shared.start()
            }
            await outbox.flush()
            // DETACHED, not awaited.
            //
            // The catalogue is opportunistic warming. Awaited here it ran
            // four sequential requests inside the view's own task, each
            // timing out at 15s with no signal — a minute of work attached
            // to the lifetime of the screen that started it. Nothing should
            // wait on a prefetch, least of all the first screen a farmer
            // sees.
            Task.detached { await OfflinePrefetch.warm() }
        }
    }
}

/// Which `.active` is a RETURN to the app, as opposed to the launch's own.
///
/// Keyed on having been in `.background`, not on "any `.active` after the
/// first": `.onChange` does fire for a launch's inactive → active on some
/// paths and not others, so counting them would either read `/me` twice on
/// a cold launch or skip the first real return. And `.inactive` alone —
/// Control Centre pulled down, a call banner — is not leaving the app; a
/// farmer who never left has nothing new to be told.
///
/// A value, not view logic, so `CurrentUserRefreshTests` can drive it.
struct ForegroundReturn {
    private(set) var hasLeft = false

    mutating func isReturn(to phase: ScenePhase) -> Bool {
        switch phase {
        case .background:
            hasLeft = true
            return false
        case .active:
            defer { hasLeft = false }
            return hasLeft
        default:
            return false
        }
    }
}


struct SignInView: View {
    @Environment(AuthClient.self) private var auth
    @Environment(\.colorScheme) private var colorScheme
    /// Apple's button takes ANY height it is offered — with only a minimum it
    /// filled the screen below the other two. So it gets one: the HIG's 50 at
    /// the default text size, growing with it like the buttons above, capped
    /// where a taller black bar stops helping anyone read it.
    @ScaledMetric(relativeTo: .body) private var appleButtonHeight: CGFloat = 50

    var body: some View {
        // Scrollable when it has to be: with three buttons, AX5 runs past the
        // screen, and a VStack that cannot scroll truncates instead —
        // «Земеделския…» — or pushes a way in off the bottom.
        ScrollableState {
        VStack(spacing: 20) {
            Image(systemName: "leaf.circle.fill")
                .font(.system(size: 64))
                // A LITERAL, and deliberately not `Palette.success`. This is
                // a 64pt brand mark with no information in it — a decorative
                // graphic, which has no contrast floor — so the 2.22:1 that
                // condemns systemGreen everywhere else does not apply here.
                // Spelled as a hex value rather than `.green` so the guard
                // that keeps semantic colours in `Palette` can be total:
                // saying "this is paint, not meaning" in the code beats an
                // exemption in the CI file.
                .foregroundStyle(Color(hex: 0x34C759))
            Text("Agrent").font(.largeTitle.bold())
            Text("Земеделският агент")
                .foregroundStyle(Palette.secondaryText)
                .multilineTextAlignment(.center)

            if let message = spokenMessage {
                // A failure in the error colour; the deletion notice — the
                // date and the way back (agrent-ios#281) — is not one.
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(isFailure ? Palette.error : Palette.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }

            // ── The ways in (agrent-ios#193, P4.4) ──
            //
            // Google first and prominent: it is how every account so far was
            // made. NO MICROSOFT (owner, 2026-12-21): production's Entra app
            // admits one directory only (agri-saas #2140), so most farmers
            // who tapped its button were refused by Microsoft. The
            // button went; `AuthClient.Provider.microsoft` and the server's
            // provider stay, for the day it admits any account. Apple
            // through Apple's OWN button,
            // which the guidelines require as-is and which App Review
            // requires beside any third-party sign-in. It labels itself in
            // the APP's declared language — Bulgarian since agrent-ios#201,
            // so «Вход с Apple» even on a phone set to English. Its Voice
            // Control names stay in both: Voice Control listens in its own
            // language setting, not the app's. Until the server has an Apple
            // audience, a tap ends in «…все още не е включен», and Google is
            // untouched by it.
            VStack(spacing: 12) {
                Button {
                    Task { await auth.signIn(with: .google) }
                } label: {
                    if auth.signingInVia == .google {
                        ProgressView().accessibilityLabel(SignInText.signingIn)
                    } else {
                        // Wraps rather than truncating: at AX5 the prominent
                        // style cut it to «Вход с…».
                        Text(SignInText.google)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity)
                    }
                }
                .prominentButton()
                .accessibilityInputLabels(A11y.spokenNames(SignInText.google, "Sign in with Google"))

                SignInWithAppleButton(.signIn) { request in
                    auth.prepareAppleRequest(request)
                } onCompletion: { result in
                    Task { await auth.completeAppleSignIn(result) }
                }
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                .frame(height: min(appleButtonHeight, 88))
                .accessibilityInputLabels(A11y.spokenNames(SignInText.apple, "Sign in with Apple"))

                // Before the tap, not after: «Hide My Email» makes a second
                // account the moment Apple answers (agri-saas #3872).
                Text(RelayAccountText.beforeApple)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                // Apple's button cannot show a spinner of its own.
                if auth.signingInVia == .apple {
                    ProgressView().accessibilityLabel(SignInText.signingIn)
                }

                // «Вход с passkey» (agri-saas #3478): for an account that
                // already has one, added from «Профил».
                Button {
                    Task { await auth.signInWithPasskey() }
                } label: {
                    if auth.signingInVia == .passkey {
                        ProgressView().accessibilityLabel(SignInText.signingIn)
                    } else {
                        Label(PasskeyText.signIn, systemImage: "person.badge.key")
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.bordered)
                .accessibilityInputLabels(A11y.spokenNames(PasskeyText.signIn, "Passkey", "Sign in with a passkey"))
            }
            .controlSize(.large)
            .disabled(auth.state == .signingIn)
            .padding(.horizontal, 40)
        }
        .padding()
        }
        // A refusal is said, not only shown: the words appear above buttons a
        // VoiceOver user's focus is on — and `email_required` tells them what
        // to do in Settings.
        //
        // A task keyed on the state rather than `onChange`, because it also
        // runs for the state this view STARTS in: the code screen hands back
        // a sign-in that ended («…кодът изтече») by swapping this view in
        // already failed, which `onChange` never sees. Nothing else arrives
        // here failed — launch and Изход both land on `.signedOut`. After the
        // swap settles and at high priority, as `FarmGate`'s: the focus move
        // that follows a replaced screen is what cuts a default one short.
        .task(id: auth.state) {
            guard let message = spokenMessage else { return }
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            var line = AttributedString(message)
            line.accessibilitySpeechAnnouncementPriority = .high
            AccessibilityNotification.Announcement(line).post()
        }
    }
}

extension SignInView {
    /// What the screen says above its buttons, and announces: a failure, or
    /// after «Изтрий профила» the deletion notice. One decision for both, so
    /// what is shown and what is spoken cannot disagree.
    private var spokenMessage: String? {
        if case .failed(let failure) = auth.state { return failure }
        return auth.state == .signedOut ? auth.signInNotice : nil
    }

    private var isFailure: Bool {
        if case .failed = auth.state { return true }
        return false
    }
}

enum SignInText {
    static let google = "Вход с Google"
    static let apple = "Вход с Apple"
    static let signingIn = "Влизане"
    /// The server refused this session (`AuthClient.sessionRefused`): it
    /// expired after its 14 days, or was ended elsewhere.
    static let sessionRefused = "Сесията Ви изтече или беше прекратена. Влезте отново."
}
