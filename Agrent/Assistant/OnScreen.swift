import Observation
import SwiftUI

/// What the person is looking at when they ask (#909): the open task, diary
/// record or parcel, and a list's filters. «Приключи тази задача» and «колко
/// са тези» then need no name.
///
/// ✨ floats above the tab's whole stack, so it cannot see which screen is on
/// top of it. Each such screen says so itself, while it is shown.
///
/// The ids go to our own server, which reads the record as this person. It
/// tells the AI provider only that a task or a record is open; a parcel's id
/// goes further, as it does from the web's parcel page (agri-saas #2917).
@Observable
@MainActor
final class OnScreen {
    static let shared = OnScreen()

    private struct Shown {
        let id: UUID
        var page: AssistantPageContext
    }

    /// In the order they appeared. A push shows the new screen BEFORE the old
    /// one leaves, and going back does the same the other way round, so one
    /// value would be cleared by the screen that is on its way out.
    private var shown: [Shown] = []

    func show(_ page: AssistantPageContext, by id: UUID) {
        if let index = shown.firstIndex(where: { $0.id == id }) {
            shown[index].page = page
        } else {
            shown.append(Shown(id: id, page: page))
        }
    }

    func hide(_ id: UUID) {
        shown.removeAll { $0.id == id }
    }

    func reset() {
        shown = []
    }

    /// The page to send with a question asked over `surface`. Nothing over a
    /// menu page: the screen under it is not the one being looked at.
    func page(over surface: AppSurface?) -> AssistantPageContext? {
        guard let surface else { return nil }
        return shown.last?.page ?? .surface(surface)
    }
}

extension AssistantPageContext {
    static func task(_ id: String) -> Self { record("/farm-tasks/[taskId]", id) }
    static func diaryRecord(_ id: String) -> Self { record("/journal/[id]", id) }
    static func parcel(_ id: String) -> Self { record("/parcels/[parcelId]", id) }

    private static func record(_ page: String, _ id: String) -> Self {
        Self(route: "/t/[tenantSlug]" + page, selectedIds: [id])
    }

    /// A list, with the filters that are on. The names are the ones the
    /// assistant opens the same list with (`ScreenAsk.filters`).
    static func list(_ surface: AppSurface, _ filters: [String: String?]) -> Self {
        let on = filters.compactMapValues(\.self)
        return Self(route: template(surface), filters: on.isEmpty ? nil : on)
    }
}

private struct SaysItIsOpen: ViewModifier {
    let page: AssistantPageContext
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { OnScreen.shared.show(page, by: id) }
            .onChange(of: page) { OnScreen.shared.show(page, by: id) }
            .onDisappear { OnScreen.shared.hide(id) }
    }
}

extension View {
    /// Says what a question asked from this screen is about.
    func asksAbout(_ page: AssistantPageContext) -> some View {
        modifier(SaysItIsOpen(page: page))
    }
}
