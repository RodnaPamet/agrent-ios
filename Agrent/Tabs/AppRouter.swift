import Observation
import SwiftUI

/// Which tab is selected, and what each tab on the bar has pushed
/// (agrent-ios#194, P4.5).
///
/// ── Owned by `MainTabView`, not shared ──
///
/// A path holds models from ONE farm. `FarmGate` rebuilds `MainTabView` for
/// each farm (`.id(farm.slug)`) and sign-out removes it, so a router that
/// lives there starts empty for every farm and every person by construction:
/// no listing from the last farm left on a stack, and no singleton for
/// `SessionReset` to have to remember.
///
/// ── A `NavigationPath`, not `[AppRoute]` ──
///
/// A stack that pushes values must push NOTHING else — SwiftUI's two ways of
/// pushing, a view inside the link and a value on the path, don't mix. So
/// every push inside a tab is a value, and not every value can be an
/// `AppRoute`: a parcel's history cards open lists that share the history
/// screen's own store, which nothing outside that screen should hold. The
/// type-erased path takes the screen's own value beside the app's routes.
///
/// ── The app opens on «Дом» (owner, 2026-12-03, #714) ──
///
/// At every cold start and every farm switch — both build a new router —
/// and back from the background on whatever tab was open, as this router
/// simply lives on. Until a tab is chosen (by the person, or by a link that
/// selects one) every bar adopted keeps the app on «Дом», so a `/me` that
/// answers late cannot move it. A mechanisator's bar has no «Дом», and
/// their one screen opens as before.
///
/// ── A link or a notification lands where it can be seen (#714) ──
///
/// A sheet covers the bar, so a route opened under one is out of sight. The
/// owner's rule (2026-12-03): open it in the open sheet when that sheet is
/// its own screen — a task on «Задачи» — or close the sheets first and then
/// open it. So every sheet whose way out is «Затвори» tells the router it is
/// up (`coverAppeared`): a menu screen, «Канали», the calendars and the soil
/// guide through the `RoutedStack` at their root, and Админ, «Машини»,
/// «Вдъхновение», the assistant and the other sheets for reading through
/// `closesForRoutes()`. Those the router may close: nothing is lost there
/// that a tap cannot open again.
///
/// A sheet that tells the router nothing is a form, a question or a picker,
/// and may hold what the person typed, so a route NEVER closes it. UIKit
/// says how many sheets are up (`PresentedSheets`), which is how the router
/// knows one of those is among them: the route waits, the router looks again
/// every quarter of a second, and it goes on as soon as that sheet has gone.
@Observable
@MainActor
final class AppRouter {
    /// What each tab has pushed, innermost last. A tab with no entry is at
    /// its root.
    var paths: [AppSurface: NavigationPath] = [:]

    /// One tab's path, as `RoutedStack` binds it: empty when nothing is
    /// pushed, and back to no entry at all when the stack is popped to its
    /// root, so "no entry" keeps meaning "at the root".
    ///
    /// A subscript of its own because a binding can't reach
    /// `paths[surface, default: …]`: a key path's subscript arguments must be
    /// `Hashable`, and `default:` is a closure.
    subscript(path surface: AppSurface) -> NavigationPath {
        get { paths[surface] ?? NavigationPath() }
        set { paths[surface] = newValue.isEmpty ? nil : newValue }
    }

    /// The bar as last adopted, in order.
    private(set) var bar: [AppSurface]

    /// The screens the menu opens as sheets, as last adopted: where a route
    /// whose tab is not on the bar opens (#714). Empty for a mechanisator,
    /// whose every route opens on their one screen, as it always has.
    private(set) var menu: [AppSurface]

    /// A mechanisator's app: one screen and no bar (`MechanisatorHomeView`).
    var onOneScreen: Bool { bar == [MechanisatorHomeView.surface] }

    /// A menu screen the router opened for a route (#714), which
    /// `MainTabView` presents as the menu presents its own.
    var menuSheet: MenuSheet?

    /// A page of the menu or of Админ the router opened by name (#909), which
    /// `MainTabView` presents as a sheet of its own.
    var menuPage: MenuPageSheet?

    /// The conversation, opened for a file that came from another app (#911),
    /// which `MainTabView` presents as a sheet of its own.
    var fileSheet: FileSheet?
    /// The record form `MainTabView` opens after the file's sheet, from when
    /// it is chosen: there is no moment between the two.
    var recordFormIsUp = false

    /// Whether one of the app's own top-level sheets hides a screen of this
    /// bar tab. Never for one with no tab: it is INSIDE such a sheet, so the
    /// sheet being up is how it is seen at all.
    func covers(_ surface: AppSurface?) -> Bool {
        surface != nil && (menuSheet != nil || menuPage != nil || fileSheet != nil || recordFormIsUp)
    }

    private var selected: AppSurface

    /// A tab was chosen since this router was built — a press, or a link
    /// that opened on its tab. Until then every adopted bar keeps the app on
    /// «Дом». Not observed: no view draws from it.
    @ObservationIgnored private var tabChosen = false

    /// The sheets up over the bar that said so, frontmost last (#714). Not
    /// observed: no view draws from it.
    @ObservationIgnored private var covers: [Cover] = []

    /// Where the last link or notification asked to go, until it is shown.
    /// One at a time: the latest is what the person just asked for.
    @ObservationIgnored private var waiting: Destination?

    /// The covers asked to close for `waiting`, so none is asked twice.
    @ObservationIgnored private var closing: Set<UUID> = []

    /// A look again is booked (`later`), so no second one is.
    @ObservationIgnored private var lookAgainBooked = false

    /// How many sheets UIKit has up over the window: `PresentedSheets`, or a
    /// test's count.
    @ObservationIgnored private let presented: @MainActor () -> Int

    /// Runs a step a moment later: a quarter of a second, or when a test
    /// says.
    @ObservationIgnored private let later: @MainActor (@escaping @MainActor () -> Void) -> Void

    /// How many times the bar has written the selection. `TabBarPressObserver`
    /// compares it across a press to learn whether the bar answered (#305).
    /// Not observed: no view draws from it.
    @ObservationIgnored private(set) var selectionWrites = 0

    /// Each press of the bar, once — a late echo of a finished press is not a
    /// second one. For the seed burst (`SeedBurst`).
    @ObservationIgnored var onBarPress: (@MainActor (AppSurface) -> Void)?

    /// A press the app finished for the bar, and when — see `finishPress`.
    @ObservationIgnored private var finished: (surface: AppSurface, at: Date)?
    @ObservationIgnored private let now: () -> Date

    /// How long after `finishPress` the bar's own write for the same tab is
    /// still that press, arriving late.
    static let latePress: TimeInterval = 1

    init(
        bar: [AppSurface],
        menu: [AppSurface] = [],
        now: @escaping () -> Date = Date.init,
        presented: @escaping @MainActor () -> Int = PresentedSheets.count,
        later: @escaping @MainActor (@escaping @MainActor () -> Void) -> Void = AppRouter.inAQuarterSecond
    ) {
        self.bar = bar
        self.menu = menu
        self.now = now
        self.presented = presented
        self.later = later
        selected = Self.landing(on: bar)
    }

    /// The router for the bar and the menu as `tabs` has them now; a
    /// mechanisator's menu opens nothing for a route (see `menu`).
    convenience init(tabs: BottomTabsStore) {
        self.init(bar: tabs.bottomTabs, menu: tabs.isOperator ? [] : tabs.overflow)
    }

    /// Where the app is on `bar` before anyone chose: «Дом» wherever it
    /// sits, else the bar's first tab (a mechanisator's one screen).
    static func landing(on bar: [AppSurface]) -> AppSurface {
        bar.contains(AppSurface.start) ? AppSurface.start : bar.first ?? AppSurface.start
    }

    /// The selected tab, as `TabView(selection:)` reads and writes it.
    ///
    /// Choosing the tab that is ALREADY selected pops it to its root — what a
    /// re-tap does in every iOS app with tabs. `TabView` writes the selection
    /// on a re-tap as well, and that write is the only sign of the gesture
    /// (checked on a simulator's tab bar, 2026-10-08).
    var tab: AppSurface {
        get { selected }
        set {
            selectionWrites += 1
            tabChosen = true
            // The bar answering, late, a press the app has already finished
            // for it. One press is one selection: taken as a second, it would
            // be a re-tap, and pop the tab the person has just arrived on.
            if let finished, finished.surface == newValue, now().timeIntervalSince(finished.at) < Self.latePress {
                self.finished = nil
                return
            }
            finished = nil
            onBarPress?(newValue)
            if newValue == selected { paths[newValue] = nil }
            selected = newValue
        }
    }

    /// Select `surface` for a press the bar took and did not act on (#305):
    /// what the bar's own write would have done, a re-tap's pop included.
    func finishPress(on surface: AppSurface) {
        guard bar.contains(surface) else { return }
        tabChosen = true
        finished = (surface, now())
        onBarPress?(surface)
        if surface == selected { paths[surface] = nil }
        selected = surface
    }

    /// The bar changed: the customiser, or `/me` bringing the saved order —
    /// with the menu that goes with it.
    func adoptBar(_ newBar: [AppSurface], menu newMenu: [AppSurface] = []) {
        bar = newBar
        menu = newMenu
        // A tab that left the bar is drawn by the menu from now on, as a
        // sheet with a stack of its own. Its pushes kept here would reappear,
        // out of nowhere, the day it came back to the bar.
        paths = paths.filter { newBar.contains($0.key) }
        // Nobody chose yet: «Дом», whenever the bar arrives (#714). A
        // chosen tab stays chosen while it is on the bar.
        if !tabChosen || !newBar.contains(selected) {
            selected = Self.landing(on: newBar)
        }
    }

    /// Show `route`: the way in for a link (#206) or a notification (P7.7).
    ///
    /// Always where the person can see it (#714):
    ///   - nothing over the bar: on its tab, as the only screen pushed; or,
    ///     when its screen is in the menu, that screen opened as the menu
    ///     opens it, with the route on top (a task on «Задачи», which the
    ///     phone keeps in the menu); or, for a mechanisator, on top of their
    ///     one screen.
    ///   - its own screen is up as a sheet: on it, as the only screen
    ///     pushed, with whatever is over it closed.
    ///   - other sheets with «Затвори» are up: closed first, then as above.
    ///   - a form, a question or a picker is up: after it, never instead of
    ///     it (see the type's header).
    func open(_ route: AppRoute) {
        reveal(.route(route))
    }

    /// Show a screen itself, at its root — an assistant answer's link to a
    /// page (#714) — by the same rules as `open(_:)`.
    func open(surface: AppSurface) {
        reveal(.surface(surface))
    }

    /// Show a page that is on no tab (#909) — Админ, «Машини», «Потребители» —
    /// by the same rules as `open(_:)`.
    func open(page: MenuPage) {
        reveal(.page(page))
    }

    /// Show the conversation for a file sent to the app (#911), by the same
    /// rules as `open(_:)`: a form the person has open is finished first.
    /// `page` is what they were looking at, when it comes back over that: read
    /// before the sheet is up, for the questions asked in it.
    func openForFile(from page: AssistantPageContext? = nil) {
        reveal(.file(page))
    }

    /// Something is up that the router may not close: a form, a question, a
    /// picker. Whatever is asked for now waits for it, so whoever asks can say
    /// so instead of seeming to do nothing.
    var waitsForAForm: Bool { presented() > covers.count }

    /// A sheet whose way out is «Затвори» is up (#714): `close` is what that
    /// «Затвори» does, and `stack` is the `RoutedStack` at its root, if it
    /// has one. Again on a second appearance, which moves it to the front.
    func coverAppeared(_ id: UUID, close: @escaping @MainActor () -> Void, stack: CoverStack? = nil) {
        covers.removeAll { $0.id == id }
        covers.append(Cover(id: id, close: close, stack: stack))
    }

    /// That sheet has gone — and a route waiting for it goes on.
    func coverGone(_ id: UUID) {
        covers.removeAll { $0.id == id }
        if waiting != nil { step() }
    }

    private func reveal(_ destination: Destination) {
        waiting = destination
        closing = []
        step()
    }

    /// One step towards `waiting`; another a moment later while it cannot
    /// be shown yet.
    private func step() {
        guard let destination = waiting else { return }
        // UIKit's count is the truth about what is up; the covers say which
        // of it the router may close.
        let up = presented()
        if up == 0 {
            waiting = nil
            show(destination)
            return
        }
        // More up than said so: a form, a question, a picker. It may hold
        // what the person typed, so it is never closed for a route — the
        // route waits for the person to be done there.
        guard up <= covers.count else { return lookAgain() }
        if let home = destination.home,
           let own = covers.lastIndex(where: { $0.stack?.surface == home }),
           let stack = covers[own].stack {
            // Its own screen is up: open it there, with what is over it
            // closed — the sheet just above, and UIKit takes the rest.
            waiting = nil
            if own + 1 < covers.count { close(covers[own + 1]) }
            stack.show(destination.pushed)
            return
        }
        // Every sheet goes: the lowest, and UIKit takes the rest with it.
        // The route is shown once they have gone.
        close(covers[0])
        lookAgain()
    }

    private func close(_ cover: Cover) {
        guard closing.insert(cover.id).inserted else { return }
        cover.close()
    }

    private func lookAgain() {
        guard !lookAgainBooked else { return }
        lookAgainBooked = true
        later { [weak self] in
            self?.lookAgainBooked = false
            self?.step()
        }
    }

    /// A menu row's screen, in the router's own sheet (#722), when no menu
    /// screen is up already. False leaves it to the caller.
    ///
    /// WHY THE ROUTER'S SHEET. The menu presented its screens from its own
    /// `.sheet`, and the menu button sits in a toolbar item: a form in such a
    /// sheet lost what was typed when the app went to the background (measured
    /// on «Нова задача», 2026-12-04). The same screen in this sheet —
    /// `MainTabView`'s, as a notification opens it — kept the text.
    @discardableResult
    func openFromMenu(_ surface: AppSurface) -> Bool {
        guard menuSheet == nil else { return false }
        menuSheet = MenuSheet(surface: surface, route: nil)
        return true
    }

    /// With nothing over the bar: on its tab, its menu screen, or a
    /// mechanisator's one screen.
    private func show(_ destination: Destination) {
        guard let home = destination.home else {
            switch destination {
            case .page(let page): menuPage = MenuPageSheet(page: page)
            case .file(let page): fileSheet = FileSheet(page: page)
            case .route, .surface: break
            }
            return
        }
        if bar.contains(home) {
            tabChosen = true
            selected = home
            paths[home] = destination.pushed.map { NavigationPath([$0]) }
        } else if menu.contains(home) {
            menuSheet = MenuSheet(surface: home, route: destination.pushed)
        } else if case .surface(let surface) = destination {
            // «Риск», asked for by name on a mechanisator's one screen (#915).
            // Not in `menu`, or a parcel would open there and not on the map.
            if onOneScreen, MechanisatorHomeView.inTheMenu.contains(surface) { menuSheet = MenuSheet(surface: surface, route: nil) }
        } else if case .route(let route) = destination {
            tabChosen = true
            self[path: selected].append(route)
        }
    }

    /// A quarter of a second: about what a sheet takes to close, and short
    /// enough that a person who leaves a form does not wait for the screen
    /// they were sent to.
    static func inAQuarterSecond(_ step: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            step()
        }
    }

    /// A sheet over the bar that the router may close (#714).
    private struct Cover {
        let id: UUID
        let close: @MainActor () -> Void
        let stack: CoverStack?
    }

    /// What a link or a notification asks to see.
    private enum Destination {
        case route(AppRoute)
        case surface(AppSurface)
        case page(MenuPage)
        case file(AssistantPageContext?)

        /// The screen it belongs on; none for a page or a file, which open a
        /// sheet of their own wherever the person is.
        var home: AppSurface? {
            switch self {
            case .route(let route): route.home
            case .surface(let surface): surface
            case .page, .file: nil
            }
        }

        /// What goes on the screen's stack: nothing for the screen itself.
        var pushed: AppRoute? {
            guard case .route(let route) = self, !route.isSurfaceRoot else { return nil }
            return route
        }
    }
}

/// A screen of the menu, opened by the router rather than by a tap on its row
/// (#714): `surface` as the menu presents it, and `route` pushed on it when
/// there is one. A new identity for each opening, so a second route replaces
/// the sheet rather than being taken for the same one.
struct MenuSheet: Identifiable {
    let id = UUID()
    let surface: AppSurface
    let route: AppRoute?
}

/// The conversation opened for a file (#911). A new identity for each opening.
struct FileSheet: Identifiable {
    let id = UUID()
    let page: AssistantPageContext?
}
