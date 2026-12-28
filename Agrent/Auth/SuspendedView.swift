import SwiftUI

/// «Достъпът до профила Ви е спрян» — the only screen while this account is
/// suspended (agrent-ios#283; agri-saas P5.9, #1665, #1670).
///
/// ── One screen, not an error on every screen ──
///
/// A suspended account still signs in: the server checks the suspension on
/// every request, not at the door. Before this screen the app opened the
/// farm and every tab failed with the same sentence. The server treats the
/// refusal as final — signing in again meets it again — so this replaces
/// the farm, as the terms and a pending deletion do.
///
/// ── The same words as the web's `/suspended` ──
///
/// Title and body are the web page's (agri-saas #1665), so the two clients
/// never say different things about the same account.
///
/// ── Where the reason went, and how to object (agri-saas #3863) ──
///
/// Every suspension now queues a statement of reasons, emailed within minutes
/// (`suspendAccount`, `actOnNotice`). The screen says so in the present tense,
/// «изпращаме»: at the moment it appears the email may not have left yet. That
/// email can also be lost, or go to an old address, and then this screen is all
/// the person has, so it also says whom to write to.
///
/// The address itself is not written here: it is the server's setting, and no
/// answer the phone reads carries it today. «Контакт» opens the public page
/// that shows it (`/dsa-contact`), reachable while suspended and signed out.
///
/// What both leave out, on purpose:
///   · the reason itself — the email is its one official copy;
///   · an appeal button — objecting is writing to a person, and there is no
///     form behind a button;
///   · a redirect onward — the session is valid, so it would only land here
///     again.
///
/// ── Cancelling a deletion of their own ──
///
/// A person who asked to be deleted and was then suspended may still cancel
/// that deletion (agri-saas #1670). `/me`'s refusal carries `erasesAt` only
/// then — never for a moderator's termination, which they cannot cancel —
/// so «Отмени изтриването» appears only with a date. Cancelling does not
/// lift the suspension, and the screen says so before and after: that is
/// the part a farmer would otherwise get wrong.
///
/// «Отмени», not «Спри»: the web's own word for it (`privacy.deleteRequest`),
/// and «спирам» is already the suspension's — «спрян», «спирането» — so after
/// «Изтриването е спряно» the body's «Докато спирането е в сила» could be
/// heard as the stop just made.
struct SuspendedView: View {
    let erasesAt: Date?

    @Environment(AuthClient.self) private var auth
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var foreground = ForegroundReturn()
    @State private var confirmingSignOut = false
    /// Where VoiceOver is put: on the title once the screen swap settles, or
    /// on the notice when the screen arrives saying a deletion was cancelled;
    /// on the notice again when the cancel lands here, because the button the
    /// cursor was on is gone; on Изход when a final refusal takes it away.
    @AccessibilityFocusState private var titleFocused: Bool
    @AccessibilityFocusState private var noticeFocused: Bool
    @AccessibilityFocusState private var signOutFocused: Bool

    private typealias Words = AccountSuspensionText

    /// The person's own deletion can still be cancelled from here.
    private var canCancel: Bool { erasesAt != nil && !auth.cancelRefused }

    var body: some View {
        ScrollableState {
            VStack(spacing: 20) {
                Image(systemName: "lock.circle")
                    .font(.system(size: 56))
                    .foregroundStyle(Palette.Gold.text)
                    .accessibilityHidden(true)
                Text(Words.title)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titleFocused)
                Text(Words.body)
                    .foregroundStyle(Palette.secondaryText)
                    .multilineTextAlignment(.center)
                Text(Words.objection)
                    .foregroundStyle(Palette.secondaryText)
                    .multilineTextAlignment(.center)

                if let erasesAt, canCancel {
                    Text(Words.deletionPending(erasesAt: erasesAt))
                        .foregroundStyle(Palette.secondaryText)
                        .multilineTextAlignment(.center)
                }

                if let notice = auth.suspensionNotice {
                    Text(notice)
                        .multilineTextAlignment(.center)
                        .accessibilityFocused($noticeFocused)
                }

                if let error = auth.cancelError {
                    Text(error)
                        .font(.subheadline)
                        .foregroundStyle(Palette.error)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 12) {
                    if canCancel {
                        Button {
                            Task { await auth.cancelDeletion() }
                        } label: {
                            if auth.cancellingDeletion {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                                    .accessibilityLabel(Words.cancelling)
                            } else {
                                Text(Words.cancel)
                                    .multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .prominentButton()
                        .disabled(auth.cancellingDeletion)
                        .accessibilityInputLabels(A11y.Spoken.cancelDeletion)
                    }

                    // Never disabled: writing to somebody waits for nothing.
                    Link(destination: PolicyPage.contact.url) {
                        Label(PolicyPage.contact.title, systemImage: PolicyPage.contact.icon)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityInputLabels(PolicyPage.contact.spokenNames)

                    // The one question any Изход asks (`SignOutConfirmation`).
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
            // None of the 24 at the accessibility sizes: there «стопанството»
            // alone is wider than what is left on any phone smaller than a
            // Max, and broke mid-word.
            .padding(.horizontal, typeSize.isAccessibilitySize ? 0 : 24)
            .padding()
        }
        .task {
            // Swapped in while the app was in the background — a refusal
            // answering after the person left — this view never saw that
            // phase, and the first return would not count as one.
            if scenePhase == .background { _ = foreground.isReturn(to: .background) }
            try? await Task.sleep(for: .milliseconds(600))
            if auth.suspensionNotice != nil { noticeFocused = true } else { titleFocused = true }
        }
        // A launch on a suspended pair asks `/me` once; a sign-in just did.
        .task { await auth.suspendedScreenAppeared() }
        // And every return to the foreground: a suspension can be lifted
        // while the phone is in a pocket, and nothing else would notice.
        .onChange(of: scenePhase) { _, phase in
            if foreground.isReturn(to: phase) {
                Task { await auth.recheckSuspension() }
            }
        }
        // The cancel landed: «Отмени изтриването» is gone from under the
        // cursor, and the notice says what happened — the deletion cancelled,
        // the access still not back.
        .onChange(of: auth.suspensionNotice) { _, notice in
            if notice != nil { noticeFocused = true }
        }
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

/// The suspended screen's words. Title and body are agri-saas's
/// `suspended.title` / `suspended.body` (#1665), word for word.
enum AccountSuspensionText {
    static let title = "Достъпът до профила Ви е спрян"
    static let body = "Докато спирането е в сила, не можете да отваряте стопанството си. "
        + "Всичко вече записано се запазва."
    /// Where the reason goes, and whom to write to (agri-saas #3863). Never
    /// «отговорете на имейла»: the person reading this may not have it.
    static let objection = "Изпращаме причината на имейла, с който сте регистрирани. "
        + "Ако смятате, че решението е грешно, пишете ни на адреса от „\(PolicyPage.contact.title)“ "
        + "и човек ще го прегледа отново."
    static let cancel = "Отмени изтриването"
    static let cancelling = "Отменяне на изтриването"
    static let deletionCancelled = "Изтриването е отменено. Достъпът до профила остава спрян."

    /// The person's own deletion, with the server's date, and that it can be
    /// cancelled while suspended: agri-saas #3792's `suspended.erasure.pending`.
    /// That the access stays suspended after is said once they cancel.
    static func deletionPending(erasesAt: Date) -> String {
        "Профилът Ви ще бъде изтрит на \(BgDate.fullEndingSentence(erasesAt)) "
            + "Можете да отмените и докато достъпът е спрян."
    }

    // ── A farm's code before the cancel: `suspended.erasure.code*` at
    // agri-saas #3792's merge 4ce82cb0e, word for word. The recovery screen
    // says the same, as its cancel is refused the same way. ──

    static func codeNeeded(_ farm: String) -> String {
        "„\(farm)“ изисква код от приложението Ви за кодове. Въведете го, за да отмените изтриването."
    }
    static let codeLabel = "Код от приложението"
    static let codeSubmit = "Потвърди кода"
    static let codeWrong = "Кодът не е верен. Опитайте отново."
    /// No authenticator was ever set up for that farm, so no code can be
    /// given anywhere. The web names its contact address when it has one;
    /// the phone doesn't know the server's, so it is the web's no-address
    /// sentence and its link, the privacy page with the contact details.
    static func codeNotSetUp(_ farm: String) -> String {
        "„\(farm)“ изисква код, а не сте настроили приложение за кодове, затова изтриването не може да бъде "
            + "отменено оттук. Свържете се с нас, за да го отменим:"
    }
    static let privacyLink = "данни за връзка"
    /// A 429 on the code (`retryAfterMs`): agri-saas's follow-up to #3792,
    /// taken ahead of it as the coordinator asked.
    static func codeWait(seconds: Int) -> String {
        "Твърде много опити. Изчакайте \(seconds) сек. и въведете нов код."
    }
}
