import SwiftUI

/// A farm's second factor, presented in the app (#689).
///
/// ## Why this exists
///
/// Since agri-saas #3221 a native session is held PER FARM: a farm whose MFA
/// policy obliges a factor that was not presented in this session answers
/// `403 MFA_REQUIRED` on its `/api/t/{slug}/**` routes. Signing in again
/// through the browser sheet clears the farm that owes the factor, but an
/// Apple-only person has no browser sign-in, and the Apple ticket collects a
/// code for ONE farm — so a second farm stayed held, with no way through.
///
/// The server already accepts the code in-session:
/// `POST /api/t/{slug}/security/mfa/challenge/verify` resolves the session
/// from the bearer, checks the code against THE FARM IN THE URL (#3186), and
/// stamps that enrolment, which releases the farm on the next request. So the
/// app asks for the code where the refusal happens, for that farm, and the
/// open farm's screens are rebuilt when it is accepted.
///
/// `MFA_ENROLLMENT_REQUIRED` is not handled here: with no authenticator
/// enrolled there is no code to ask for, and that stays a message pointing at
/// the web's setup page.
enum FarmSecondFactorAPI {
    /// The open farm's verify route — the one farm this prompt is ever for.
    static func verifyPath(in farm: String?) -> String {
        FarmPath.root(for: farm) + "/security/mfa/challenge/verify"
    }

    /// `200 { success: true }` — accepted; `200 { success: false, remaining }`
    /// — a wrong code, with the attempts left before the rate limit. A `429`
    /// (too many attempts) arrives as an `APIError`, like any other refusal.
    struct Answer: Decodable, Sendable, Equatable {
        let success: Bool
        let remaining: Int?
    }

    /// NOT FIRED from tests, CI or A11yShots: it spends one of the person's
    /// rate-limited attempts against a real authenticator.
    static func verify(_ code: String, in farm: String) async throws -> Answer {
        let data = try await APIClient.shared.postReturningData(
            verifyPath(in: farm), body: ["code": code], idempotencyKey: nil)
        return try await APIClient.shared.decode(data, as: Answer.self)
    }
}

/// Which farm owes a code, and the prompt's state. One per app.
@MainActor
@Observable
final class FarmSecondFactor {
    static let shared = FarmSecondFactor()

    /// The farm the prompt is open for, as an `Identifiable` so a sheet can
    /// present it.
    struct Owed: Identifiable, Equatable, Sendable {
        let slug: String
        var id: String { slug }
    }

    /// Which words the sheet says: the farm's own prompt, or the code a
    /// pending deletion's cancel waits for (agri-saas #3792's
    /// `suspended.erasure.code*`).
    enum Purpose: Sendable { case farm, cancelDeletion }
    let purpose: Purpose
    /// The farm has no authenticator set up, so there is no code to give:
    /// the cancel's sheet then says whom to write to, and asks for nothing.
    private(set) var notSetUp = false

    /// The farm whose code is being asked for; nil while nothing is owed.
    var owed: Owed?
    private(set) var submitting = false
    private(set) var error: String?
    /// Bumped each time a code is refused, so the field can empty itself.
    private(set) var refusals = 0
    /// Bumped each time a farm is released: `FarmGate` keys the open farm's
    /// tabs on it, so every screen that was refused loads again.
    private(set) var releases = 0
    /// The farm the last accepted code was for; nil once another is asked.
    /// A sheet's closing reads it to tell an accepted code from «Не сега».
    private(set) var released: String?

    @ObservationIgnored private var observer: NSObjectProtocol?

    /// `listens: false` for a prompt a screen opens itself, for a farm it
    /// names (`ask(for:)`): the handover before deleting the account, which
    /// is no farm route and may run with no farm open at all.
    init(listens: Bool = true, purpose: Purpose = .farm) {
        self.purpose = purpose
        guard listens else { return }
        observer = NotificationCenter.default.addObserver(
            forName: APIClient.farmSecondFactorNotification, object: nil, queue: .main
        ) { [weak self] note in
            let slug = note.userInfo?["farm"] as? String
            MainActor.assumeIsolated { self?.refused(by: slug) }
        }
    }

    /// A route answered `MFA_REQUIRED`. Asked only for the OPEN farm: a
    /// background request to another of the person's farms (a push
    /// registration at launch) must not open a prompt for a farm they are
    /// not looking at, every time the app starts.
    func refused(by farm: String?, open: String? = FarmPath.openSlug) {
        guard let farm, !farm.isEmpty, farm == open, owed == nil else { return }
        error = nil
        notSetUp = false
        released = nil
        owed = Owed(slug: farm)
    }

    /// A screen's own request for one farm's code — not only the open one.
    func ask(for farm: String) {
        guard !farm.isEmpty, owed == nil else { return }
        error = nil
        notSetUp = false
        released = nil
        owed = Owed(slug: farm)
    }

    /// «Не сега»: the prompt closes, and the next refusal opens it again.
    func dismiss() {
        guard !submitting else { return }
        owed = nil
        error = nil
    }

    func submit(_ code: String,
                verify: @Sendable (String, String) async throws -> FarmSecondFactorAPI.Answer
                    = FarmSecondFactorAPI.verify(_:in:)) async {
        guard let farm = owed?.slug, code.count == 6, !submitting else { return }
        submitting = true
        error = nil
        defer { submitting = false }
        do {
            let answer = try await verify(code, farm)
            // The prompt may have been closed, or the session ended, while the
            // code was out: its answer is then nobody's.
            guard owed?.slug == farm else { return }
            if answer.success {
                released = farm
                owed = nil
                releases += 1
                // The cancel's code unlocks no farm on screen: said plainly.
                Self.announce(purpose == .cancelDeletion ? Words.accepted : Words.released)
            } else {
                error = purpose == .cancelDeletion ? AccountSuspensionText.codeWrong
                    : answer.remaining.map(AppleSignIn.Text.wrongCode(attemptsLeft:)) ?? AppleSignIn.Text.wrongCodeAgain
                refusals += 1
            }
        } catch {
            guard owed?.slug == farm else { return }
            switch Self.refusal(error) {
            case .wait(let seconds):
                self.error = AccountSuspensionText.codeWait(seconds: seconds)
            case .notSetUp where purpose == .cancelDeletion:
                notSetUp = true
                self.error = nil
            case .notSetUp:
                self.error = Words.notSetUp
            case .frozen:
                // A server from before #3792's exemption refuses this route
                // during the deletion freeze: said in words that fit it.
                self.error = Words.frozen
            case .other:
                self.error = UserMessage.text(for: error)
            }
        }
    }

    /// Back to how a fresh launch finds it (`SessionReset`).
    func reset() {
        owed = nil
        submitting = false
        error = nil
        notSetUp = false
        released = nil
        refusals = 0
    }

    /// A refused code, sorted. Pure, so it is tested without a code.
    enum Refusal: Equatable { case wait(Int), notSetUp, frozen, other }

    static func refusal(_ error: Error) -> Refusal {
        guard case APIClient.APIError.http(let status, let code, let message, _, let seconds) = error else {
            return .other
        }
        // The verify route's limiter answers `{ success, error, retryAfterMs }`
        // with no envelope; `APIClient` carries the wait (`bodyRetryAfter`).
        if status == 429, let seconds, seconds > 0 { return .wait(seconds) }
        if status == 403, code == "ACCOUNT_DELETION_PENDING" { return .frozen }
        // No enrolment for that farm: `badRequest('MFA not configured. …')`
        // in `verifyMfaChallenge`, a generic 400 (`BAD_REQUEST`) told apart
        // only by its English, whatever its code. agri-saas's follow-up gives
        // it `MFA_NOT_CONFIGURED`, taken too.
        if code == "MFA_NOT_CONFIGURED" { return .notSetUp }
        if status == 400, message?.hasPrefix("MFA not configured") == true { return .notSetUp }
        return .other
    }

    /// The farm's name for the sentences, from the lists this session has
    /// read; the slug where none has, as the web does for a farm its page
    /// did not list.
    static func farmName(_ slug: String) -> String {
        if let name = FarmStore.shared.farms?.first(where: { $0.slug == slug })?.name, !name.isEmpty { return name }
        if let open = ActiveFarm.shared.farm, open.slug == slug, let name = open.name, !name.isEmpty { return name }
        return slug
    }

    private static func announce(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }

    enum Words {
        static let title = "Код за стопанството"
        static let explanation = "Това стопанство изисква двуфакторно потвърждение. Въведете шестцифрения "
            + "код от приложението си за кодове."
        static let notNow = "Не сега"
        static let released = "Кодът е приет. Стопанството е отключено."
        static let accepted = "Кодът е приет."
        /// No authenticator for this farm, on the farm's own prompt and the
        /// handover's: the phone's own, as the web has no such sentence there.
        static let notSetUp = "Стопанството изисква код, а не сте настроили приложение за кодове. "
            + "Настройте го от уеб приложението и опитайте отново."
        static let frozen = "Кодът не може да бъде проверен, докато профилът Ви е заявен за изтриване. "
            + "Опитайте отново по-късно."
    }
}

/// The code a farm asks for before a pending deletion's cancel is honoured
/// (agri-saas #3792), asked on the screen that sent the cancel: the suspended
/// screen and the recovery screen run with no farm open, so the app's own
/// prompt, which answers only farm routes, never would.
struct CancelSecondFactorPrompt: ViewModifier {
    let auth: AuthClient
    @State private var factor = FarmSecondFactor(listens: false, purpose: .cancelDeletion)
    /// The farm the sheet was opened for, so its closing clears only that.
    @State private var asked: String?

    func body(content: Content) -> some View {
        content
            .onChange(of: auth.cancelOwesFactor, initial: true) { _, slug in
                guard let slug else { return }
                asked = slug
                factor.ask(for: slug)
            }
            .sheet(item: $factor.owed, onDismiss: {
                // «Не сега» only: an accepted code's closing is the release's.
                if factor.released == nil { auth.cancelFactorDismissed(for: asked) }
            }) { _ in
                FarmSecondFactorView(prompt: factor)
            }
            // Accepted: the cancel goes again by itself, as the person asked
            // for it already; a second farm that still wants one is named by
            // the next refusal, which opens this again.
            .onChange(of: factor.releases) {
                Task { await auth.cancelFactorAccepted() }
            }
    }
}

/// The code entry, as a sheet over the open farm.
struct FarmSecondFactorView: View {
    /// The app's prompt by default; a screen's own one where it opened it.
    @State private var prompt: FarmSecondFactor

    init(prompt: FarmSecondFactor = .shared) {
        _prompt = State(initialValue: prompt)
    }
    @State private var code = ""
    @FocusState private var fieldFocused: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private typealias Words = FarmSecondFactor.Words
    private typealias Shared = AppleSignIn.Text
    private typealias Cancel = AccountSuspensionText

    private var forCancel: Bool { prompt.purpose == .cancelDeletion }
    private var farmName: String { prompt.owed.map { FarmSecondFactor.farmName($0.slug) } ?? "" }
    private var explanation: String { forCancel ? Cancel.codeNeeded(farmName) : Words.explanation }
    private var fieldLabel: String { forCancel ? Cancel.codeLabel : Shared.codeField }
    private var submitLabel: String { forCancel ? Cancel.codeSubmit : Shared.confirm }

    var body: some View {
        ScrollableState {
            VStack(spacing: 20) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 56))
                    .foregroundStyle(Palette.Gold.text)
                    .accessibilityHidden(true)
                Text(Words.title)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                if prompt.notSetUp {
                    // No code exists to give: whom to write to, and nothing
                    // to type. The link is the privacy page's contact details.
                    Text(Cancel.codeNotSetUp(farmName))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Link(Cancel.privacyLink, destination: PolicyPage.privacy.url)
                        .accessibilityInputLabels(A11y.spokenNames(Cancel.privacyLink, "Contact details"))
                } else {
                    codeEntry
                }

                VStack(spacing: 12) {
                    if !prompt.notSetUp {
                        submitButton
                    }

                    Button {
                        prompt.dismiss()
                    } label: {
                        Text(Words.notNow).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(prompt.submitting)
                    .accessibilityInputLabels(A11y.spokenNames(Words.notNow, "Not now"))
                }
                .controlSize(.large)
            }
            .padding(.horizontal, typeSize.isAccessibilitySize ? 0 : 24)
            .padding()
        }
        .onAppear { fieldFocused = true }
        // Closed only by its buttons: a swipe down mid-check would leave the
        // answer arriving for a prompt nobody is looking at.
        .interactiveDismissDisabled(prompt.submitting)
        .onChange(of: prompt.error) { _, error in
            guard let error else { return }
            var line = AttributedString(error)
            line.accessibilitySpeechAnnouncementPriority = .high
            AccessibilityNotification.Announcement(line).post()
        }
        // The field is gone from under the cursor: the sentence that replaced
        // it is said.
        .onChange(of: prompt.notSetUp) { _, notSetUp in
            guard notSetUp else { return }
            var line = AttributedString(Cancel.codeNotSetUp(farmName))
            line.accessibilitySpeechAnnouncementPriority = .high
            AccessibilityNotification.Announcement(line).post()
        }
        .onChange(of: prompt.refusals) {
            code = ""
            fieldFocused = true
        }
    }

    @ViewBuilder
    private var codeEntry: some View {
        Text(explanation)
            .foregroundStyle(Palette.secondaryText)
            .multilineTextAlignment(.center)

        TextField(fieldLabel, text: $code, prompt: .fieldPrompt(Shared.codePrompt))
            .keyboardType(.numberPad)
            .textContentType(.oneTimeCode)
            .font(.title.monospacedDigit())
            .multilineTextAlignment(.center)
            .textFieldStyle(.roundedBorder)
            .focused($fieldFocused)
            .onSubmit {
                if code.count == 6 { Task { await prompt.submit(code) } }
            }
            .accessibilityLabel(fieldLabel)
            .onChange(of: code) { _, typed in
                let digits = AppleSignIn.digits(typed)
                if digits != typed { code = digits }
            }

        if let error = prompt.error {
            Text(error)
                .font(.subheadline)
                .foregroundStyle(Palette.error)
                .multilineTextAlignment(.center)
        }
    }

    private var submitButton: some View {
        Button {
            Task { await prompt.submit(code) }
        } label: {
            if prompt.submitting {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(Shared.checking)
            } else {
                Text(submitLabel)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
            }
        }
        .prominentButton()
        .disabled(code.count != 6 || prompt.submitting)
        .accessibilityInputLabels(A11y.spokenNames(submitLabel, "Confirm"))
    }
}
