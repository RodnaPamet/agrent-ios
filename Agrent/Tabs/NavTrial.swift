import Foundation
import Observation

/// The bottom-bar trial (agri-saas ADR 0003, owner ruling 2026-12-20).
///
/// Two layouts, tried on device by the cohort (the owner's farm and the test
/// farm) behind the runtime flag `nav.hub-trial`; the owner picks one after
/// two rounds. Everyone outside the cohort gets `nil` from `/me` and keeps the
/// bar they have.
///
/// ── The saved order is not touched ──
///
/// While a layout is set it REPLACES the bar; `User.bottomTabOrder` is neither
/// applied nor written (`BottomTabsStore.bottomTabs`). So the flag flips as a
/// pure render switch both ways: when the trial ends, `/me` says nil and the
/// person's own bar is back exactly as it was. «Долна лента» still edits the
/// saved order, which applies after the trial.
///
/// The raw values are the server's enum (`NavTrialLayout` in agri-saas
/// `src/lib/nav/hub-trial.ts`), shared verbatim.
enum NavTrialLayout: String, Codable, CaseIterable, Sendable {
    /// Layout A, «по употреба»: the five most-opened screens.
    case usage = "USAGE"
    /// Layout B, «центрове»: Начало, Поле, Борса, Разговори, Профил.
    case hubs = "HUBS"

    var label: String {
        switch self {
        case .usage: "По употреба"
        case .hubs: "Центрове"
        }
    }

    var hint: String {
        switch self {
        case .usage: "Карта, Дневник, Дом, Борса и Калкулатор — най-отваряните екрани."
        case .hubs: "Начало, Поле, Борса, Разговори и Профил — всеки събира няколко екрана."
        }
    }

    /// The bar this layout draws for everyone but a mechanisator, whose one
    /// screen the trial never changes.
    ///
    /// Layout A is the web's order (Карта, Дневник, Борса, Калкулатор,
    /// Табло) laid out as every phone bar is (`AppSurface.phoneBar`): «Дом» in
    /// the middle under the gold ring (#802), the other four in usage order.
    /// The web puts «Табло» fifth; the phone's own rule for «Дом» wins here,
    /// as it does for a saved order.
    var bar: [AppSurface] {
        switch self {
        case .usage: AppSurface.phoneBar([.locations, .journal, .exchange, .calculator])
        case .hubs: [.hubHome, .hubField, .exchange, .hubConversations, .hubProfile]
        }
    }
}

enum NavTrialAPI {
    static let path = "/api/account/nav-trial"
    static let flag = "nav.hub-trial"

    /// Answers 200 `{ layout }`, and 404 outside the cohort.
    static func set(_ layout: NavTrialLayout) async throws -> NavTrialLayout {
        struct Body: Encodable { let layout: NavTrialLayout }
        struct Answer: Decodable { let layout: NavTrialLayout }
        let data = try await APIClient.shared.putReturningData(path, body: Body(layout: layout))
        return try await APIClient.shared.decode(data, as: Answer.self).layout
    }
}

/// The cohort's choice between the two layouts, on Профил and the «Профил»
/// hub. The bar follows on the write, optimistically, and goes back if the
/// server refuses — the `ChannelDigestSwitch` shape.
@MainActor
@Observable
final class NavTrialSwitch {
    private(set) var saving = false
    private(set) var failure: String?
    var showsFailure = false

    private let store: BottomTabsStore
    private let send: @MainActor (NavTrialLayout) async throws -> NavTrialLayout

    init(store: BottomTabsStore = .shared,
         send: @escaping @MainActor (NavTrialLayout) async throws -> NavTrialLayout = { try await NavTrialAPI.set($0) }) {
        self.store = store
        self.send = send
    }

    /// What the bar shows now; nil outside the trial (the switch is not drawn).
    var layout: NavTrialLayout? { store.trialLayout }

    func set(_ wanted: NavTrialLayout) async {
        guard let before = store.trialLayout, wanted != before, !saving else { return }
        store.adoptTrial(wanted)
        saving = true
        defer { saving = false }
        do {
            store.adoptTrial(try await send(wanted))
            failure = nil
        } catch {
            store.adoptTrial(before)
            failure = UserMessage.text(for: error)
            showsFailure = true
        }
    }

    static let title = "Долна лента — изпитание"
    static let note = "Изпробвате две подредби на долната лента. Вашата собствена подредба е запазена и се връща, когато изпитанието приключи."
    static let failedTitle = "Подредбата не е сменена"
}
