import SwiftUI

/// A page the app can open by name that is neither a screen of the bar nor a
/// route (#909): the menu's own rows — «Машини», «Канали» and the rest — and
/// the pages behind Админ and Профил.
///
/// WHY EACH IS A SHEET OF ITS OWN, and not Админ with the page pushed on it.
/// Админ and Профил push views, not values, so nothing outside can push there;
/// and somebody who asks for «Потребители» asked for that page, and «Затвори»
/// takes them back to where they were rather than to a list they never opened.
///
/// The menu and Админ keep opening these from their own rows. This is the one
/// other way in, for whoever has a name and not a row: the assistant.
enum MenuPage: String, CaseIterable, Hashable, Sendable {
    // The menu's rows.
    case admin, machines, channels, invite, library, support, soil, calendars
    // Behind Админ and Профил.
    case profile, members, farmDetails, blockedPeople
    // Behind Админ, for the platform farm's owner and admins.
    case platformPrices, platformPromotions, platformCalendar, accessKeys
}

/// A page the router opened. A new identity for each opening, as `MenuSheet`.
struct MenuPageSheet: Identifiable {
    let id = UUID()
    let page: MenuPage
}

/// The page as a sheet's content, with the router told it may close it
/// (#714): by the page itself, by the `RoutedStack` at its root, or here.
struct MenuPageScreen: View {
    let page: MenuPage

    @State private var people = CurrentUserStore.shared
    /// Админ's own store, for the pages that read from it.
    @State private var store = AdminStore()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        switch page {
        // These three carry their own stack and `closesForRoutes`.
        case .admin: AdminView()
        case .machines: MachinesView()
        case .library: InspirationView()

        // A sheet's root, as the menu presents them.
        case .channels: asRoot(ChannelsView())
        case .invite:
            asRoot(InviteFarmerView(canInviteMechanisator: people.user?.permissions?.canAdmin == true))
        case .support: asRoot(SupportRatesView())
        case .soil: asRoot(SoilGuideView())
        case .calendars: asRoot(CalendarsView())

        // Pushed elsewhere, so they have no stack and no way out of their own.
        case .profile: standing(ProfileView())
        case .members: standing(MembersView(store: store).task { await store.load() })
        case .farmDetails: standing(FarmProfileView(store: store).task { await store.load() })
        case .blockedPeople: standing(BlockedPeopleView())
        case .platformPrices: standing(AdminPricesView())
        case .platformPromotions: standing(AdminPromotionsView())
        case .platformCalendar: standing(CalendarOverridesView())
        case .accessKeys: standing(AccessKeysAdminView())
        }
    }

    private func asRoot(_ screen: some View) -> some View {
        screen.environment(\.routedSurface, nil).environment(\.sheetStack, true)
    }

    private func standing(_ screen: some View) -> some View {
        NavigationStack {
            screen.floatingClose { dismiss() }
        }
        .closesForRoutes()
    }
}
