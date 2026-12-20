import SwiftUI

/// «Начало», the trial's home hub (agri-saas ADR 0003): «Дом», «Новини» and
/// «Тенденции». See `HubList` for how a hub opens its screens.
struct HomeHubView: View {
    var body: some View {
        RoutedStack {
            HubList(hub: .hubHome, note: "Дом, новини и тенденции на пазара.",
                    surfaces: [.dashboard, .news, .trends]) { EmptyView() }
                .appMenu()
        }
    }
}
