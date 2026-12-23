import SwiftUI

/// What to do when the server wants a recent sign-in: leave, sign in again,
/// come back. «Изход» goes through the one question any Изход asks, which also
/// says that unsent records are kept.
struct SignInAgainSection: View {
    @State private var confirmingSignOut = false

    var body: some View {
        Section {
            Text(SignInMethodsText.recentNeeded)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                confirmingSignOut = true
            } label: {
                Label("Изход", systemImage: "rectangle.portrait.and.arrow.right")
            }
            .accessibilityInputLabels(A11y.Spoken.signOut)
            .signOutConfirmation(isPresented: $confirmingSignOut)
        }
        .pageRow()
    }
}
