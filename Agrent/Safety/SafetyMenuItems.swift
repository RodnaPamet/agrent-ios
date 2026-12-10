import SwiftUI

/// The two actions on someone else's content, for a context menu or a
/// toolbar menu. A nil action is not drawn: «Блокирай потребителя» needs the
/// flag and a known author, and a screen whose messages carry their own
/// «Сигнализирай» does not repeat it here.
struct SafetyMenuItems: View {
    let report: (() -> Void)?
    let block: (() -> Void)?

    var body: some View {
        if let report {
            Button(action: report) {
                Label(SafetyText.report, systemImage: "flag")
            }
            .accessibilityInputLabels(A11y.Spoken.report)
        }
        if let block {
            Button(role: .destructive, action: block) {
                Label(SafetyText.block, systemImage: "hand.raised")
            }
            .accessibilityInputLabels(A11y.Spoken.blockPerson)
        }
    }
}
