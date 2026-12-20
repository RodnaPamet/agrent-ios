import SwiftUI

/// «Профил», the trial's account hub (agri-saas ADR 0003): Админ — the
/// phone's way to Профил, the farm's settings and Изход, for every role —
/// «Известия», and the switch between the trial's two layouts.
struct ProfileHubView: View {
    @State private var showingAdmin = false

    var body: some View {
        RoutedStack {
            HubList(hub: .hubProfile, note: "Профилът, стопанството и настройките.",
                    surfaces: [.notifications]) {
                Section {
                    Button {
                        showingAdmin = true
                    } label: {
                        Label("Админ", systemImage: "person.2")
                    }
                }
                .pageRow()
                NavTrialSection()
            }
            .appMenu()
        }
        .sheet(isPresented: $showingAdmin) { AdminView() }
    }
}
