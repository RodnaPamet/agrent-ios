import SwiftUI

// The four hubs of the bottom-bar trial's layout B (agri-saas ADR 0003,
// owner ruling 2026-12-20): «Начало», «Поле», «Разговори» and «Профил», each a
// launcher over the screens it holds — the web's `/hubs/*` pages, mirrored.
//
// A hub OPENS its screens; it does not embed them. Every screen is a stack of
// its own (`RoutedStack`), and a stack inside a stack is the thing SwiftUI does
// not do, so a hub's row opens the screen as the menu does (`openFromMenu`),
// and the inbox — an `AppRoute` — goes on the hub's own stack.
//
// A hub offers only what the person can reach (`BottomTabsStore.permitted`),
// as the menu does: a launcher row that 403s is a trap.

struct HubHomeView: View {
    var body: some View {
        HubScreen(hub: .hubHome, note: "Дом, новини и тенденции на пазара.",
                  surfaces: [.dashboard, .news, .trends]) { EmptyView() }
    }
}

struct HubFieldView: View {
    var body: some View {
        HubScreen(hub: .hubField, note: "Блоковете, дневникът и задачите на стопанството.",
                  surfaces: [.locations, .journal, .tasks]) { EmptyView() }
    }
}

struct HubConversationsView: View {
    @State private var flags = FeatureFlags.shared
    @State private var tabs = BottomTabsStore.shared
    @State private var unread = ExchangeUnreadStore.shared
    @State private var channelUnread = ChannelUnreadStore.shared
    @State private var showingChannels = false

    var body: some View {
        HubScreen(hub: .hubConversations, note: "Каналите и съобщенията — на едно място.", surfaces: []) {
            Section {
                if flags.isOn(ChannelsAPI.flag) {
                    Button {
                        showingChannels = true
                    } label: {
                        Label(MessagingPolicy.counted("Канали", unread: channelUnread.total),
                              systemImage: "bubble.left.and.text.bubble.right")
                    }
                    .accessibilityInputLabels(A11y.spokenNames("Канали", "Channels"))
                }
                // The inbox of exchange threads and direct messages (P8.4):
                // an `AppRoute`, on this hub's own stack.
                if tabs.permitted.contains(.exchange) {
                    NavigationLink(value: AppRoute.exchangeInbox) {
                        Label(MessagingPolicy.counted("Съобщения", unread: unread.count),
                              systemImage: "envelope")
                    }
                    .accessibilityInputLabels(A11y.spokenNames("Съобщения", "Messages"))
                }
            }
            .pageRow()
        }
        .sheet(isPresented: $showingChannels) {
            // Its own path (`RoutedStack`), not this hub's.
            ChannelsView().environment(\.routedSurface, nil).environment(\.sheetStack, true)
        }
    }
}

struct HubProfileView: View {
    @State private var showingAdmin = false

    var body: some View {
        HubScreen(hub: .hubProfile, note: "Профилът, стопанството и настройките.",
                  surfaces: [.notifications]) {
            Section {
                // Админ is the way to Профил, the farm's settings and Изход
                // on this phone, for every role (`AppMenuButton`).
                Button {
                    showingAdmin = true
                } label: {
                    Label("Админ", systemImage: "person.2")
                }
            }
            .pageRow()
            NavTrialSection()
        }
        .sheet(isPresented: $showingAdmin) { AdminView() }
    }
}

/// A hub's page: its note, the screens it opens, then its own rows.
private struct HubScreen<Extra: View>: View {
    let hub: AppSurface
    let note: String
    let surfaces: [AppSurface]
    @ViewBuilder var extra: Extra

    @State private var tabs = BottomTabsStore.shared
    /// The screen opened here when the router cannot (a sheet is up).
    @State private var presented: AppSurface?
    @Environment(AppRouter.self) private var router: AppRouter?

    private var reachable: [AppSurface] { surfaces.filter { tabs.permitted.contains($0) } }

    var body: some View {
        RoutedStack {
            List {
                Section {
                    ForEach(reachable) { surface in
                        Button {
                            open(surface)
                        } label: {
                            Label(surface.label, systemImage: surface.icon)
                        }
                        .accessibilityInputLabels(A11y.spokenNames(surface.label))
                    }
                } footer: {
                    SectionFooter { Text(note) }
                }
                .pageRow()
                extra
            }
            .pageBackground()
            .navigationTitle(hub.label)
            .appMenu()
        }
        .sheet(item: $presented) { $0.menuScreen() }
    }

    /// As the menu opens a screen: through the router's sheet, or this one.
    private func open(_ surface: AppSurface) {
        if let router, router.openFromMenu(surface) { return }
        presented = surface
    }
}

/// The cohort's switch between the trial's two layouts (agri-saas ADR 0003):
/// on Профил and on the «Профил» hub, and nowhere outside the trial.
struct NavTrialSection: View {
    @State private var tabs = BottomTabsStore.shared
    @State private var trial = NavTrialSwitch()

    var body: some View {
        if let layout = tabs.trialLayout, !tabs.isOperator {
            Section {
                Picker(NavTrialSwitch.title, selection: Binding(
                    get: { layout },
                    set: { wanted in Task { await trial.set(wanted) } }
                )) {
                    ForEach(NavTrialLayout.allCases, id: \.self) { option in
                        Text(option.label).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(trial.saving)
                .accessibilityInputLabels(A11y.spokenNames(NavTrialSwitch.title, "Лента", "Bottom bar"))
            } header: {
                SectionHeader(NavTrialSwitch.title)
            } footer: {
                SectionFooter {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(layout.hint)
                        Text(NavTrialSwitch.note)
                    }
                }
            }
            .pageRow()
            .alert(NavTrialSwitch.failedTitle, isPresented: Bindable(trial).showsFailure,
                   presenting: trial.failure) { _ in
                Button("Затвори", role: .cancel) {}
            } message: { failure in
                Text(failure)
            }
        }
    }
}
