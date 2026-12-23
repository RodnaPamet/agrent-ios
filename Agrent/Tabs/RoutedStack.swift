import SwiftUI

/// The `NavigationStack` of every screen that can sit on the bar
/// (agrent-ios#194, P4.5). Each `AppSurface` root uses this in place of a
/// bare `NavigationStack`; `RoutedStackTests` fails a root that doesn't.
///
/// ── Two homes for the path ──
///
/// ON THE BAR, the path is the router's, under the tab's surface: a re-tap
/// pops it and `AppRouter.open(_:)` can fill it.
///
/// AS A MENU SHEET, or anywhere else with no surface set, the stack keeps a
/// path of its own — fresh with every presentation, exactly as before the
/// router. A sheet sharing the router's path would open on whatever was
/// pushed the last time it was shown.
///
/// ── A sheet's stack tells the router it is up (#714) ──
///
/// A sheet covers the bar, so a route opened under it would land out of
/// sight — a task's notification arriving while «Задачи» is open from the
/// menu, now that «Задачи» is only there. So the stack at a sheet's root
/// tells the router it is up, which screen it is, how to put a route on it
/// and how to close it (`AppRouter.coverAppeared`): a task then opens on
/// «Задачи» when that is the sheet that is up, and any other such sheet is
/// closed first. Only where the presenter says it is a sheet's root
/// (`sheetStack`): a stack inside a pushed screen («Известия» as a route) is
/// not a second sheet. Here, on the stack, and not on its first page: a
/// screen pushed over that page takes it off screen, and the sheet would
/// seem to have gone.
///
/// ── Values only ──
///
/// Everything pushed inside is a value on that path: a `NavigationLink(value:)`
/// or `pushRoute`. Never a view inside a link, and never
/// `navigationDestination(item:)` — SwiftUI does not mix the two ways of
/// pushing in one stack, and `RoutedStackTests` holds the app to it.
struct RoutedStack<Root: View>: View {
    @Environment(AppRouter.self) private var router: AppRouter?
    @Environment(\.routedSurface) private var surface
    @Environment(\.sheetStack) private var isSheetRoot
    @Environment(\.sheetSurface) private var sheetSurface
    @Environment(\.openingRoute) private var openingRoute
    /// The sheet's own, at a sheet's root: what its «Затвори» calls.
    @Environment(\.dismiss) private var dismiss
    @State private var ownPath = NavigationPath()
    /// This stack's name with the router while its sheet is up.
    @State private var sheetID = UUID()
    /// The opening route went on once, and does not again on a later
    /// appearance.
    @State private var openedRoute = false
    /// The stack's bottom bars, for the assistant's button (#483).
    @State private var chrome = BottomChrome()
    @ViewBuilder var root: Root

    var body: some View {
        if let router, let surface {
            @Bindable var router = router
            NavigationStack(path: $router[path: surface]) { routed }
                .environment(\.pushRoute, PushRouteAction { router[path: surface].append($0) })
                .assistantLauncher(surface: surface, chrome: chrome)
                .overlay(alignment: .bottom) { ChannelPostFailureBar().environment(chrome) }
                .inner()
        } else {
            NavigationStack(path: $ownPath) { routed }
                .environment(\.pushRoute, PushRouteAction { ownPath.append($0) })
                .assistantLauncher(surface: nil, chrome: chrome)
                .overlay(alignment: .bottom) { ChannelPostFailureBar().environment(chrome) }
                .inner()
                .onAppear(perform: ownStackAppeared)
                .onDisappear { router?.coverGone(sheetID) }
        }
    }

    /// A stack of its own is up: on the route the router opened this menu
    /// screen for (`AppRouter.menuSheet`), if any — before the sheet is
    /// seen, so it opens on the route rather than sliding it in — and, at a
    /// sheet's root, known to the router for the routes that follow.
    private func ownStackAppeared() {
        if let openingRoute, !openedRoute {
            openedRoute = true
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { ownPath.append(openingRoute) }
        }
        if isSheetRoot, let router {
            let stack = CoverStack(surface: sheetSurface) { route in
                ownPath = route.map { NavigationPath([$0]) } ?? NavigationPath()
            }
            router.coverAppeared(sheetID, close: { dismiss() }, stack: stack)
        }
    }

    /// Registered ONCE, at the root. A second registration for `AppRoute`
    /// further up the stack would be ignored, with a runtime warning.
    private var routed: some View {
        // The root screen reports its scrolling too, for the assistant's
        // button (owner, 2026-11-26); a pushed screen reports through
        // `floatingBack`.
        root.reportsScrollDirection()
            .navigationDestination(for: AppRoute.self) { $0.destination.floatingBack(lift: $0.cornerLift) }
    }
}

private extension View {
    /// What a sheet's presenter said about ITS root goes no further in: a
    /// stack pushed inside this one, or a sheet presented from it — the
    /// assistant's included, hence after its launcher — is not that root,
    /// and is told so by whoever presents it.
    func inner() -> some View {
        environment(\.sheetStack, false)
            .environment(\.sheetSurface, nil)
            .environment(\.openingRoute, nil)
    }
}

extension EnvironmentValues {
    /// The bar tab whose root this is. Set by `MainTabView` alone, and set
    /// back to nil by the menu's sheet: a tab's own menu presents it, so the
    /// sheet would otherwise inherit that tab's surface — and its path.
    @Entry var routedSurface: AppSurface? = nil

    /// Set on a sheet's content by its presenter — the menu, the router's
    /// menu sheet, the assistant's soil guide: the `RoutedStack` at its root
    /// tells the router the sheet is up (#714). False again inside every
    /// stack (`inner`).
    @Entry var sheetStack = false

    /// The menu screen a sheet is (`AppSurface.menuScreen`), for its
    /// `RoutedStack` to tell the router: a route for that screen opens on
    /// it (#714). Nil again inside every stack (`inner`).
    @Entry var sheetSurface: AppSurface? = nil

    /// The route a menu screen the ROUTER opened is for (`MenuSheet`): the
    /// `RoutedStack` at its root pushes it as it first appears. Nil again
    /// inside every stack (`inner`).
    @Entry var openingRoute: AppRoute? = nil
}
