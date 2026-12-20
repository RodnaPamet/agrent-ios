import SwiftUI

/// «Поле», the trial's field hub (agri-saas ADR 0003): «Карта», «Дневник» and
/// «Задачи». See `HubList` for how a hub opens its screens.
struct FieldHubView: View {
    var body: some View {
        RoutedStack {
            HubList(hub: .hubField, note: "Блоковете, дневникът и задачите на стопанството.",
                    surfaces: [.locations, .journal, .tasks]) { EmptyView() }
                .appMenu()
        }
    }
}
