import SwiftUI

/// A screen's top-right actions OTHER THAN «+» (owner, 2026-12-21, #846):
/// «+» stays a button of its own (`ScreenAction`); one other action is a
/// button too — a menu of one would be a tap for nothing; two or more go
/// behind a single ⋯ that opens them as a vertical list. The ⋯ is an icon,
/// not the word «Още» (owner, same day).
///
/// A screen lists its actions here and nowhere else in the bar, so the rule is
/// kept in one place: `BarActionsTests` holds it, and that no screen puts a
/// second loose action next to its «+».
struct BarAction: Identifiable {
    let id: String
    let title: String
    let systemImage: String
    var role: ButtonRole?
    var hint: String?
    var spoken: [String] = []
    /// Shown, but not pressable now (a save under way).
    var disabled = false
    let perform: () -> Void

    init(_ title: String, systemImage: String, role: ButtonRole? = nil, hint: String? = nil,
         spoken: [String] = [], disabled: Bool = false, perform: @escaping () -> Void) {
        id = title
        self.title = title
        self.systemImage = systemImage
        self.role = role
        self.hint = hint
        self.spoken = spoken
        self.disabled = disabled
        self.perform = perform
    }
}

/// How a screen's other actions are drawn: none, one button, or the ⋯ menu.
enum BarActionsLayout: Equatable {
    case none, single, menu

    static func of(_ count: Int) -> BarActionsLayout {
        switch count {
        case 0: .none
        case 1: .single
        default: .menu
        }
    }
}

struct BarActions: ToolbarContent {
    let actions: [BarAction]

    init(_ actions: [BarAction?]) {
        self.actions = actions.compactMap { $0 }
    }

    var body: some ToolbarContent {
        // Nothing at all for `.none`, rather than an item with nothing in it: a
        // role without the export right has no action on a journal entry.
        let layout = BarActionsLayout.of(actions.count)
        if layout == .single {
            ToolbarItem(placement: .primaryAction) { Self.button(actions[0]) }
        } else if layout == .menu {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    ForEach(actions) { Self.button($0) }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("Още")
                .accessibilityInputLabels(A11y.Spoken.more)
            }
        }
    }

    @ViewBuilder
    static func button(_ action: BarAction) -> some View {
        Button(role: action.role, action: action.perform) {
            Label(action.title, systemImage: action.systemImage)
        }
        .disabled(action.disabled)
        .accessibilityHint(action.hint ?? "")
        .accessibilityInputLabels(action.spoken.isEmpty ? [action.title] : action.spoken)
    }
}
