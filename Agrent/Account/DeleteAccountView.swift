import SwiftUI

/// «Изтриване на профила» — what deleting the account does, then the request
/// (agrent-ios#281; App Store guideline 5.1.1(v)).
///
/// ── Says no more than the privacy notice ──
///
/// The paragraphs are the web's own (`privacy.deleteRequest`,
/// `deleteWhatHappens`, `deleteIncomplete` in agri-saas `messages/bg.json`),
/// cut to a phone's length and never widened: erasure is INCOMPLETE by design
/// (GDPR Art 17(3)(b)), and a page that promised more would be the one place
/// the app and the notice disagreed. The whole notice is one link away.
///
/// The last one is not the notice's: what happens to «Вход с Apple»
/// (agri-saas #3881). When the server can end the link, it says that Apple
/// will ask once more. Otherwise, and until the server has answered, it is the
/// web delete screen's own sentence on removing Agrent from one's Apple
/// account by hand, which Apple (TN3194) asks for.
///
/// ── No number of days before the request ──
///
/// The grace period comes from the server (`DELETION_GRACE_DAYS`) and is not
/// written here. The page says there IS time to change one's mind; the date
/// itself is said on the sign-in screen once the server has set it
/// (`AuthClient.accountDeletionRequested`).
///
/// ── One question first ──
///
/// Like Изход, a confirmation before anything is sent. Not more than that:
/// the grace period is what protects against a mistake, and App Review
/// expects deletion to be easy to reach and to finish.
///
/// ── A sole owner's farms first (owner, 2026-12-22) ──
///
/// Above the request, the farms this person is the only owner of, each with
/// a way to hand it over (`FarmHandoverSections`). Not a step to pass: the
/// request stays one tap away, and with a farm still unhanded the question
/// says what that leaves behind and its button reads «Продължи без
/// предаване». An organisation only this person administers is the same, with
/// its own words (agri-saas #3797). Unread or unknown, nothing is shown and
/// the question is the ordinary one.
///
/// ── Unsent work, said before the question (agri-saas #3796) ──
///
/// Right above the request: how many records this phone still holds, and a way
/// to send them first (`UnsentWorkSection`). It never holds the request back.
struct DeleteAccountView: View {
    @Environment(AuthClient.self) private var auth
    @State private var confirming = false
    @State private var failure: String?
    /// The request's answer was lost: it may have been recorded.
    @State private var unknown = false
    @State private var confirmingSignOut = false
    @State private var handover = FarmHandoverStore()
    @State private var outbox = OutboxStore.shared
    @State private var messages = WaitingMessages.shared
    /// Whether Apple will be asked to end its link. Nil until the server says,
    /// and for a server that does not; nothing here waits for it.
    @State private var appleLink: AccountDeletionAPI.AppleLink?

    private typealias Words = AccountDeletionText

    var body: some View {
        List {
            Section {
                ForEach(Words.explanation(appleAsks: appleLink?.asksApple == true), id: \.self) { paragraph in
                    Text(paragraph).fixedSize(horizontal: false, vertical: true)
                }
                Link(Words.privacyLink, destination: Config.baseURL.appending(path: "/privacy"))
                    .accessibilityInputLabels(A11y.spokenNames(Words.privacyLink, "Privacy policy"))
            }
            .pageRow()

            FarmHandoverSections(store: handover)

            UnsentWorkSection(outbox: outbox, deleting: auth.requestingDeletion)

            // Not records, and in no count above (#145).
            if messages.hasUnsent {
                Section {
                    Label {
                        Text(SignOutConfirmation.messagesErased).fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
                    }
                    .foregroundStyle(Palette.warning)
                }
                .pageRow()
            }

            Section {
                Button(role: .destructive) {
                    confirming = true
                } label: {
                    if auth.requestingDeletion {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel(Words.deleting)
                    } else {
                        Label(Words.action, systemImage: "trash")
                            .foregroundStyle(Palette.destructive)
                    }
                }
                .disabled(auth.requestingDeletion || handover.sending != nil)
                .accessibilityInputLabels(A11y.Spoken.deleteAccount)
                // On the row that asks: the dialog animates from its trigger.
                .confirmationDialog(Words.confirmTitle, isPresented: $confirming, titleVisibility: .visible) {
                    if handover.unhandedShared.isEmpty {
                        Button(Words.action, role: .destructive) {
                            Task { await delete() }
                        }
                        .accessibilityInputLabels(A11y.Spoken.deleteAccount)
                    } else if handover.unhandedShared.allSatisfy(\.isOrganization) {
                        Button(OrgHandoverText.continueWithout, role: .destructive) {
                            Task { await delete() }
                        }
                        .accessibilityInputLabels(A11y.Spoken.continueWithoutAdmin)
                    } else {
                        Button(FarmHandoverText.continueWithout, role: .destructive) {
                            Task { await delete() }
                        }
                        .accessibilityInputLabels(A11y.Spoken.continueWithoutHandover)
                    }
                    Button("Отказ", role: .cancel) {}
                        .accessibilityInputLabels(A11y.Spoken.cancel)
                } message: {
                    Text(Self.confirmMessage(leaving: handover.unhandedShared))
                }
                // As the web offers its sign-in link: signing in again shows
                // which it was — the recovery screen if it was recorded.
                // Through the one question every Изход asks
                // (`SignOutConfirmation`): records not yet sent are lost with
                // the session, and that is said before it ends.
                if unknown {
                    Button(Words.signInAgain) { confirmingSignOut = true }
                        .accessibilityInputLabels(A11y.Spoken.signInAgain)
                        .signOutConfirmation(isPresented: $confirmingSignOut)
                }
            } footer: {
                SectionFooter {
                    if let failure {
                        // Unknown is a warning, as on the web: nothing is
                        // known to have failed.
                        Text(failure).foregroundStyle(unknown ? Palette.warning : Palette.error)
                    }
                }
            }
            .pageRow()
        }
        .pageBackground()
        // The handover's question and code sheet, once for the whole list.
        .farmHandoverPrompts(handover)
        .inlineTitle(Words.title)
        .task { await handover.load() }
        // Read again from the disk: outside a farm nothing else has.
        .task { await outbox.refresh() }
        .task { appleLink = try? await AccountDeletionAPI.appleLink() }
        .onChange(of: failure) { _, failure in
            guard let failure else { return }
            var line = AttributedString(failure)
            line.accessibilitySpeechAnnouncementPriority = .high
            AccessibilityNotification.Announcement(line).post()
        }
    }

    /// The question's words: the ordinary ones, after a warning for each farm
    /// or organisation left with nobody to run it.
    nonisolated static func confirmMessage(leaving farms: [FarmHandoverAPI.Farm]) -> String {
        (farms.map(\.warning) + [AccountDeletionText.confirmMessage]).joined(separator: " ")
    }

    /// Sent once, by `AuthClient`. If it landed, this phone's session is
    /// gone with every other and the app goes to the sign-in screen; if it
    /// did not, the person can ask again — the server does not restart the
    /// clock for a second request.
    private func delete() async {
        failure = nil
        unknown = false
        do {
            try await auth.requestAccountDeletion(appleLink: appleLink)
        } catch {
            // No answer, or a 5xx, which can come after the write committed
            // (agri-saas #3792): not «not recorded». A 401 never reaches
            // here — `AuthClient` ends the session on it.
            unknown = ChatPolicy.outcomeUnknown(error)
            failure = unknown ? Words.requestUnknown : UserMessage.text(for: error)
        }
    }
}

/// The words of account deletion, here and on the recovery screen.
enum AccountDeletionText {
    static let title = "Изтриване на профила"
    static let action = "Изтрий профила"
    static let deleting = "Изтриване"
    static let privacyLink = "Политика за поверителност"

    /// The privacy notice's paragraphs, in a phone's length, then the one on
    /// «Вход с Apple»: Apple's own question, or how to end the link by hand.
    static func explanation(appleAsks: Bool) -> [String] {
        notice + [appleAsks ? appleWillAsk : appleByHand]
    }

    static let notice = [
        "Ще бъдете отписани от всички устройства, а профилът Ви ще престане да се вижда "
            + "от други стопанства веднага.",
        "Нищо не се премахва веднага. Ако промените решението си, влезте отново и изберете "
            + "«Възстанови профила». Срокът е за Ваша защита — срещу прибързано решение или срещу "
            + "използване на профила Ви от друг.",
        "След срока името Ви се изтрива, а имейл адресът Ви се заменя, така че можете да се "
            + "регистрирате отново с него. Данните Ви за вход се изтриват напълно. Обявите, "
            + "разговорите и съобщенията остават, като името Ви се заменя със случаен код — те "
            + "принадлежат и на другата страна.",
        "Не можем да изтрием всичко: сигнал за съдържание, който сте подали, остава свързан "
            + "с Вас, защото законът ни задължава да пазим запис за него.",
    ]

    // ── «Вход с Apple» (agri-saas #3881) ──

    private static let applePath = "«Настройки» → Вашето име → «Вход с Apple» → Agrent."
    /// The web delete screen's sentence, word for word.
    static let appleByHand = "Ако влизате с Apple, премахнете и връзката с Agrent от своя Apple акаунт: "
        + applePath + " Това можете да направите само Вие."
    /// Before the question, so Apple's sheet after it is no surprise.
    static let appleWillAsk = "Профилът Ви е свързан с Apple. След като потвърдите изтриването, Apple ще Ви попита още веднъж, за да "
        + "премахнем и връзката с Agrent от Вашия Apple акаунт. Ако откажете, изтриването продължава, а връзката "
        + "премахвате сами: " + applePath
    static let appleEnded = "Връзката с Agrent е премахната и от Вашия Apple акаунт."
    static let appleRetrying = "Apple не отговори, затова връзката с Agrent ще бъде премахната от Вашия Apple акаунт в "
        + "следващите дни. Ако след седмица Agrent още е в списъка, премахнете го сами: " + applePath

    /// What the sign-in screen adds once the deletion is recorded, or nil for
    /// nothing. A server that says nothing about the link has not ended it, so
    /// a person known to have one is told how.
    static func apple(_ outcome: AccountDeletionAPI.AppleOutcome?, connected: Bool) -> String? {
        switch outcome {
        case .ended: appleEnded
        case .retrying: appleRetrying
        case .byHand: appleByHand
        case .notConnected: nil
        case nil: connected ? appleByHand : nil
        }
    }

    static let confirmTitle = "Изтриване на профила?"
    static let confirmMessage = "Ще бъдете отписани от всички устройства. Докато срокът тече, "
        + "можете да влезете отново и да възстановите профила."

    // ── The recovery screen (`DeletionPendingView`) ──

    static let pendingTitle = "Профилът Ви е заявен за изтриване"
    static let restore = "Възстанови профила"
    static let restoring = "Възстановяване"
    /// Said once the farm has replaced the recovery screen: nothing else
    /// would tell a VoiceOver user that the restore worked.
    static let restored = "Профилът е възстановен."
    /// A farm wants its second factor before the cancel is honoured
    /// (agri-saas #3792) and the refusal names none: the phone has nowhere to
    /// send a code, so it says where one can be given. The phone's own; the
    /// named case is `AccountSuspensionText.codeNeeded`.
    static let cancelCodeOnWeb = "Едно от стопанствата Ви изисква двуфакторно потвърждение. "
        + "Влезте в уеб приложението, въведете кода и отменете изтриването оттам."

    /// agri-saas #3802's `account.security.deletion.pendingPublicPage`, word
    /// for word: the web says it on its own pending page.
    static let pendingPublicPage = "Ако публичната страница на Ваше стопанство е била свалена, отмяната не я връща "
        + "сама. Публикувайте я отново от редактора на публичния профил."

    /// To a person who signed in with Apple to get here: the link is there again
    /// whatever the deletion did to it. The web's `pendingApple`, with this
    /// screen's own way back in it.
    static let pendingApple = "Влязохте с Apple, затова връзката с Agrent във Вашия Apple акаунт е активна. "
        + "Ако не възстановите профила, премахнете я сами: " + applePath

    /// The server's date, and what restoring does — including what it does
    /// not: the sessions the request ended stay ended.
    static func pending(erasesAt: Date?) -> String {
        let when = erasesAt.map {
            "Ще бъде изтрит на \(BgDate.fullEndingSentence($0)) Дотогава можете да го възстановите."
        }
            ?? "Докато не бъде изтрит, можете да го възстановите."
        return when + " Ако го възстановите, на другите си устройства ще трябва да влезете отново."
    }

    /// When the request's answer was lost and the session turned out to be
    /// revoked: likely recorded, not known. Signing in shows which — the
    /// recovery screen if it was.
    static let sessionEnded = "Сесията Ви е прекратена и заявката за изтриване вероятно е приета. "
        + "Влезте отново, за да видите състоянието на профила."
    /// The request's answer was lost to a timeout or a 5xx: agri-saas
    /// #3792's `requestOutcome.unknown` and `signInAgain`.
    static let requestUnknown = "Не знаем дали заявката е получена — може да е записана. Влезте отново, за да проверите."
    static let signInAgain = "Влезте отново"

    /// On the sign-in screen once the request is recorded: the server's date,
    /// or its number of days, never one computed here, and how to undo it.
    ///
    /// agri-saas #3792's `login.deletionRequested` / `…NoDate`, but for the
    /// way back: the web's «отменете от „Профил“ → „Сигурност“» is the web's
    /// page, and on the phone signing in opens «Възстанови профила» itself.
    static func requested(erasesAt: Date?, graceDays: Int? = nil) -> String {
        let back = " Ако промените решението си, влезте отново и възстановете профила."
        if let erasesAt {
            return "Заявката за изтриване е записана. Профилът Ви ще бъде изтрит на "
                + BgDate.fullEndingSentence(erasesAt) + back
        }
        if let graceDays, graceDays > 0 {
            return "Заявката за изтриване е записана. Профилът Ви ще бъде изтрит след \(graceDays) дни." + back
        }
        return "Заявката за изтриване е записана." + back
    }
}
