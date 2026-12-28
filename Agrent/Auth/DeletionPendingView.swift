import SwiftUI

/// «Профилът Ви е заявен за изтриване» — the only screen while this account's
/// deletion is pending (agrent-ios#281; agri-saas #1597).
///
/// ── Explicit, by the owner's ruling (2026-10-11) ──
///
/// Signing in does not cancel a deletion: a sign-in can happen without a
/// decision — Google's sign-in is often one tap — and must not undo one. So
/// the person signs in, lands here, and chooses: «Възстанови профила», which
/// cancels it and opens the app, or Изход, which leaves it as it is. Nothing
/// else in the app opens meanwhile: the account is frozen, which is what
/// the person asked for.
///
/// ── What restoring does not restore ──
///
/// The request signed the person out everywhere, and cancelling does not
/// bring those sessions back — said here, so a second phone asking for a
/// sign-in is not a surprise.
///
/// ── When it cannot be restored ──
///
/// Erased already, or an erasure a moderator started by terminating the
/// account (`ACCOUNT_TERMINATED`): the refusal is said and only Изход is left
/// (`AuthClient.cancelRefused`). A suspended account does not reach this
/// screen — `/me` refuses it — but a lifted suspension leaves the
/// moderator's erasure running, and `/me` then reports it like the person's
/// own.
///
/// ── Handing a farm over meanwhile (owner, 2026-12-22) ──
///
/// A person who deleted without handing their farms over can still do it
/// here while the deletion is pending: «Предай стопанствата си», shown only
/// when the server names a farm this person alone owns that has other people
/// in it, or an organisation only they administer. Nothing else of the app
/// opens for it.
struct DeletionPendingView: View {
    let erasesAt: Date?
    @State private var handover = FarmHandoverStore()
    @State private var handingOver = false

    @Environment(AuthClient.self) private var auth
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var confirmingSignOut = false
    /// Where VoiceOver is put: on the title once the screen swap settles —
    /// it replaces the whole app, after a browser sheet or under a farm that
    /// was already open — and on Изход when a final refusal takes away the
    /// button the cursor was on.
    @AccessibilityFocusState private var titleFocused: Bool
    @AccessibilityFocusState private var signOutFocused: Bool

    private typealias Words = AccountDeletionText

    var body: some View {
        ScrollableState {
            VStack(spacing: 20) {
                Image(systemName: "person.crop.circle.badge.exclamationmark")
                    .font(.system(size: 56))
                    .foregroundStyle(Palette.Gold.text)
                    .accessibilityHidden(true)
                Text(Words.pendingTitle)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titleFocused)
                // Says the account can still be restored, so it goes with the
                // button: left above a final refusal, it read "you can restore
                // it" right before "you cannot stop it" — and, once erased, a
                // date already past.
                if !auth.cancelRefused {
                    Text(Words.pending(erasesAt: erasesAt))
                        .foregroundStyle(Palette.secondaryText)
                        .multilineTextAlignment(.center)
                    // The deletion took the farm's public page down; restoring
                    // doesn't put it back, and «възстанови» could be heard so.
                    Text(Words.pendingPublicPage)
                        .foregroundStyle(Palette.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    // The deletion may have ended the link; coming here with
                    // Apple made it again (agri-saas #3881).
                    if auth.madeWithApple {
                        Text(Words.pendingApple)
                            .foregroundStyle(Palette.secondaryText)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let error = auth.cancelError {
                    Text(error)
                        .font(.subheadline)
                        .foregroundStyle(Palette.error)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 12) {
                    if !auth.cancelRefused {
                        Button {
                            Task { await auth.restoreAccount() }
                        } label: {
                            if auth.cancellingDeletion {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                                    .accessibilityLabel(Words.restoring)
                            } else {
                                Text(Words.restore)
                                    .multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .prominentButton()
                        .disabled(auth.cancellingDeletion)
                        .accessibilityInputLabels(A11y.Spoken.restoreAccount)
                    }

                    if !auth.cancelRefused, !handover.shared.isEmpty {
                        Button {
                            handingOver = true
                        } label: {
                            Label(handover.opensOnlyOrganizations ? OrgHandoverText.open : FarmHandoverText.open,
                                  systemImage: "person.badge.key")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(auth.cancellingDeletion)
                        .accessibilityInputLabels(handover.opensOnlyOrganizations ? A11y.Spoken.orgHandover
                                                  : A11y.Spoken.farmHandover)
                    }

                    // The one question any Изход asks (`SignOutConfirmation`).
                    // Leaving keeps the deletion as it is.
                    Button(role: .destructive) {
                        confirmingSignOut = true
                    } label: {
                        Label("Изход", systemImage: "rectangle.portrait.and.arrow.right")
                            .foregroundStyle(Palette.destructive)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(auth.cancellingDeletion)
                    .accessibilityInputLabels(A11y.Spoken.signOut)
                    .accessibilityFocused($signOutFocused)
                    .signOutConfirmation(isPresented: $confirmingSignOut)
                }
                .controlSize(.large)
                // A farm's code, when the cancel is refused for want of it.
                .modifier(CancelSecondFactorPrompt(auth: auth))
            }
            // None of the 24 at the accessibility sizes, as `SuspendedView`:
            // there one long word is wider than what it leaves.
            .padding(.horizontal, typeSize.isAccessibilitySize ? 0 : 24)
            .padding()
        }
        .task {
            try? await Task.sleep(for: .milliseconds(600))
            titleFocused = true
        }
        .task { await handover.load() }
        .sheet(isPresented: $handingOver) {
            FarmHandoverSheet(store: handover)
        }
        // A final refusal removes «Възстанови профила» from under the cursor;
        // Изход is the only way on, so that is where it goes. The refusal
        // itself is announced below.
        .onChange(of: auth.cancelRefused) { _, refused in
            if refused { signOutFocused = true }
        }
        // A refusal is said, not only shown — at high priority, because the
        // same update swaps the spinner back under VoiceOver's cursor.
        .onChange(of: auth.cancelError) { _, error in
            guard let error else { return }
            var line = AttributedString(error)
            line.accessibilitySpeechAnnouncementPriority = .high
            AccessibilityNotification.Announcement(line).post()
        }
    }
}
