import SwiftUI

/// One person I blocked: their published name, when, and «Отблокирай».
struct BlockedPersonRow: View {
    let block: PersonBlock
    let busy: Bool
    let unblock: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(block.name ?? SafetyText.unnamed)
                Text(SafetyText.blockedOn(block.createdAt))
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if busy {
                ProgressView()
            } else {
                Button(SafetyText.unblock, action: unblock)
                    .buttonStyle(.borderless)
                    .accessibilityInputLabels(A11y.Spoken.unblock)
            }
        }
    }
}
