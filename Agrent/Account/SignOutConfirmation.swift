import SwiftUI

/// The ONE question before Изход, wherever Изход is.
///
/// ── Why it asks at all ──
///
/// Owner, 2026-10-06. Изход is not cheap to undo: signing back in goes through
/// the browser and Google, which in a field may not be possible, and the
/// session's cached data is purged with it (`SessionReset`).
///
/// ── A modifier, with one Изход left ──
///
/// Изход was also a menu row until 2026-10-07, where the web keeps it
/// (`user-menu.tsx`: «Профил», then «Изход» last); the owner moved it to
/// Профил alone, under Админ. This stays the one caller of
/// `AuthClient.signOut` (`ProfileTests`), so an Изход added anywhere later
/// asks the same question rather than skipping it.
///
/// ── Named aloud ──
///
/// Both buttons carry `A11y.Spoken` input labels, as every sheet action does:
/// Voice Control listens in the device language, and on an `en_BG` phone
/// «Изход» cannot be said.
struct SignOutConfirmation: ViewModifier {
    @Binding var isPresented: Bool

    @Environment(AuthClient.self) private var auth
    @State private var outbox = OutboxStore.shared
    @State private var messages = WaitingMessages.shared

    func body(content: Content) -> some View {
        content.confirmationDialog(Self.title, isPresented: $isPresented, titleVisibility: .visible) {
            // `AuthClient.signOut` is the whole of it: #142's hygiene
            // (`SessionReset`) and the server revoke live there, not here.
            Button("Изход", role: .destructive) { auth.signOut() }
                .accessibilityInputLabels(A11y.Spoken.signOut)
            Button("Отказ", role: .cancel) {}
                .accessibilityInputLabels(A11y.Spoken.cancel)
        } message: {
            Text(Self.message(unsent: !outbox.pending.isEmpty, messages: messages.hasUnsent))
        }
    }

    static let title = "Изход от профила?"
    /// On «Изтриване на профила» too.
    static let messagesErased = "Личните съобщения, които още не са изпратени, ще бъдат изтрити."

    /// What Изход costs, said before it happens.
    ///
    /// Queued operations are PARKED, not dropped (`SessionReset`): they stay
    /// on this phone stamped with this account and come back when it signs
    /// back in. A farmer with records waiting would otherwise reasonably fear
    /// that leaving throws them away — so when there are any, the question
    /// says they are safe. "Come back", not "will be sent": a refused item is
    /// parked too, and it will not be sent.
    ///
    /// Personal messages still waiting are the opposite: they are erased
    /// (#145), and this is the last moment at which that can be said.
    static func message(unsent: Bool, messages: Bool = false) -> String {
        var text = "За да продължите, ще трябва да влезете отново."
        if unsent {
            text += " Неизпратените записи остават на телефона и ще бъдат тук, когато влезете отново."
        }
        if messages {
            text += " " + messagesErased
        }
        return text
    }
}

extension View {
    func signOutConfirmation(isPresented: Binding<Bool>) -> some View {
        modifier(SignOutConfirmation(isPresented: isPresented))
    }
}
