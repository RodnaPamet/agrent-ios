import SwiftUI

/// What to do when the server wants a recent sign-in: leave, sign in again,
/// come back. «Изход» goes through the one question any Изход asks, which also
/// says that unsent records are kept.
///
/// ── Not for somebody who could not come back ──
///
/// An account whose only way in is Microsoft has no button to return by
/// (`SignInMethodsAPI.Methods.hasWayBack`). It is told to write to us instead,
/// and «Изход» is not offered here.
struct SignInAgainSection: View {
    /// Nil when the page does not know, and the section asks the server.
    let hasWayBack: Bool?

    @State private var asked: LoadState<Bool> = .loading
    @State private var confirmingSignOut = false
    /// Once: a row appears again each time it is scrolled back to.
    @State private var announced = false

    private var answer: LoadState<Bool> { hasWayBack.map { LoadState.loaded($0, .fresh) } ?? asked }

    var body: some View {
        Section {
            switch answer {
            case .loading:
                ProgressView("Зареждане…").frame(maxWidth: .infinity)
                    .task { await ask() }
            case .failed(let message):
                // Neither way is offered on a guess: one of them could lock
                // the person out for good.
                ErrorState(message: message) { await ask() }
            case .loaded(let hasWayBack, _):
                Text(hasWayBack ? SignInMethodsText.recentNeeded : SignInMethodsText.noWayBack)
                    .fixedSize(horizontal: false, vertical: true)
                    // Said, not only shown: it appears above the pressed button.
                    .onAppear {
                        guard !announced else { return }
                        announced = true
                        AccessibilityNotification.Announcement(
                            hasWayBack ? SignInMethodsText.recentNeeded : SignInMethodsText.noWayBack).post()
                    }
                if hasWayBack {
                    Button {
                        confirmingSignOut = true
                    } label: {
                        Label("Изход", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                    .accessibilityInputLabels(A11y.Spoken.signOut)
                    .signOutConfirmation(isPresented: $confirmingSignOut)
                } else {
                    Link(destination: PolicyPage.contact.url) {
                        Label(PolicyPage.contact.title, systemImage: PolicyPage.contact.icon)
                    }
                    .accessibilityInputLabels(PolicyPage.contact.spokenNames)
                }
            }
        }
        .pageRow()
    }

    private func ask() async {
        do {
            asked = .loaded(try await SignInMethodsAPI.list().hasWayBack, .fresh)
        } catch {
            asked = .failed(UserMessage.text(for: error))
        }
    }
}
