import SwiftUI

/// «Разговори», the trial's conversations hub (agri-saas ADR 0003): «Канали»
/// and «Съобщения» — the exchange inbox, where direct messages live (P8.4).
struct ConversationsHubView: View {
    @State private var flags = FeatureFlags.shared
    @State private var tabs = BottomTabsStore.shared
    @State private var unread = ExchangeUnreadStore.shared
    @State private var channelUnread = ChannelUnreadStore.shared
    @State private var showingChannels = false

    var body: some View {
        RoutedStack {
            HubList(hub: .hubConversations, note: "Каналите и съобщенията — на едно място.", surfaces: []) {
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
            .appMenu()
        }
        .sheet(isPresented: $showingChannels) {
            // Its own path (`RoutedStack`), not this hub's.
            ChannelsView().environment(\.routedSurface, nil).environment(\.sheetStack, true)
        }
    }
}
