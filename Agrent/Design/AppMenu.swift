import SwiftUI

/// The app's one menu, in the same place on every screen.
///
/// ── Why a menu and not more tabs ──
///
/// iOS gives five tab slots before it collapses the rest behind "More", and
/// all five are spent: «Начало», pinned first since 2026-12-03 (#714), and
/// four the person chooses. Админ, «Задачи» — which the phone never puts on
/// the bar — and every other screen have nowhere else to go. A menu is the
/// surface that does not have to be rationed.
///
/// ── Why it is on every tab, not only the first ──
///
/// Each tab owns its own `NavigationStack`, so a menu added to one is absent
/// from the other four. A control that moves depending on which tab you are
/// on is worse than no control: an operator learns where it is once and then
/// finds it missing. Same placement, same glyph, same contents, everywhere.
///
/// ── What it does NOT contain ──
///
/// Nothing speculative. The owner asked for the menu, not for a list of
/// things to put in it, and a menu padded with disabled rows for features
/// that do not exist reads as a broken app rather than a planned one. It
/// carries what is true today: the screens that are not on the bottom bar,
/// and Админ in a section of its own. Items get added when the screens
/// behind them exist.
///
/// Nor the account (owner, 2026-10-07). «Профил» and «Изход» were rows here;
/// both now sit one level down, in Админ: its top row opens Профил, which
/// holds the app's only Изход. `AdminView` draws that row for every role and
/// in every state, which is what makes taking them out of here safe: a
/// reader whom Админ refuses still reaches Изход through it.
struct AppMenuButton<Extra: View>: View {
    /// SCREEN-SPECIFIC ITEMS, above the global ones.
    ///
    /// The menu was deliberately "nothing speculative" — what is true today
    /// and no padding. A per-screen action is not padding: boundary import
    /// belongs to one location and nowhere else, and it is monthly work,
    /// which is exactly what this menu was described as being for.
    ///
    /// In its own `Section` so the two kinds never read as one list. A farmer
    /// scanning for a screen must not have to step over an action that only
    /// exists on this one.
    @ViewBuilder var extra: Extra

    @State private var tabs = BottomTabsStore.shared
    @State private var unread = ExchangeUnreadStore.shared
    @State private var channelUnread = ChannelUnreadStore.shared
    /// «Известия»'s unread count, on its row when it is not on the bar (#471).
    @State private var notifications = NotificationsStore.shared
    @State private var showingAdmin = false
    @State private var showingMachines = false
    @State private var showingChannels = false
    @State private var showingInvite = false
    @State private var showingLibrary = false
    @State private var showingLunar = false
    @State private var showingSupport = false
    @State private var showingSoil = false
    @State private var flags = FeatureFlags.shared
    @State private var farms = FarmStore.shared
    @State private var people = CurrentUserStore.shared

    /// Which overflow screen is open, if any. One piece of state rather
    /// than a Bool per surface — the set is now derived from what is NOT
    /// in the bottom row, so it changes at runtime and cannot have a
    /// fixed number of flags.
    @State private var presented: AppSurface?
    /// Opens a menu screen in its own sheet (#722); nil in previews and tests.
    @Environment(AppRouter.self) private var router: AppRouter?
    /// This menu sits in a sheet already (a menu screen's own bar): its
    /// screens stack over that sheet, as before.
    @Environment(\.sheetStack) private var inSheet

    /// A row's screen: through the router's sheet from a tab's bar (#722),
    /// where a form keeps its text over a trip to the background; over this
    /// sheet when the menu is in one.
    private func open(_ surface: AppSurface) {
        if !inSheet, let router, router.openFromMenu(surface) { return }
        presented = surface
    }

    /// A surface's row, with its count where it has one: Борса's unread
    /// threads, «Известия»'s unread notifications (#471).
    private func menuLabel(_ surface: AppSurface) -> String {
        switch surface {
        case .exchange: MessagingPolicy.counted(surface.label, unread: unread.count)
        case .notifications: MessagingPolicy.counted(surface.label, unread: notifications.unreadCount)
        default: surface.label
        }
    }

    /// A group's rows: the bar's overflow that belongs to it, then the
    /// screens that are never on the bar.
    @ViewBuilder
    private func rows(_ group: MenuGroup) -> some View {
        ForEach(tabs.overflow.filter { $0.menuGroup == group }) { surface in
            Button {
                open(surface)
            } label: {
                // Борса off the bar takes its unread badge with it, so the
                // count rides on the row that opens it.
                Label(menuLabel(surface), systemImage: surface.icon)
            }
        }
        switch group {
        case .farm:
            // «Машини» (#574): OWNER and ADMIN only (owner, 2026-11-09), and
            // only on the server's word. An unknown role shows nothing, as
            // the screen is where the drivers are.
            if showsMachines {
                Button {
                    showingMachines = true
                } label: {
                    Label("Машини", systemImage: "location.north.circle")
                }
                .accessibilityInputLabels(A11y.Spoken.machines)
            }
        case .market:
            EmptyView()
        case .contact:
            // «Канали» (P9.8, #583): every role, mechanisators included
            // (#2986 §1), once the server switches channels on.
            if flags.isOn(ChannelsAPI.flag) {
                Button {
                    showingChannels = true
                } label: {
                    Label(MessagingPolicy.counted("Канали", unread: channelUnread.total),
                          systemImage: "bubble.left.and.text.bubble.right")
                }
                .accessibilityInputLabels(A11y.spokenNames("Канали", "Channels"))
            }
            // «Покани земеделец» (P10.5): an invitation to register a farm of
            // their OWN — it joins nobody to this one. Not for a mechanisator,
            // whom the server's operator confinement refuses on `/api/social/`.
            if showsInvite {
                Button {
                    showingInvite = true
                } label: {
                    Label(ReferralWords.title, systemImage: "person.badge.plus")
                }
                .accessibilityInputLabels(A11y.spokenNames(ReferralWords.title, "Покани", "Invite a farmer"))
            }
        case .knowledge:
            // «Календари» (#633): the agronomic calendar for every role, and
            // «Лунен календар» inside it once the server switches that on.
            Button {
                showingLunar = true
            } label: {
                Label(AgroWords.calendars, systemImage: "calendar")
            }
            .accessibilityInputLabels(A11y.spokenNames("Календари", "Календар", "Calendars"))
            // «Подпомагане» (#638): the coupled-support rates, every role.
            Button {
                showingSupport = true
            } label: {
                Label(BenchmarkWords.supportTitle, systemImage: "eurosign.circle")
            }
            .accessibilityInputLabels(A11y.spokenNames("Подпомагане", "Субсидии", "Support"))
            // «Почва» (owner, 2026-11-26): the soil guide, every role.
            Button {
                showingSoil = true
            } label: {
                Label(SoilWords.title, systemImage: "leaf")
            }
            .accessibilityInputLabels(A11y.spokenNames(SoilWords.title, "Почви", "Soil"))
            // «Вдъхновение» (#580): every role, mechanisators included
            // (owner, 2026-11-12), once the server switches it on.
            if flags.isOn(LibraryAPI.flag) {
                Button {
                    showingLibrary = true
                } label: {
                    Label("Вдъхновение", systemImage: "books.vertical")
                }
                .accessibilityInputLabels(A11y.spokenNames("Вдъхновение", "Книги", "Library"))
            }
        }
    }

    private var showsMachines: Bool { people.user?.permissions?.canAdmin == true }
    /// The server's word on the flag, and a person known not to be a
    /// mechanisator — an unknown role shows nothing, as for «Машини».
    private var showsInvite: Bool {
        flags.isOn(ReferralsAPI.flag) && people.user.map { !$0.isOperator } == true
    }

    private func hasRows(_ group: MenuGroup) -> Bool {
        if tabs.overflow.contains(where: { $0.menuGroup == group }) { return true }
        switch group {
        case .farm: return showsMachines
        case .market: return false
        case .contact: return flags.isOn(ChannelsAPI.flag) || showsInvite
        case .knowledge: return true
        }
    }

    /// The group's name, with the unread counts of the rows inside it, so a
    /// count is not hidden by a closed dropdown.
    private func groupLabel(_ group: MenuGroup) -> String {
        var unreadInside = 0
        for surface in tabs.overflow where surface.menuGroup == group {
            switch surface {
            case .exchange: unreadInside += unread.count
            case .notifications: unreadInside += notifications.unreadCount
            default: break
            }
        }
        if group == .contact, flags.isOn(ChannelsAPI.flag) { unreadInside += channelUnread.total }
        return MessagingPolicy.counted(group.title, unread: unreadInside)
    }

    var body: some View {
        Menu {
            // Context, not an action. Which farm you are signed into is the
            // thing a menu is asked most often on a multi-tenant app, and
            // getting it wrong means filing a record against the wrong
            // holding — which for a regulatory diary is not a small mistake.
            if !(Extra.self == EmptyView.self) {
                Section { extra }
            }

            // The open farm by NAME (#179) — a person can hold several now,
            // and the slug is a URL fragment rather than what anyone calls
            // their farm. The slug stands in until the name is known.
            // Four groups, each its own dropdown (owner, 2026-11-16: "the
            // hamburger menu became too long - organise it in sections with
            // dropdown for each section"; «Връзка» was the owner's name).
            // Headed by the open farm by NAME (#179); the slug stands in
            // until the name is known.
            //
            // EVERY surface not in the bottom row is still here, in its
            // group: a farmer who takes Дневник off the bar must still be
            // able to open the diary. The groups are derived from the bar, so
            // the two cannot drift, and an empty group is not shown.
            Section(titled: farms.activeFarm.map { $0.name ?? $0.slug } ?? "") {
                ForEach(MenuGroup.allCases) { group in
                    if hasRows(group) {
                        Menu {
                            rows(group)
                        } label: {
                            Label(groupLabel(group), systemImage: group.icon)
                        }
                        .accessibilityInputLabels(A11y.spokenNames(group.title))
                    }
                }
            }

            // ITS OWN SECTION, last — where «Профил» and «Изход» sat before
            // they moved under it (owner, 2026-10-07). Админ is the way to the
            // account and to Изход now, for every role (see the type's
            // header), so it stands apart from the screens rather than
            // reading as one more of them.
            Section {
                Button {
                    showingAdmin = true
                } label: {
                    Label("Админ", systemImage: "person.2")
                }
            }
        } label: {
            // `line.3.horizontal` rather than the ellipsis iOS usually puts
            // in a toolbar: the owner asked for a hamburger, and it is also
            // the glyph the web app uses, so the two clients agree about
            // which corner holds "everything else".
            Label("Меню", systemImage: "line.3.horizontal")
        }
        // The glyph alone is not a name. VoiceOver would otherwise announce
        // "line 3 horizontal".
        .accessibilityLabel("Меню")
        .accessibilityHint("Отваря менюто на приложението")
        // A sheet, not a tab. Админ left the tab bar because it is a monthly
        // action; presenting it modally says the same thing — you came here
        // on purpose and you will go back.
        //
        // Every sheet here is one the router may close for a notification
        // (#714): Админ, «Машини» and «Вдъхновение» say so themselves
        // (`closesForRoutes`), and each with a stack of its own through that
        // stack, as a sheet's root (`sheetStack`). `RoutedStackTests` holds
        // every sheet of this menu to one or the other.
        .sheet(isPresented: $showingAdmin) { AdminView() }
        .sheet(isPresented: $showingMachines) { MachinesView() }
        .sheet(isPresented: $showingChannels) {
            // Its own path (`RoutedStack`), not the tab's this menu sits on.
            ChannelsView().environment(\.routedSurface, nil).environment(\.sheetStack, true)
        }
        .sheet(isPresented: $showingInvite) {
            // The personal mechanisator invitation only for whoever may manage
            // members; the server refuses anybody else regardless.
            InviteFarmerView(canInviteMechanisator: people.user?.permissions?.canAdmin == true)
                .environment(\.routedSurface, nil).environment(\.sheetStack, true)
        }
        .sheet(isPresented: $showingLibrary) { InspirationView() }
        .sheet(isPresented: $showingSupport) {
            // Its own path (`RoutedStack`), not the tab's this menu sits on.
            SupportRatesView().environment(\.routedSurface, nil).environment(\.sheetStack, true)
        }
        .sheet(isPresented: $showingSoil) {
            // Its own path (`RoutedStack`), not the tab's this menu sits on.
            SoilGuideView().environment(\.routedSurface, nil).environment(\.sheetStack, true)
        }
        .sheet(isPresented: $showingLunar) {
            // Its own path (`RoutedStack`), not the tab's this menu sits on.
            CalendarsView().environment(\.routedSurface, nil).environment(\.sheetStack, true)
        }
        // Each screen owns its own NavigationStack, the same shape AdminView
        // uses — see `AppSurface.menuScreen`, which the router's own menu
        // sheets (#714) go through too.
        .sheet(item: $presented) {
            $0.menuScreen()
        }
    }
}

extension AppSurface {
    /// This screen as the menu presents it: by a row's tap, or by the router
    /// for a route whose tab is not on the bar (`AppRouter.menuSheet`, #714),
    /// with that route on top.
    ///
    /// The «Затвори» does NOT belong to the screen (#119): every surface can
    /// be a tab root or a menu sheet depending on the farmer's bar, and only
    /// the presenter knows which. The flag says so, and
    /// `closeWhenPresentedFromMenu` — inside each stack, where a toolbar item
    /// can reach the bar — draws the button from it.
    ///
    /// Per-screen buttons were how Борса ended up with none: the five
    /// screens that START as tabs never needed one until the customiser
    /// could move them, and the four that start here had one that did
    /// nothing whenever they were moved onto the bar.
    ///
    /// And no `routedSurface` (#194): the menu sits on a tab, so the sheet
    /// would inherit that tab's surface and push onto ITS path. Its own stack
    /// is a sheet's root to the router instead (`sheetStack`), and says which
    /// screen it is (`sheetSurface`): a task opens on «Задачи» while that is
    /// up, and any other menu screen is closed for it first.
    @MainActor
    func menuScreen(opening route: AppRoute? = nil) -> some View {
        screen
            .environment(\.presentedFromMenu, true)
            .environment(\.routedSurface, nil)
            .environment(\.sheetStack, true)
            .environment(\.sheetSurface, self)
            .environment(\.openingRoute, route)
    }
}

extension View {
    /// Put the app menu in the TRAILING slot of this screen's navigation bar.
    ///
    /// An extension rather than five copies of the same `.toolbar` block, so
    /// placement cannot drift between tabs — the drift is silent, because
    /// nobody opens all five in a row.
    ///
    /// LEADING, on the owner's instruction (2026-10-01). It was leading
    /// first, moved to trailing in #68, and went back. The bottom-row editor that used to sit in this slot has gone with it —
    /// it now lives inside Админ, where the other settings are, rather than
    /// riding along on every screen. That leaves one glyph in the bar
    /// instead of two, which is also what gives a Bulgarian title back the
    /// width it was losing.
    ///
    /// Also the way out when the menu presented this screen — every surface
    /// with a menu is one that can be moved off the bar, so the two travel
    /// together and a new surface cannot get one without the other.
    func appMenu() -> some View {
        toolbar {
            ToolbarItem(placement: .topBarLeading) { AppMenuButton(extra: { EmptyView() }) }
        }
        .closeWhenPresentedFromMenu()
    }

    /// The menu, plus items belonging to THIS screen.
    func appMenu<Extra: View>(@ViewBuilder extra: @escaping () -> Extra) -> some View {
        toolbar {
            ToolbarItem(placement: .topBarLeading) { AppMenuButton(extra: extra) }
        }
        .closeWhenPresentedFromMenu()
    }

    /// «Затвори», lower left, when — and only when — the app menu presented
    /// this screen as a sheet.
    ///
    /// Apply it INSIDE the screen's `NavigationStack`, on the stack's root:
    /// that is where `dismiss` closes the sheet, and where the control goes
    /// when something is pushed over it. `.appMenu()` already applies it; the
    /// surfaces with no menu (Тенденции, Новини, Риск) call it directly.
    func closeWhenPresentedFromMenu() -> some View {
        modifier(MenuSheetClose())
    }
}

extension EnvironmentValues {
    /// Set by `AppMenuButton`'s sheet and by nothing else. FALSE BY DEFAULT
    /// is the half that matters for tab roots: `MainTabView` sets nothing, so
    /// a surface on the bar draws no «Затвори» — a button there would call
    /// `dismiss()` on a screen nothing presented, and do nothing.
    @Entry var presentedFromMenu = false
}

/// The #108 defect class, closed at the one place that knows.
///
/// A menu sheet with no «Затвори» cannot reliably be left: most surfaces are
/// full-height `List`s or `ScrollView`s, so a downward drag scrolls the
/// content and never reaches the sheet. #108 found that on Табло, #119 on
/// Борса — where the inbox's conversations are pushed inside the same sheet,
/// so they inherited it (their back button leads here, and now here has a
/// way out).
///
/// `dismiss` is read at the root the modifier is applied to, so it closes
/// the sheet rather than popping a pushed screen.
///
/// Lower left since 2026-11-19 (owner), as on every sheet — `floatingClose`.
/// It used to be a toolbar item at the TOP RIGHT, kept away from the menu
/// glyph at the top left (and on the left for Риск, whose «Застраховай» has
/// the right). Off the bar it competes with neither.
private struct MenuSheetClose: ViewModifier {
    @Environment(\.presentedFromMenu) private var presentedFromMenu
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content.floatingClose(shown: presentedFromMenu) { dismiss() }
    }
}


/// The row inside Админ that opens the bottom-row editor.
///
/// This was a toolbar glyph on all five tab roots. It is a SETTING — which
/// screens are in the bottom bar — and settings belong where the other
/// settings are, not in the bar of every screen that has nothing to do
/// with them.
struct TabCustomiserRow: View {
    @State private var editing = false

    var body: some View {
        Button {
            editing = true
        } label: {
            ValueRow {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    // The ONLY mark that this row opens something, and at
                    // `.tertiary` it measured 1.73:1 against a white row —
                    // invisible rather than subtle. A non-text control needs
                    // 3:1; `Palette.secondaryText` is 6.86:1.
                    .foregroundStyle(Palette.secondaryText)
            } label: {
                Label("Долна лента", systemImage: "square.grid.2x2")
            }
            // The whole row. A `.plain` button takes taps only on what it
            // draws, and the gap between the words and the chevron took
            // none: a tap in the middle of the row did nothing (found by
            // A11yShots tapping the row's centre, #714).
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Избира кои екрани са в долната лента")
        .sheet(isPresented: $editing) { TabCustomiserView() }
    }
}

/// The menu's groups (owner, 2026-11-16), in order.
enum MenuGroup: String, CaseIterable, Identifiable, Sendable {
    case farm, market, contact, knowledge
    var id: String { rawValue }

    var title: String {
        switch self {
        case .farm: "Стопанство"
        case .market: "Пазар"
        case .contact: "Връзка"
        case .knowledge: "Знания"
        }
    }

    var icon: String {
        switch self {
        case .farm: "leaf"
        case .market: "chart.line.uptrend.xyaxis"
        case .contact: "bell"
        case .knowledge: "book"
        }
    }
}

extension AppSurface {
    /// Which of the menu's groups the surface sits in when it is not on the
    /// bar (owner, 2026-11-16: four groups).
    var menuGroup: MenuGroup {
        switch self {
        case .journal, .tasks, .locations, .farmRisk, .dashboard, .calculator, .documents: .farm
        case .exchange, .trends, .promotions: .market
        case .news, .notifications: .contact
        // Never in the menu (`BottomTabsStore.permitted`); named for the switch.
        case .hubHome, .hubField, .hubProfile: .farm
        case .hubConversations: .contact
        }
    }
}
