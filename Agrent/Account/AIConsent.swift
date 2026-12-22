import Foundation
import Observation

/// Consent to send this person's AI requests to the external AI provider
/// (#852; agri-saas #3728). App Store guideline 5.1.2(i) asks an app to say
/// who it shares personal data with for AI and to ask first. Owner ruling
/// 2026-12-21: ASK ONCE, before the person's first AI feature. Until they
/// agree, the AI features are off FOR THEM and the rest of the app works.
///
/// ── The server is the gate; this is how a person answers ──
///
/// Every route that sends a request to the provider refuses with
/// `403 AI_CONSENT_REQUIRED` until the person has agreed: the assistant (and
/// «Анализ на риска», which is the assistant), «Подсказка по снимка», reading
/// an invoice, and the field briefing on «Начало». So the phone does not need
/// to be right about the state to be safe — a stale «agreed» costs one refused
/// request, which flips the state here (`APIClient.aiConsentNotification`) and
/// brings the question up.
///
/// ── Per PERSON, and versioned ──
///
/// The agreement is the person's, not the farm's: it is about their own words
/// and photos. It rides `/api/auth/me` as `user.aiConsent`, and only a FRESH
/// `/me` is adopted here — a cached one may be from before the person agreed,
/// and would ask them again for nothing.
///
/// The version the phone sends is the version of ITS OWN WORDING
/// (`AIConsentText.version`), never the server's `currentVersion` echoed back.
/// The server refuses a mismatch so that nobody is recorded as agreeing to a
/// text they never saw; echoing would defeat that the day the disclosure
/// changes and this build still shows the old words. A newer wording on the
/// server therefore needs a newer app, and the screen says so.
struct AIConsentState: Decodable, Equatable, Sendable {
    /// When the CURRENT agreement was given (ISO 8601), or nil.
    let consentedAt: String?
    /// The version the person last agreed to; may be an older one.
    let version: String?
    /// The wording a client must show and send back.
    let currentVersion: String
    /// The provider the screen names.
    let provider: String
    /// True: ask before any AI feature; the AI routes answer 403.
    let required: Bool

    /// The moment, for «На {date} се съгласихте…».
    var consentedOn: Date? { consentedAt.flatMap(BgDate.parseInstant) }

    /// The server's wording is one this build can show.
    var wordingIsKnown: Bool { currentVersion == AIConsentText.version }

    /// What a refused AI request says: required, with the server's version
    /// and provider when it sent them.
    static func refused(provider: String?, currentVersion: String?, before: AIConsentState?) -> AIConsentState {
        AIConsentState(consentedAt: nil, version: before?.version,
                       currentVersion: currentVersion ?? before?.currentVersion ?? AIConsentText.version,
                       provider: provider ?? before?.provider ?? AIConsentText.provider,
                       required: true)
    }
}

enum AIConsentAPI {
    /// Under `/api/account/`: neither write is flag-gated on the server, so
    /// withdrawing is always possible.
    static let path = "/api/account/ai-consent"

    static func read() async throws -> AIConsentState {
        try await APIClient.shared.get(path, as: AIConsentState.self)
    }

    /// Literally `true`: the server checks identity, not truthiness.
    struct Agree: Encodable, Equatable, Sendable {
        let agree = true
        let version: String
    }

    /// RECORDS AN AGREEMENT — a write, sent only by the person's tap. Nothing
    /// in development, CI or A11yShots sends it: under the UI-test seam every
    /// write is a 501 that never leaves the process. Idempotent on the server:
    /// agreeing again to the same version keeps the first date.
    static func agree(version: String) async throws -> AIConsentState {
        try await APIClient.shared.post(path, body: Agree(version: version), as: AIConsentState.self)
    }

    /// Withdraws. Never refused by the server.
    static func withdraw() async throws -> AIConsentState {
        let data = try await APIClient.shared.deleteReturningData(path)
        return try await APIClient.shared.decode(data, as: AIConsentState.self)
    }
}

/// This person's answer, as the phone knows it. One per session — the gates
/// on the assistant, the photo hint, the invoice scan and «Начало» all read
/// the same answer — and reset at Изход (`SessionReset`): it is the person's.
@MainActor
@Observable
final class AIConsent {
    static let shared = AIConsent()

    /// nil until a fresh `/me`, a read of our own or a refusal has said.
    /// Unknown is NOT a refusal: the request goes, and the server answers
    /// for itself.
    private(set) var state: AIConsentState?
    private(set) var saving = false
    /// Why the last write did not land, said on the screen that sent it.
    private(set) var failure: String?

    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private let read: @MainActor () async throws -> AIConsentState
    @ObservationIgnored private let sendAgree: @MainActor (String) async throws -> AIConsentState
    @ObservationIgnored private let sendWithdraw: @MainActor () async throws -> AIConsentState

    init(read: @escaping @MainActor () async throws -> AIConsentState = { try await AIConsentAPI.read() },
         agree: @escaping @MainActor (String) async throws -> AIConsentState = { try await AIConsentAPI.agree(version: $0) },
         withdraw: @escaping @MainActor () async throws -> AIConsentState = { try await AIConsentAPI.withdraw() },
         listens: Bool = true) {
        self.read = read
        self.sendAgree = agree
        self.sendWithdraw = withdraw
        guard listens else { return }
        observer = NotificationCenter.default.addObserver(
            forName: APIClient.aiConsentNotification, object: nil, queue: .main
        ) { [weak self] note in
            let provider = note.userInfo?["provider"] as? String
            let version = note.userInfo?["currentVersion"] as? String
            MainActor.assumeIsolated { self?.refused(provider: provider, currentVersion: version) }
        }
    }

    /// The AI features wait for the person's answer.
    var needsConsent: Bool { state?.required == true }

    /// The provider to name, before the server has named one.
    var provider: String { state?.provider ?? AIConsentText.provider }

    /// A fresh `/me` answered. A write in flight is newer than it.
    func adopt(_ fresh: AIConsentState?) {
        guard let fresh, !saving else { return }
        state = fresh
    }

    /// A route refused with `AI_CONSENT_REQUIRED`: the person is asked the
    /// next time they reach for an AI feature, wherever the refusal came from.
    func refused(provider: String?, currentVersion: String?) {
        guard !saving else { return }
        state = .refused(provider: provider, currentVersion: currentVersion, before: state)
    }

    /// Our own read, where nothing has said yet — the gates call it as they
    /// appear. A failed read leaves it unknown, and the request answers for
    /// itself.
    func refreshIfUnknown() async {
        guard state == nil else { return }
        let epoch = SessionEpoch.current
        guard let answer = try? await read(), SessionEpoch.isCurrent(epoch) else { return }
        adopt(answer)
    }

    /// «Съгласен съм». True when the server recorded it.
    @discardableResult
    func agree() async -> Bool {
        guard !saving else { return false }
        if let state, !state.wordingIsKnown {
            failure = AIConsentText.newerWording
            return false
        }
        saving = true
        failure = nil
        defer { saving = false }
        let epoch = SessionEpoch.current
        do {
            let answer = try await sendAgree(AIConsentText.version)
            guard SessionEpoch.isCurrent(epoch) else { return false }
            state = answer
            return !answer.required
        } catch {
            guard SessionEpoch.isCurrent(epoch) else { return false }
            if case APIClient.APIError.http(_, "AI_CONSENT_VERSION_MISMATCH"?, _, let params, _) = error {
                // The server has a newer wording than this build shows.
                state = .refused(provider: nil, currentVersion: params?["currentVersion"], before: state)
            }
            failure = Self.failureText(for: error, fallback: AIConsentText.failed)
            return false
        }
    }

    /// «Оттегляне на съгласието». True when the server recorded it.
    @discardableResult
    func withdraw() async -> Bool {
        guard !saving else { return false }
        saving = true
        failure = nil
        defer { saving = false }
        let epoch = SessionEpoch.current
        do {
            let answer = try await sendWithdraw()
            guard SessionEpoch.isCurrent(epoch) else { return false }
            state = answer
            return true
        } catch {
            guard SessionEpoch.isCurrent(epoch) else { return false }
            failure = Self.failureText(for: error, fallback: AIConsentText.settingFailed)
            return false
        }
    }

    /// The server's reason when it gave one, otherwise the screen's own
    /// «…не беше запазен. Опитайте отново.» — a dropped connection is said
    /// by `UserMessage` too, so only an unexplained failure takes the
    /// fallback.
    static func failureText(for error: Error, fallback: String) -> String {
        if case APIClient.APIError.http(_, let code?, _, _, _) = error,
           UserMessage.bulgarian[code] != nil || UserMessage.interpolated(code: code, params: nil) != nil {
            return UserMessage.text(for: error)
        }
        if error is URLError { return UserMessage.text(for: error) }
        return fallback
    }

    /// Back to a fresh launch's: the next person's answer is their own.
    func reset() {
        state = nil
        saving = false
        failure = nil
    }

    /// The screen was closed with «Не сега»: its last failure goes with it.
    func clearFailure() { failure = nil }
}

/// The words, from agri-saas `messages/bg/app.json` `aiConsent.*` (#3728),
/// so the phone and the web ask the same question.
enum AIConsentText {
    /// The wording below. Raise it with the words, and only to a version the
    /// server serves — see `AIConsentState`.
    static let version = "2026-12-21"
    /// Until the server names one.
    static let provider = "Anthropic"

    static let title = "Да се използват ли функциите с ИИ?"
    static func intro(_ provider: String) -> String {
        "Тази функция използва изкуствен интелект на \(provider) — външен доставчик в САЩ."
    }
    static let sentTitle = "Какво се изпраща"
    static let sentBody = "Само това, което изпращате за съответната заявка: въпросът Ви, снимката (без данни за местоположение), фактурата или културите, площите и сателитните показатели на полетата Ви за обзора."
    static func training(_ provider: String) -> String {
        "\(provider) няма право да ги използва за обучение на моделите си."
    }
    static let askedOnce = "Питаме Ви само веднъж. Можете да оттеглите съгласието си по всяко време в профила си."
    static let privacyLink = "Политика за поверителност"
    static let agree = "Съгласен съм"
    static let notNow = "Не сега"
    static let failed = "Отговорът Ви не беше запазен. Опитайте отново."
    /// The phone's own: the server's wording is newer than this build's, and
    /// agreeing here would record a text the person was never shown.
    static let newerWording = "Текстът на съгласието е променен. Обновете приложението, за да го прочетете и потвърдите."

    // Профил
    static let settingsTitle = "Функции с изкуствен интелект"
    static func onDescription(date: Date?, provider: String) -> String {
        guard let date else {
            return "Съгласили сте се заявките Ви към ИИ да се изпращат на \(provider)."
        }
        return "На \(BgDate.full(date)) се съгласихте заявките Ви към ИИ да се изпращат на \(provider)."
    }
    static func offDescription(_ provider: String) -> String {
        "Функциите с ИИ са изключени за Вас. Нищо не се изпраща на \(provider)."
    }
    static let withdraw = "Оттегляне на съгласието"
    static let enable = "Включване на функциите с ИИ"
    static let withdrawn = "Функциите с ИИ вече са изключени за Вас."
    static let settingFailed = "Настройката не беше запазена. Опитайте отново."

    // «Начало»
    static let briefingPrompt = "Обзорът на полетата използва ИИ. Включете функциите с ИИ, за да го видите."
    static let briefingEnable = "Включване"
}
