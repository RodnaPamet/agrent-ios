import SwiftUI

/// «Блокирай потребителя», asked once and then done (agrent-ios #755). One
/// modifier for every screen that offers it, so the question and what it
/// says are the same on a channel post, a personal conversation and the
/// exchange.
///
/// The block is SILENT to the other person (agri-saas P5.2b): nothing here
/// tells them, and the sentence says so to the one person who can read it.
struct PersonBlockConfirmation: ViewModifier {
    @Binding var isPresented: Bool
    let userID: String?
    /// A seller also has the exchange's own «Блокирай» on this screen.
    let besideExchangeBlock: Bool
    let onBlocked: () -> Void

    @State private var failed = false

    func body(content: Content) -> some View {
        content
            .alert(SafetyText.blockTitle, isPresented: $isPresented) {
                Button("Блокирай", role: .destructive) { Task { await block() } }
                Button("Отказ", role: .cancel) {}
            } message: {
                Text(besideExchangeBlock
                     ? SafetyText.blockMessage + " " + SafetyText.distinctFromExchange
                     : SafetyText.blockMessage)
            }
            .alert(SafetyText.blockFailed, isPresented: $failed) {}
    }

    private func block() async {
        guard let userID else { return }
        do {
            try await SafetyAPI.block(userID)
            AccessibilityNotification.Announcement(SafetyText.blocked).post()
            onBlocked()
        } catch {
            failed = true
        }
    }
}

extension View {
    func personBlockConfirmation(
        isPresented: Binding<Bool>, userID: String?, besideExchangeBlock: Bool = false,
        onBlocked: @escaping () -> Void = {}
    ) -> some View {
        modifier(PersonBlockConfirmation(isPresented: isPresented, userID: userID,
                                         besideExchangeBlock: besideExchangeBlock, onBlocked: onBlocked))
    }
}
