import SwiftUI

/// «Профил» — who is signed in, and the way out. For EVERY role (owner,
/// 2026-10-06, agri-saas#1193 P2.8), not only the admins Админ serves.
///
/// ── Reached from Админ, and only from there (owner, 2026-10-07) ──
///
/// The app menu had «Профил» and «Изход» rows of its own; the owner took both
/// out. Админ's top row opens this page for every role — the readers Админ
/// refuses included, for whom it is now the only way out — so `AdminView`
/// draws that row in every state. Pushed inside Админ's stack, so the page has
/// a back button and needs no «Затвори».
///
/// ── The web's `/account`, cut to what a phone can back ──
///
/// The web's account area (P2.7) is a header — «Вашият акаунт» and the email
/// — over two sections, «Профил» (picture upload, name editing, sound and
/// haptics) and «Сигурност» (password). Nothing of it is tenant-scoped, which
/// is why it works with zero farms; this page reads nothing tenant-scoped
/// either — `/api/auth/me` has no slug in its path.
///
/// What this page shows is what `/me` already sends: the picture (or the
/// initials), the name, the email. The picture can be changed or removed
/// here (`AccountPictureRows`, #333): `POST`/`DELETE /api/account/avatar` are
/// documented since agri-saas #1900, and the server takes the JPEG a phone
/// can make since #1951. The name can't: `PATCH /api/account/profile` is
/// still not in openapi.json, and this app builds against the spec (owner:
/// no editing until the API is documented). The password form is for
/// credential accounts; this app signs in through the browser.
///
/// ── The same card as Админ, not a second copy ──
///
/// `AccountCard` is the one component. Админ shows it at its top as a link
/// to here; this page shows it unlinked, because this IS where it leads. Two
/// renderings of "who is signed in" would drift — the initials rule and the
/// spoken sentence are exactly the kind of thing one copy gets fixed in.
///
/// ── The person's farms (agrent-ios#179, stage 3) ──
///
/// Every farm this person belongs to, from `GET /api/me/farms`, with their
/// role in each and a tick on the open one; choosing another opens it, and
/// `FarmGate` rebuilds the tabs for it — which takes this page away with the
/// old farm, as creating a farm does. The list is UNGATED: a person reaches
/// the farms they already belong to whatever `social.farm-registration`
/// says, and only «Добави стопанство» follows that flag.
///
/// Not tenant-scoped either: `/api/me/farms` has no slug in its path, and
/// `FarmStore` reads it.
///
/// ── The app's only Изход ──
///
/// Behind `SignOutConfirmation`, the one question any Изход asks.
///
/// ── And «Изтрий профила» ──
///
/// Below it, to `DeleteAccountView` (agrent-ios#281).
struct ProfileView: View {
    /// The shared instance, held as `@State` the way `AdminView` holds it, so
    /// the card appears when `/me` resolves while this page is open.
    @State private var me = CurrentUserStore.shared
    /// Whether the one `load()` this page asks for has come back empty —
    /// what separates "still asking" from "could not find out".
    @State private var identityUnavailable = false
    @State private var confirmingSignOut = false
    @State private var flags = FeatureFlags.shared
    @State private var farms = FarmStore.shared
    @State private var addingFarm = false
    @State private var permission = PushPermission.shared
    /// The 07:15 channel digest (#620): its state from `/me`, the toggle's
    /// own copy, which follows the switch back after a refusal.
    @State private var digest = ChannelDigestSwitch(on: false)
    @State private var digestOn = false
    /// «Видяно» (agri-saas #3859), in the same shape.
    @State private var receipts = ChannelDigestSwitch(on: true) { wanted in
        let epoch = SessionEpoch.current
        let stored = try await ReadReceiptsAPI.set(wanted)
        // Answered after Изход: not the next person's choice.
        if SessionEpoch.isCurrent(epoch) { CurrentUserStore.shared.adoptReadReceipts(stored) }
        return stored
    }
    @State private var receiptsOn = true
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        List {
            Section {
                identity
                if let user = me.user {
                    AccountPictureRows(user: user)
                }
            } footer: {
                SectionFooter {
                    if me.user != nil { FoldedNote(AccountPicture.note) }
                }
            }
            .pageRow()

            // A person's farms are the person's, not one farm's — so Профил,
            // not Админ (owner, 2026-10-08, agrent-ios#179).
            if showsFarms {
                Section {
                    ForEach(farmRows, id: \.slug) { farm in
                        let isOpen = farm.slug == farms.activeFarm?.slug
                        FarmRow(farm: farm, isOpen: isOpen) {
                            if !isOpen { farms.open(farm) }
                        }
                    }
                    // Offered only when the server offers it to this person:
                    // `POST /api/me/farms` follows the same flag, and an
                    // absent flag is off. The list above does not.
                    if canAddFarm {
                        Button {
                            addingFarm = true
                        } label: {
                            Label(FarmWizardText.addTitle, systemImage: "plus.circle")
                        }
                        .accessibilityInputLabels(A11y.spokenNames(FarmWizardText.addTitle, "Add farm"))
                    }
                } header: {
                    SectionHeader(Self.farmsTitle)
                } footer: {
                    SectionFooter {
                        if farms.farms == nil, farms.listUnavailable {
                            Text(Self.farmsUnavailable)
                        }
                    }
                }
                .pageRow()
            }

            // Notifications on this phone, for this person (owner,
            // 2026-10-14, #272) — the same choice as the card in «Задачи»,
            // for whoever closed it or changes their mind.
            Section {
                Toggle(isOn: notificationsOn) {
                    Label(PushText.switchTitle, systemImage: "bell")
                }
                // iOS will not ask again after a no, so the switch cannot
                // turn this on; the button below says where it can be.
                .disabled(permission.standing == .refused)
                .accessibilityInputLabels(A11y.spokenNames(PushText.switchTitle, "Notifications"))
                if permission.standing == .refused {
                    Button(PushText.openSettings) { permission.openSystemSettings() }
                        .accessibilityInputLabels(A11y.spokenNames(PushText.openSettings, "Open Settings"))
                }
            } footer: {
                SectionFooter {
                    // Why the switch is off stays in sight.
                    if permission.standing == .refused {
                        Text(PushText.refusedNote)
                    } else {
                        FoldedNote(PushText.switchOnNote)
                    }
                }
            }
            .pageRow()

            // How each farm tells them (#926): the server's choice, on every
            // device, where the switch above is this phone's.
            Section {
                NavigationLink {
                    FarmNotificationsView().floatingBack()
                } label: {
                    Label(FarmNotificationsView.title, systemImage: "clock.badge")
                }
                .accessibilityInputLabels(A11y.spokenNames(FarmNotificationsView.title, "Кога", "When to notify"))
            }
            .pageRow()

            // The channels' morning recap (#620): the person's own, not a
            // farm's, and ADDITIVE, so it never reads as batching the
            // switch above. Drawn once `/me` says where it stands.
            if flags.isOn(ChannelsAPI.flag), me.user?.channelDigestOptIn != nil {
                Section {
                    Toggle(isOn: $digestOn) {
                        Label(ChannelDigestSwitch.title, systemImage: "sun.horizon")
                    }
                    .disabled(digest.saving)
                    .accessibilityInputLabels(A11y.spokenNames(ChannelDigestSwitch.title, "Обзор", "Morning digest"))
                    .onChange(of: digestOn) { Task { await digest.set(digestOn) } }
                    .onChange(of: digest.on) { digestOn = digest.on }
                    .task(id: me.user?.channelDigestOptIn) {
                        digest.adopt(me.user?.channelDigestOptIn)
                        digestOn = digest.on
                    }
                } footer: {
                    SectionFooter { FoldedNote(ChannelDigestSwitch.note) }
                }
                .pageRow()
                .alert(ChannelDigestSwitch.failedTitle, isPresented: Bindable(digest).showsFailure,
                       presenting: digest.failure) { _ in
                    Button("Затвори", role: .cancel) {}
                } message: { failure in
                    Text(failure)
                }
            }

            // «Видяно» (agri-saas #3859): the person's own, across farms.
            if flags.isOn(DirectMessagesAPI.flag), me.user?.readReceipts != nil {
                Section {
                    Toggle(isOn: $receiptsOn) {
                        Label(ReadReceiptsAPI.title, systemImage: "eye")
                    }
                    .disabled(receipts.saving)
                    .accessibilityInputLabels(A11y.spokenNames(ReadReceiptsAPI.title, "Видяно", "Read receipts"))
                    .onChange(of: receiptsOn) { Task { await receipts.set(receiptsOn) } }
                    .onChange(of: receipts.on) { receiptsOn = receipts.on }
                    .task(id: me.user?.readReceipts) {
                        receipts.adopt(me.user?.readReceipts)
                        receiptsOn = receipts.on
                    }
                } footer: {
                    SectionFooter { FoldedNote(ReadReceiptsAPI.note) }
                }
                .pageRow()
                .alert(ChannelDigestSwitch.failedTitle, isPresented: Bindable(receipts).showsFailure,
                       presenting: receipts.failure) { _ in
                    Button("Затвори", role: .cancel) {}
                } message: { failure in
                    Text(failure)
                }
            }

            // «Напомняне за ЕПОРД» (#822, owner 2026-12-21): the question on
            // a planned spraying, back on after «Не питай повече».
            Section {
                EpordReminderSwitch()
            } footer: {
                SectionFooter { FoldedNote(EpordReminder.switchNote) }
            }
            .pageRow()

            // What the assistant has learned about this person, across farms
            // (#507, owner 2026-11-01: "see and delete"). Here and not on a
            // farm's page, because it is the person's, as the account is.
            // Both switches: the memory routes answer 404 while
            // `assistant.memory` is off, whatever the assistant's own flag.
            if flags.isOn(AssistantAPI.flag), flags.isOn(AssistantMemoryAPI.flag) {
                Section {
                    NavigationLink {
                        AssistantMemoryView().floatingBack()
                    } label: {
                        Label(AssistantMemoryText.title, systemImage: "brain")
                    }
                    .accessibilityInputLabels(A11y.spokenNames(AssistantMemoryText.title, "Assistant memory"))
                }
                .pageRow()
            }

            // «Passkey» (agri-saas #3478): add one here, then sign in with
            // Face ID on the phone or the web. Not behind a flag — a server
            // without the routes answers 404 and the page says so.
            //
            // Above it, Google and Apple on this same account (agri-saas
            // #3872), so «Вход с Apple» with a hidden address opens this
            // account and not a second, empty one.
            Section {
                NavigationLink {
                    SignInMethodsView().floatingBack()
                } label: {
                    Label(SignInMethodsText.title, systemImage: "link")
                }
                .accessibilityInputLabels(A11y.spokenNames(SignInMethodsText.title, "Свържи Apple", "Свържи Google",
                                                            "Sign-in methods"))
                NavigationLink {
                    PasskeysView().floatingBack()
                } label: {
                    Label(PasskeyText.title, systemImage: "person.badge.key")
                }
                .accessibilityInputLabels(A11y.spokenNames(PasskeyText.title, "Passkeys"))
            }
            .pageRow()

            // The reports I sent and what came of them (agri-saas #3876). Not
            // behind the blocking flag: reporting never is. Neither row for a
            // person who is only ever a machine operator: the server refuses
            // them both, so the rows could only fail.
            if !farms.isOperatorEverywhere {
                Section {
                    NavigationLink {
                        MyReportsView().floatingBack()
                    } label: {
                        Label(SafetyText.myReports, systemImage: "flag")
                    }
                    .accessibilityInputLabels(A11y.spokenNames(SafetyText.myReports, "Сигнали", "My reports"))
                }
                .pageRow()
            }

            // Everyone I blocked, to unblock (agrent-ios #755). The person's,
            // across farms, like the account itself.
            if flags.isOn(SafetyAPI.blockFlag), !farms.isOperatorEverywhere {
                Section {
                    NavigationLink {
                        BlockedPeopleView().floatingBack()
                    } label: {
                        Label(SafetyText.blockedPeople, systemImage: "hand.raised")
                    }
                    .accessibilityInputLabels(A11y.spokenNames(SafetyText.blockedPeople, "Blocked users"))
                }
                .pageRow()
            }

            // Whether this person's AI requests go to the provider (#852):
            // the way to withdraw the consent, and to give it again. The
            // person's own, so drawn for every farm and role, once the
            // server has said where they stand.
            AIConsentSettings()
                .pageRow()
            // Their voice, to another company: a switch of its own (#912).
            VoiceConsentSettings()
                .pageRow()

            // The privacy notice, the terms and the contact page (agrent-ios
            // #853, App Store 1.2 and 5.1.1(i)). Above Изход, so they are
            // found before the way out, and always drawn: they are public
            // pages and need nothing from `/me`.
            PolicyLinks()
                .pageRow()

            // Its own section, so the destructive row never reads as one more
            // fact about the account. ALWAYS drawn — a page that cannot say
            // who you are must still let you leave, and an offline launch with
            // no cached `/me` is exactly when a person might want to.
            Section {
                Button(role: .destructive) {
                    confirmingSignOut = true
                } label: {
                    // `destructive`'s ink over the role's system red, which
                    // is ~3.2:1 on the light page — and the same red as the
                    // «Изтрий профила» row below, not a second one.
                    Label("Изход", systemImage: "rectangle.portrait.and.arrow.right")
                        .foregroundStyle(Palette.destructive)
                }
                .accessibilityInputLabels(A11y.Spoken.signOut)
                // On the row that asks, not on the List: the dialog animates
                // from its trigger (and on iPad points at it).
                .signOutConfirmation(isPresented: $confirmingSignOut)
            }
            .pageRow()

            // Deleting the account, in the app (App Store 5.1.1(v),
            // agrent-ios#281). Below Изход and on a page of its own: what it
            // does is said before the one question is asked.
            Section {
                NavigationLink {
                    DeleteAccountView().floatingBack()
                } label: {
                    Label(AccountDeletionText.action, systemImage: "trash")
                        .foregroundStyle(Palette.destructive)
                }
                .accessibilityInputLabels(A11y.Spoken.deleteAccount)
            }
            .pageRow()

            // Which build this is, last, as iOS's own About puts it
            // (agrent-ios#393): an update installed while the next build was
            // still processing at Apple looked like a fix that hadn't worked.
            // Selectable, so it can go into a report as it reads.
            if let version = AppVersion.current {
                Section {
                    ValueRow {
                        Text(version).textSelection(.enabled)
                    } label: {
                        Text("Версия")
                    }
                }
                .pageRow()
            }
        }
        .pageBackground()
        .inlineTitle("Профил")
        .onAppear { UsageEvents.shared.screen(.profile) }
        // Its own stack: a sheet over Профил, wherever Профил was opened.
        // Opening the new farm rebuilds the tabs for it (`FarmGate`), which
        // takes this sheet and the screens under it away with the old farm.
        .sheet(isPresented: $addingFarm) {
            NavigationStack {
                FarmWizardView(context: .adding) { farms.openCreated($0) }
            }
        }
        // The launch already asked; this returns that answer without a request
        // when there is one, and asks again (cache first) when the launch got
        // nothing — the case where this page would otherwise spin forever.
        .task {
            if await me.load() == nil { identityUnavailable = true }
        }
        // Read again whenever the page opens — alongside `/me`, not after it:
        // a farm someone was added to on the web an hour ago belongs here now.
        .task { await farms.refreshFarms() }
        // Where this person stands on AI processing (#852), when no fresh
        // `/me` has said: «Функции с изкуствен интелект» is drawn once it is.
        .task { await AIConsent.shared.refreshIfUnknown() }
        .task { if FeatureFlags.shared.isOn(VoiceAPI.flag) { await VoiceConsent.shared.refreshIfUnknown() } }
        // Where iOS stands — again on a return, as the person may have just
        // been to Settings.
        .task { await permission.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await permission.refresh() } }
        }
    }

    /// The switch, onto `PushPermission`: what it shows is where iOS and the
    /// person stand, and a change is work — the iOS prompt, or removing this
    /// phone from the person's farms — rather than a value to store.
    private var notificationsOn: Binding<Bool> {
        Binding(
            get: { permission.isOn },
            set: { on in
                if on { Task { await permission.turnOn() } } else { permission.turnOff() }
            }
        )
    }

    /// The list once it has been read; until then the open farm alone, so
    /// this page never says less than the menu above it does.
    private var farmRows: [Farm] {
        farms.farms ?? farms.activeFarm.map { [$0] } ?? []
    }

    private var canAddFarm: Bool { flags.isOn(FarmWizardText.flag) }

    /// Nothing to list, nothing to add and nothing to say is no section.
    private var showsFarms: Bool {
        !farmRows.isEmpty || canAddFarm || farms.listUnavailable
    }

    @ViewBuilder
    private var identity: some View {
        if let user = me.user {
            AccountCard(user: user)
        } else if identityUnavailable {
            Label(Self.unavailable, systemImage: "person.crop.circle.badge.questionmark")
                .foregroundStyle(Palette.secondaryText)
        } else {
            ProgressView()
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Зареждане на профила")
        }
    }

    /// No network and no cached `/me`. Not `Palette.error`: the account is
    /// fine, this phone just cannot say whose it is right now.
    static let unavailable = "Профилът не може да бъде зареден в момента."

    static let farmsTitle = "Стопанства"

    /// Under the open farm, which can still be shown: it is remembered.
    static let farmsUnavailable = "Списъкът със стопанствата Ви не може да бъде зареден в момента."

    /// A role in Bulgarian, from `MembershipRole` — the server's own
    /// vocabulary, verbatim. A role this build does not know shows nothing
    /// rather than an English token on a Bulgarian page.
    /// Pure, so the handover's candidates (plain values) can say it too.
    nonisolated static func roleLabel(_ role: String?) -> String? {
        guard let role, let known = MembershipRole(rawValue: role), known != .unknown else { return nil }
        return known.label
    }
}

/// One of the person's farms: its name, their role there, and a tick on the
/// open one. The picker page's row (`FormChrome`), so choosing a farm reads
/// like every other choice in the app.
private struct FarmRow: View {
    let farm: Farm
    let isOpen: Bool
    let open: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // The tick beside the name, and UNDER it at accessibility sizes: at
        // AX5 a tick beside «Синтетично» left the word too little width and it
        // broke in the middle (A11yShots, 16-profile). Decided from the size
        // and through `AnyLayout`, as `MetaRow` is, so the row re-lays out
        // rather than being rebuilt when the size changes.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        Button(action: open) {
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(farm.name ?? farm.slug)
                        .fixedSize(horizontal: false, vertical: true)
                    if let role = ProfileView.roleLabel(farm.role) {
                        Text(role)
                            .font(.subheadline)
                            .foregroundStyle(Palette.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if isOpen {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Palette.Gold.text)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The NAME is the label and the role its value. Left to itself the
        // button's label would be both texts, «Второ стопанство, Механизатор»,
        // and Voice Control answers to the whole label — so «Tap Второ
        // стопанство» could miss. VoiceOver still says both. No input label:
        // a farm's name is DATA, and this way the visible name is the name.
        .accessibilityLabel(farm.name ?? farm.slug)
        .accessibilityValue(ProfileView.roleLabel(farm.role) ?? "")
        // The tick is hidden; this is what it says.
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        // What a choice does here is bigger than a picker's: everything on
        // screen becomes the other farm's.
        .accessibilityHint(isOpen ? "" : Self.opensHint)
    }

    static let opensHint = "Отваря стопанството."
}
