import SwiftUI

/// One passkey: its name, when it was added and last used, «Премахни».
struct PasskeyRow: View {
    let passkey: PasskeyAPI.Passkey
    let remove: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(passkey.name ?? PasskeyText.unnamed)
                Text(PasskeyText.addedOn(passkey.createdAt))
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                Text(passkey.lastUsedAt.map(PasskeyText.lastUsed) ?? PasskeyText.neverUsed)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            Button(PasskeyText.remove, role: .destructive, action: remove)
                .buttonStyle(.borderless)
                .accessibilityInputLabels(A11y.spokenNames(PasskeyText.remove, "Remove"))
        }
    }
}
