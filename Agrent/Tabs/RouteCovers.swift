import SwiftUI
import UIKit

/// The sheets over the bar, as the router knows them (#714) — see
/// `AppRouter`, «A link or a notification lands where it can be seen».

/// The `RoutedStack` at the root of a sheet, as the router opens a route on
/// it: a task on «Задачи» opened from the menu.
struct CoverStack {
    /// The menu screen at the sheet's root (`AppSurface.menuScreen`); nil
    /// for «Канали», a calendar, the soil guide.
    let surface: AppSurface?
    /// Puts `route` on the stack as the only screen pushed, or empties it to
    /// its root for nil — what opening a route does to a tab's path.
    let show: @MainActor (AppRoute?) -> Void
}

extension View {
    /// A sheet the router may close to show a link or a notification (#714):
    /// one whose way out is «Затвори», where nothing is lost that a tap
    /// cannot open again. Not a form — what the person typed there would go
    /// with it.
    ///
    /// On the sheet's content, OUTSIDE its `NavigationStack`. Inside, on the
    /// first page, a pushed screen takes that page off screen, and its
    /// disappearance would tell the router the sheet had gone. A
    /// `RoutedStack` at a sheet's root registers itself instead
    /// (`sheetStack`).
    ///
    /// `willClose` runs just before the router closes it, and not when the
    /// person does: the assistant's answer goes on being written while its
    /// page opens, and stops when the person puts the chat away (#909).
    func closesForRoutes(willClose: @escaping @MainActor () -> Void = {}) -> some View {
        modifier(RouteCloses(willClose: willClose))
    }
}

/// `closesForRoutes`: up while the sheet is, closed by the sheet's own
/// `dismiss` — what its «Затвори» calls.
private struct RouteCloses: ViewModifier {
    let willClose: @MainActor () -> Void
    @Environment(AppRouter.self) private var router: AppRouter?
    @Environment(\.dismiss) private var dismiss
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { router?.coverAppeared(id, close: { willClose(); dismiss() }) }
            .onDisappear { router?.coverGone(id) }
    }
}

/// How many view controllers UIKit has presented over the app's window: the
/// sheets that tell the router they are up, and the forms, questions and
/// pickers that do not (#714). The router compares the two.
///
/// Every view controller is asked, not only the chain down from the
/// window's root: a sheet presented from inside another — «Нова задача» from
/// the list in the «Задачи» sheet — may be presented by a view controller
/// INSIDE that sheet, and one counted short would make a form look like a
/// sheet the router may act on. A child also reports its parent's
/// presentation, so each is counted once, by identity.
@MainActor
enum PresentedSheets {
    static func count() -> Int {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        guard let root = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController else { return 0 }
        var presented = Set<ObjectIdentifier>()
        var toVisit = [root]
        while let controller = toVisit.popLast() {
            toVisit.append(contentsOf: controller.children)
            if let shown = controller.presentedViewController, presented.insert(ObjectIdentifier(shown)).inserted {
                toVisit.append(shown)
            }
        }
        return presented.count
    }
}
