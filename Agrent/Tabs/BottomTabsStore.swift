import Foundation
import Observation

struct BottomTabsPayload: Encodable, Sendable {
    let order: [String]
}

@Observable
@MainActor
final class BottomTabsStore {
    static let shared = BottomTabsStore()

    /// nil means NEVER CHOSEN — draw the default. An empty array means
    /// deliberately cleared, which is a different thing and the server
    /// keeps them distinct in a nullable column. Collapsing the two is
    /// unrecoverable: "new user" and "user who removed everything" want
    /// opposite behaviour.
    private(set) var stored: [String]?

    /// Refreshed from `/api/auth/me` on every launch, alongside the
    /// order itself — and from the open farm's role, which is a farm's and
    /// not the person's (`adoptOperator`).
    private(set) var isOperator = false

    /// The bottom-bar trial's layout (agri-saas ADR 0003), from `/me`; nil
    /// outside the cohort. While set it REPLACES the bar for everyone but a
    /// mechanisator, and `stored` is left exactly as it was — neither applied
    /// nor written — so ending the trial gives the person's own bar back.
    private(set) var trialLayout: NavTrialLayout?

    private(set) var isSaving = false
    private(set) var saveFailure: String?

    private init() {}

    /// What the tab bar actually draws.
    ///
    /// Resolved on EVERY read, never cached as a decision. Ids the server
    /// holds that this app does not know — `/inventory` from the web — drop
    /// out here rather than anywhere earlier, so the same stored array can
    /// mean the right thing on two clients with different surfaces.
    ///
    /// ── «Начало» first, «Задачи» in the menu (owner, 2026-12-03, #714) ──
    ///
    /// For everyone but a mechanisator the phone draws «Начало», then the
    /// stored order without `/dashboard` and `/farm-tasks`, up to five
    /// (`AppSurface.phoneBar`). Applied HERE, on the read, because the order
    /// is the web's bar as well: the web keeps its «Табло» where the person
    /// put it, and its «Задачи».
    ///
    /// ── The trial (ADR 0003) ──
    ///
    /// A layout in force draws ITS bar instead, and never reads `stored`: the
    /// saved order is the person's and the trial must not consume it.
    var bottomTabs: [AppSurface] {
        if let trialLayout, !isOperator { return trialLayout.bar }
        return bar(for: stored)
    }

    /// The bar the phone draws from `order` — the stored one for
    /// `bottomTabs`, and the one a save would write for «Долна лента»'s
    /// preview (`arrangement`).
    func bar(for order: [String]?) -> [AppSurface] {
        let allowed = permitted
        guard let order else { return AppSurface.fallback(isOperator: isOperator) }
        let resolved = order
            .compactMap(AppSurface.init(rawValue:))
            .filter { allowed.contains($0) }
        // Everything the reader chose is unavailable here. Falling back is
        // better than an empty tab bar, which is not a preference anyone
        // expressed — it is the absence of one this client can honour.
        //
        // Over the WHOLE order, «Начало» and «Задачи» included: an order of
        // those two alone is a choice this phone can read, and draws as
        // «Начало» alone, as the web draws fewer than five.
        guard !resolved.isEmpty else { return AppSurface.fallback(isOperator: isOperator) }
        // A mechanisator's bar is never drawn (their one screen is); it is
        // what their menu is worked out from, and stays as it was.
        if isOperator { return Array(resolved.prefix(AppSurface.capacity)) }
        return AppSurface.phoneBar(resolved)
    }

    /// The surfaces this member can actually reach, resolved ON EVERY
    /// READ rather than once at save time.
    ///
    /// A stored order is a PREFERENCE, never a grant. A role can change
    /// server-side long after a bar was saved, so a list validated only
    /// when written would keep showing a former owner tabs that now 403.
    /// Filtering here means the bar is correct the first time the app
    /// opens after the change, with nothing to migrate.
    ///
    /// The four hubs only while the hub layout is in force: outside it they
    /// are not screens anyone can reach, so they are on neither the bar nor
    /// the menu.
    var permitted: Set<AppSurface> {
        let hubs = !isOperator && trialLayout == .hubs
        return Set((isOperator
            ? AppSurface.allCases.filter(\.isOperatorAllowed)
            : AppSurface.allCases).filter { hubs || !$0.isHub })
    }

    /// The surfaces NOT in the bottom row, for the app menu.
    ///
    /// This is what makes the customiser safe. Without it, removing
    /// Дневник from the bar would make the diary unreachable — a
    /// preference control that can strand a feature is a trap, not a
    /// setting. Everything off the bar is in the menu, always.
    var overflow: [AppSurface] {
        let shown = Set(bottomTabs.map(\.id))
        // Over `permitted`, not `allCases`. The invariant is "bar ∪ menu
        // is everything this member can reach" — putting a 403 in the
        // menu instead of the bar would move the error rather than
        // prevent it.
        return AppSurface.allCases.filter {
            permitted.contains($0) && !shown.contains($0.id)
        }
    }

    #if DEBUG
    /// The raw stored value, so a test can assert that `[]` and `nil` stay
    /// different — the distinction is invisible through `bottomTabs`,
    /// which resolves both to the default.
    var storedForTesting: [String]? { stored }
    #endif

    func adopt(_ order: [String]?, isOperator: Bool = false, trial: NavTrialLayout? = nil) {
        stored = order
        self.isOperator = isOperator
        trialLayout = trial
    }

    /// The cohort switched layouts on this phone (`NavTrialSwitch`). The
    /// layout only: `stored` is not the trial's.
    func adoptTrial(_ layout: NavTrialLayout?) {
        trialLayout = layout
    }

    /// The open farm's role changed under the same `/me` — a farm switch, or
    /// the farm list saying (agrent-ios#179). The flag only: `stored` may hold
    /// an order saved since `/me` answered.
    func adoptOperator(_ isOperator: Bool) {
        self.isOperator = isOperator
    }

    /// Never chosen, not an operator, nothing pending — part of
    /// `SessionReset`. The order is the departing USER's (it came from their
    /// `/me`), and so is the operator flag; the next account's arrives with
    /// its own `/me`.
    func reset() {
        stored = nil
        isOperator = false
        trialLayout = nil
        isSaving = false
        saveFailure = nil
    }

    /// The web's default order, `DEFAULT_BOTTOM_TAB_SUFFIXES` in agri-saas
    /// `src/lib/nav/resolve-bottom-tabs.ts`: what the web draws for a person
    /// who never arranged a bar, so what a first save from the phone merges
    /// into (`savedOrder`). A copy, spelled through `AppSurface`'s own ids;
    /// if the web's default changes, change it here
    /// (`docs/bottom-tab-order.md` there calls any such change a two-client
    /// one).
    static let webDefault = [AppSurface.dashboard, .tasks, .locations, .journal, .exchange].map(\.rawValue)

    /// The server's own cap on a stored order (`BottomTabOrder`, maxItems
    /// 12). The phone draws five; the ids it keeps for the web ride along.
    static let serverLimit = 12

    /// What a save of the bar `surfaces` writes (owner, 2026-12-03, #714).
    ///
    /// The order is the WEB's bar too, and the phone does not show all of
    /// it: «Задачи» is never on the phone's bar, the web has ids this app
    /// does not know, «Начало» cannot be moved here, and a sixth choice is
    /// past the phone's five. A save that wrote only what the phone shows
    /// would take all of those off the person's web bar — Задачи first,
    /// which the web's default has second.
    ///
    /// So the person's arrangement fills the order, and every stored id the
    /// phone did not show them goes back at its previous index (or at the
    /// end, when the order is shorter now). An id the person took off the bar
    /// here is gone; one they added from «В менюто» is theirs to place. Never
    /// chosen means the web's default is what the web draws, so that is what
    /// the save merges into.
    ///
    /// `shown` is what «Долна лента» showed as on the bar: the bar as drawn,
    /// and whatever a removal brought up into it (`arrangement`). A screen
    /// further along the web's bar that the editor never showed there keeps
    /// its place; one it showed and the person removed is gone.
    ///
    /// Pure, so a test can hold it without a request (no write leaves a
    /// test).
    func savedOrder(for surfaces: [AppSurface], shown: Set<AppSurface>? = nil) -> [String] {
        let chosen = Array(surfaces.filter(\.isChoosable).prefix(AppSurface.capacity - 1).map(\.rawValue))
        // `bar(for: stored)`, not `bottomTabs`: during the trial the bar drawn
        // is the trial's, and the editor arranges the person's own.
        let shownIDs = Set((shown ?? Set(bar(for: stored))).filter(\.isChoosable).map(\.rawValue))
        let before = stored ?? Self.webDefault
        var order = chosen
        for (index, id) in before.enumerated() where !shownIDs.contains(id) && !chosen.contains(id) {
            order.insert(id, at: min(index, order.count))
        }
        // Over the server's cap only when the web had filled its twelve with
        // ids this phone never showed: the last of those go, never the
        // person's own choice.
        while order.count > Self.serverLimit,
              let last = order.lastIndex(where: { !chosen.contains($0) }) {
            order.remove(at: last)
        }
        // Never `[]`: on the web that is «no bar at all», and this app only
        // ever meets it (docs/bottom-tab-order.md in agri-saas). «Долна лента»
        // cannot save «Начало» alone; were it ever asked to, «Начало» is the
        // bar the phone was showing.
        return order.isEmpty ? [AppSurface.start.rawValue] : order
    }

    /// The screens after «Начало» on the bar that saving `chosen` would draw:
    /// what «Долна лента» shows after each change (#714).
    ///
    /// `chosen` itself, unless the stored order holds more screens than the
    /// phone's five show — a bar arranged on the web, or one saved here
    /// before «Начало» took a place. Those keep their places on a save, so a
    /// removal brings the next of them up into the phone's bar. Shown in the
    /// editor before «Запази», not found on the bar after it.
    func arrangement(of chosen: [AppSurface], shown: Set<AppSurface>) -> [AppSurface] {
        bar(for: savedOrder(for: [AppSurface.start] + chosen, shown: shown)).filter(\.isChoosable)
    }

    /// The screens the stored order holds past the phone's five, that the
    /// person may have on the bar: on the web's bar, and listed «В менюто»
    /// here, until a removal brings one up (`arrangement`).
    var pastTheBar: [AppSurface] {
        guard let stored, !isOperator else { return [] }
        let drawn = Set(bar(for: stored))
        let allowed = permitted
        return stored.compactMap(AppSurface.init(rawValue:))
            .filter { $0.isChoosable && allowed.contains($0) && !drawn.contains($0) }
    }

    /// Returns whether the write landed.
    ///
    /// The caller needs to know. A sheet that dismisses on failure takes
    /// the only place the error is shown away with it — see
    /// `TabCustomiserView`, where it did exactly that.
    @discardableResult
    func save(_ surfaces: [AppSurface], shown: Set<AppSurface>? = nil) async -> Bool {
        let order = savedOrder(for: surfaces, shown: shown)
        let previous = stored
        // Optimistic: the bar redraws immediately and rolls back if the
        // write is refused. A tab bar that waits on a round trip before
        // moving feels broken on a field connection.
        stored = order
        isSaving = true
        saveFailure = nil
        let epoch = SessionEpoch.current
        defer { if SessionEpoch.isCurrent(epoch) { isSaving = false } }
        do {
            _ = try await APIClient.shared.put(
                BottomTabsAPI.path,
                body: BottomTabsPayload(order: order),
                as: EmptyResponse.self
            )
            return true
        } catch {
            // A rollback that lands after Изход would restore the departing
            // user's bar for the next one.
            guard SessionEpoch.isCurrent(epoch) else { return false }
            stored = previous
            saveFailure = UserMessage.text(for: error)
            return false
        }
    }
}

enum BottomTabsAPI {
    static let path = "/api/account/bottom-tabs"
}

/// For endpoints whose body is not read. Decodes anything, including an
/// empty body, so a 204 does not become a decode failure.
struct EmptyResponse: Decodable, Sendable {
    init(from decoder: Decoder) throws {}
    init() {}
}
