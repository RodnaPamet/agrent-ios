import SwiftUI

/// «Кога да Ви известяваме»: one choice for each farm (#926).
struct FarmNotificationsView: View {
    static let title = "Кога да Ви известяваме"

    @State private var store = FarmNotificationsStore()

    var body: some View {
        Group {
            switch store.farms {
            case .loading:
                ProgressView("Зареждане…").frame(maxWidth: .infinity, maxHeight: .infinity).pageBackground()
            case .failed(let message):
                ErrorState(message: message) { await store.load() }.pageBackground()
            case .loaded(let farms, _):
                page(farms)
            }
        }
        .inlineTitle(Self.title)
        .task { if store.farms.value == nil { await store.load() } }
        .onChange(of: store.failure) { _, failure in
            if let failure { AccessibilityNotification.Announcement(failure).post() }
        }
    }

    private func page(_ farms: [FarmNotificationsAPI.Farm]) -> some View {
        PageForm {
            Section {
                ForEach(farms) { farm in
                    MenuPicker(farm.farmName, selection: Binding(
                        get: { farm.delivery },
                        set: { raw in
                            guard let choice = FarmNotificationsAPI.Delivery(rawValue: raw) else { return }
                            Task { await store.choose(choice, for: farm) }
                        }), value: farm.choice?.title ?? farm.delivery) {
                            ForEach(FarmNotificationsAPI.Delivery.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                        }
                        .disabled(store.saving.contains(farm.id))
                }
            } header: {
                SectionHeader("Стопанства")
            } footer: {
                SectionFooter {
                    VStack(alignment: .leading, spacing: 4) {
                        if let failure = store.failure { Text(failure).foregroundStyle(Palette.error) }
                        if farms.count > 1 {
                            Text("Личните съобщения и каналите не са към едно стопанство. За тях важи най-тихият Ви избор.")
                        }
                    }
                }
            }
            Section {
                ForEach(FarmNotificationsAPI.Delivery.allCases, id: \.self) { delivery in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(delivery.title).font(.subheadline.weight(.semibold))
                        Text(delivery.help).font(.footnote).foregroundStyle(Palette.secondaryText)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                }
            } footer: {
                SectionFooter {
                    FoldedNote("Важи за телефона и за браузъра. Имейлите не зависят от този избор.")
                }
            }
        }
    }
}
