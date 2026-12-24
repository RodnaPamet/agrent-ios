import SwiftUI

/// The tabs, once a farm is open — and what to say when none can be
/// (agrent-ios#179).
///
/// A returning farmer passes straight through: `FarmStore` restores their
/// farm before the first frame, with no request. Only a person with nothing
/// remembered on this phone ever sees the other states — or one whose last
/// farm, and only farm, the farm list has since closed — and each has a way
/// to Профил, the app's only Изход (#174), because none of them has the menu.
struct FarmGate: View {
    @State private var farms = FarmStore.shared
    @State private var me = CurrentUserStore.shared
    @State private var flags = FeatureFlags.shared

    /// A farm the person has just switched to, said aloud once the new tabs
    /// are up; see `announce`.
    @State private var opened: Farm?

    /// The lost-access alert, and its sentence as it was when it was asked
    /// for — so the text cannot change under the alert as it closes.
    @State private var tellingLostAccess = false
    @State private var lostAccessNote = ""

    /// A tapped notification, and whether its farm turned out not to be
    /// the person's (#368).
    @State private var inbox = PushInbox.shared
    @State private var linkNotYours = false

    @Environment(\.scenePhase) private var scenePhase
    @State private var foreground = ForegroundReturn()

    /// A farm that owes its second factor (#689): the code is asked for over
    /// the open farm, and the farm's tabs are rebuilt once it is accepted.
    @State private var secondFactor = FarmSecondFactor.shared

    var body: some View {
        // A CONTAINER, not a `Group`. A `Group` hands each modifier below to
        // whichever child the `switch` resolves to (see `PageForm`), so the
        // launch `.task` started again on every change of state — and once
        // the farm list could close a person's last farm, that restart
        // reopened it from `/me` and the list closed it again, round and
        // round. On the container, each modifier is attached once.
        ZStack {
            switch farms.state {
            case .active(let farm):
                // A NEW IDENTITY PER FARM. Every screen builds its own store
                // in `@State`, and SwiftUI keeps state for as long as a view
                // keeps its identity — so without this, a farm switch would
                // leave each tab showing the previous farm's records until
                // something reloaded it. Keyed on the slug: renaming a farm
                // is not a reason to rebuild everything.
                //
                // And a new one when the farm's second factor is accepted
                // (#689): every screen the farm refused with MFA_REQUIRED
                // loads again, without each needing its own retry.
                MainTabView().id("\(farm.slug)#\(secondFactor.releases)")
            case .resolving:
                ProgressView("Зареждане на стопанството…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Palette.Surface.page)
            case .none:
                OutsideAFarm {
                    // Creating one, when the server offers it to this person —
                    // `/me` has just been read, so the flags are this
                    // person's. Absent means off, and then only the way an
                    // existing farm can let them in.
                    if flags.isOn(FarmWizardText.flag) {
                        FarmWizardView(context: .onboarding) { farms.openCreated($0) }
                    } else {
                        EmptyState(
                            Self.noFarmTitle,
                            icon: "building.2",
                            message: Self.noFarmMessage + "\n\n" + RelayAccountText.noFarmHint
                        )
                    }
                }
            case .failed:
                OutsideAFarm {
                    ErrorState(message: Self.unavailable) {
                        await farms.resolve()
                        await farms.refreshFarms()
                    }
                }
            }
        }
        .sheet(item: $secondFactor.owed) { _ in
            FarmSecondFactorView()
        }
        .task {
            // This phone's push token, on every signed-in launch (#272) —
            // `PushRegistrar` registers it with each farm once iOS answers.
            PushRegistrar.shared.start()
            await farms.resolve()
            // A gate that went away while `/me` was asked (an Изход) does not
            // start the next person's list under the old session's task.
            guard !Task.isCancelled else { return }
            // The list once a farm is settled — behind it, never in front: a
            // returning farmer is already looking at their farm. It names the
            // open farm, says this person's role there, and closes the farm
            // if it is no longer theirs.
            await farms.refreshFarms()
        }
        // The menu names the farm; `/me` can name the one seeded by slug.
        .onChange(of: me.user?.tenant) { _, tenant in farms.adoptName(from: tenant) }
        // A farm this person has joined or created since the token was
        // registered gets it too.
        .onChange(of: farms.memberSlugs) {
            Task { await PushRegistrar.shared.sync() }
        }
        // The farm list on every RETURN to the app — here, in every state,
        // rather than in the tabs, which only a person with a farm has:
        // «Нямате стопанство» learns of an invitation accepted on the web,
        // and a first sign-in that failed offline gets its farm. A role
        // changed or a membership removed on the web reaches an app that is
        // already open the next time it is opened, as `/me`'s flags do.
        .onChange(of: scenePhase) { _, phase in
            guard foreground.isReturn(to: phase) else { return }
            Task {
                if case .failed = farms.state { await farms.resolve() }
                await farms.refreshFarms()
            }
        }
        // ── A switch is SAID, not only seen ──
        //
        // Choosing a farm in Профил rebuilds every tab and takes the sheet
        // that held the row away. A sighted person sees the records change;
        // a VoiceOver user hears, at best, the first tab's title, and nothing
        // on it names the farm. So the switch is announced — a person's own
        // switch, or a farm they have just created, never the launch's first
        // farm (`old` is nil then) and never a farm closed under them, which
        // the alert below says instead.
        .onChange(of: farms.activeFarm?.slug) { old, new in
            guard old != nil, new != nil, old != new, farms.lostAccess == nil else { return }
            opened = farms.activeFarm
        }
        .task(id: opened?.slug) { await announce() }
        // Said once, over whatever opened instead: without it the app would
        // simply show another farm — or none — and the person would be left
        // to wonder where their records went.
        //
        // ASKED FOR A MOMENT LATER, not at once. The list that closes a farm
        // can answer while a sheet is open on the old one — Профил's own read
        // runs inside Админ's — and that sheet goes with the old tabs. An
        // alert asked for while a sheet is still being dismissed can be
        // refused by UIKit, and this one is the only sign anything happened.
        // Not seen to fail; not seen to succeed either, so not left to chance.
        .task(id: farms.lostAccess?.slug) {
            guard let lost = farms.lostAccess else { return }
            try? await Task.sleep(for: Self.settle)
            guard !Task.isCancelled else { return }
            lostAccessNote = Self.lostAccessMessage(lost, now: farms.activeFarm)
            tellingLostAccess = true
        }
        .onChange(of: tellingLostAccess) { _, shown in
            if !shown { farms.acknowledgeLostAccess() }
        }
        .alert(Self.lostAccessTitle, isPresented: $tellingLostAccess) {
            Button("Добре", role: .cancel) {}
        } message: {
            Text(lostAccessNote)
        }
        // A tapped notification for another of the person's farms (#368):
        // that farm opens here, and its tabs open the screen. Asked again
        // when the farm list arrives, which a tap that launched the app
        // comes before.
        .onChange(of: inbox.current, initial: true) { _, _ in followLink() }
        .onChange(of: farms.memberSlugs) { _, _ in followLink() }
        .alert(Self.linkNotYoursTitle, isPresented: $linkNotYours) {
            Button("Добре", role: .cancel) {}
        } message: {
            Text(Self.linkNotYoursMessage)
        }
    }

    /// What a tapped notification's farm asks of this gate.
    enum LinkStep: Equatable {
        /// The farm is open: its tabs take the link.
        case here
        /// The list isn't in yet, and it decides.
        case wait
        case open(Farm)
        /// Not one of the person's farms, or no longer.
        case notYours
    }

    /// Never another farm's data under the wrong name: a farm opens only
    /// when the person's own list has it.
    static func linkStep(_ link: PushLink, active: Farm?, list: [Farm]?) -> LinkStep {
        if active?.slug == link.farm { return .here }
        guard let list else { return .wait }
        if let farm = list.first(where: { $0.slug == link.farm }) { return .open(farm) }
        return .notYours
    }

    private func followLink() {
        guard let link = inbox.current else { return }
        switch Self.linkStep(link, active: farms.activeFarm, list: farms.farms) {
        case .here, .wait: break
        case .open(let farm): farms.open(farm)
        case .notYours:
            inbox.drop()
            linkNotYours = true
        }
    }

    /// Once the old tabs — and any sheet open over them — have gone. High
    /// priority, as `OutboxBanner`'s is: the focus move that follows a
    /// screen being replaced is exactly what cuts a default one short.
    private func announce() async {
        guard let farm = opened else { return }
        try? await Task.sleep(for: Self.settle)
        guard !Task.isCancelled else { return }
        var line = AttributedString(Self.openedLine(farm))
        line.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(line).post()
        opened = nil
    }

    /// Longer than a sheet takes to go.
    private static let settle = Duration.milliseconds(600)

    static let noFarmTitle = "Нямате стопанство"
    /// Only while creating a farm is switched off for this person — with it
    /// on, the wizard is this screen.
    static let noFarmMessage = "Профилът Ви все още не е свързан със стопанство. "
        + "Помолете собственика на стопанството да Ви покани."
    static let unavailable = "Стопанството не може да бъде заредено. Проверете връзката и опитайте пак."

    static let lostAccessTitle = "Стопанството вече не е достъпно"

    /// A tapped notification from a farm the person no longer belongs to.
    static let linkNotYoursTitle = "Известието не може да се отвори"
    static let linkNotYoursMessage = "То е от стопанство, което вече не е сред стопанствата Ви."

    /// Which farm went, and which is open now. The farm seeded by slug alone
    /// may never have been named; a farm from the list always has been.
    static func lostAccessMessage(_ lost: Farm?, now open: Farm?) -> String {
        let gone = lost?.name.map { "«\($0)» вече не е сред стопанствата Ви." }
            ?? "Стопанството, което беше отворено, вече не е сред стопанствата Ви."
        guard let open, open.name != nil else { return gone }
        return gone + " " + openedLine(open)
    }

    /// The farm that is open now, in the words the alert uses too.
    static func openedLine(_ farm: Farm) -> String {
        "Отворено е стопанство «\(farm.name ?? farm.slug)»."
    }
}

/// A state with no farm in it: the page, and Профил in the corner — the way
/// to Изход when the tabs and their menu are not there.
private struct OutsideAFarm<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        NavigationStack {
            content
                .pageBackground()
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink {
                            ProfileView().floatingBack()
                        } label: {
                            Label("Профил", systemImage: "person.crop.circle")
                        }
                        .accessibilityInputLabels(A11y.Spoken.profile)
                    }
                }
        }
    }
}
