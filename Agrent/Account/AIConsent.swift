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
/// an invoice, and the field briefing on «Дом». So for what the PERSON sends,
/// the phone does not need to be right about the state to be safe — a stale
/// «agreed» costs one refused request, which flips the state here
/// (`APIClient.aiConsentNotification`) and brings the question up.
///
/// Except for the second answer where the app writes farm facts into a
/// question itself («Анализ на риска»): the server cannot tell those facts
/// from words the person typed, so there the PHONE is the only gate, and a
/// stale «yes» — switched off on the web while the app was open — would send
/// them. That send reads the state afresh first and goes only on a fresh yes
/// (`confirmFarmData`), and no `/me` that started before the last consent
/// write may overwrite what that write answered (`writeMark`).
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
/// server therefore needs a newer app, and the screen says so. The other way
/// round, a server still serving an OLDER wording than this build's, is
/// refused here too: agreeing would record the old text, which this build
/// no longer shows.
///
/// ── Two answers (owner, 2026-12-22) ──
///
/// The first, «Функции с ИИ», lets any AI feature send what the person sends
/// it. The second, «Асистентът да вижда данните на стопанството»
/// (`extraData`), lets the assistant also send the farm's records, the
/// conversation so far and the notes it remembered. The second needs the
/// first: withdrawing the first withdraws both. With the second off the
/// server keeps the farm's data out of the assistant's request.
///
/// Where the APP gathers farm facts itself, the phone waits for the second
/// too: «Анализ на риска»'s question, and the field overview, which the
/// server composes from the farm's crops, areas and readings (owner,
/// 2026-12-22) and refuses on the first alone
/// (`AI_EXTRA_DATA_CONSENT_REQUIRED`). The photo hint and the invoice scan
/// send only what the person picked, and stay on the first.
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
    /// The second answer. Nil from a server before it (2026-12-22), which
    /// reads as off.
    let extraData: ExtraData?

    struct ExtraData: Decodable, Equatable, Sendable {
        let enabled: Bool
        let consentedAt: String?
        let version: String?
    }

    /// The assistant may send the farm's records with a question.
    var farmDataOn: Bool { !required && extraData?.enabled == true }

    init(consentedAt: String?, version: String?, currentVersion: String, provider: String, required: Bool,
         extraData: ExtraData? = nil) {
        self.consentedAt = consentedAt
        self.version = version
        self.currentVersion = currentVersion
        self.provider = provider
        self.required = required
        self.extraData = extraData
    }

    private enum CodingKeys: String, CodingKey {
        case consentedAt, version, currentVersion, provider, required, extraData
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        consentedAt = try c.decodeIfPresent(String.self, forKey: .consentedAt)
        version = try c.decodeIfPresent(String.self, forKey: .version)
        currentVersion = try c.decode(String.self, forKey: .currentVersion)
        provider = try c.decode(String.self, forKey: .provider)
        required = try c.decode(Bool.self, forKey: .required)
        // An odd second answer costs only itself: it reads as off.
        extraData = (try? c.decodeIfPresent(ExtraData.self, forKey: .extraData)) ?? nil
    }

    /// The moment, for «На {date} се съгласихте…».
    var consentedOn: Date? { consentedAt.flatMap(BgDate.parseInstant) }
    /// The moment of the second answer, for «Включено от {date}.».
    var farmDataConsentedOn: Date? { extraData?.consentedAt.flatMap(BgDate.parseInstant) }

    /// The server's wording is one this build can show.
    var wordingIsKnown: Bool { currentVersion == AIConsentText.version }

    /// Why an agreement can't be sent from this build, or nil when it can.
    /// The versions are dates, so the later one sorts last.
    var wordingRefusal: String? {
        if wordingIsKnown { return nil }
        return currentVersion > AIConsentText.version ? AIConsentText.newerWording : AIConsentText.olderServer
    }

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

    /// The second answer alone. Needs the first at this version
    /// (`AI_CONSENT_REQUIRED` otherwise).
    static let extraDataPath = "/api/account/ai-consent/extra-data"

    /// Both answers, from «Запазване». `agree` is literally `true`: the
    /// server checks identity, not truthiness. `extraData` is ALWAYS sent, true or
    /// false: the server requires it as a boolean, and a missing one would
    /// leave the second answer to whatever the server last held.
    struct Agree: Encodable, Equatable, Sendable {
        let agree = true
        let version: String
        let extraData: Bool

        private enum CodingKeys: String, CodingKey { case agree, version, extraData }

        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(agree, forKey: .agree)
            try c.encode(version, forKey: .version)
            try c.encode(extraData, forKey: .extraData)
        }
    }

    /// The second answer alone, on its own path: the wording it agrees to.
    struct AgreeExtraData: Encodable, Equatable, Sendable {
        let agree = true
        let version: String

        private enum CodingKeys: String, CodingKey { case agree, version }

        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(agree, forKey: .agree)
            try c.encode(version, forKey: .version)
        }
    }

    /// RECORDS AN AGREEMENT — a write, sent only by the person's tap. Nothing
    /// in development, CI or A11yShots sends it: under the UI-test seam every
    /// write is a 501 that never leaves the process. Idempotent on the server:
    /// agreeing again to the same version keeps the first date.
    static func agree(version: String, extraData: Bool) async throws -> AIConsentState {
        try await APIClient.shared.post(path, body: Agree(version: version, extraData: extraData),
                                        as: AIConsentState.self)
    }

    /// The second answer on: a write, by the person's tap only.
    static func agreeExtraData(version: String) async throws -> AIConsentState {
        try await APIClient.shared.post(extraDataPath, body: AgreeExtraData(version: version),
                                        as: AIConsentState.self)
    }

    /// The second answer off; the first stays.
    static func withdrawExtraData() async throws -> AIConsentState {
        let data = try await APIClient.shared.deleteReturningData(extraDataPath)
        return try await APIClient.shared.decode(data, as: AIConsentState.self)
    }

    /// Withdraws both answers. Never refused by the server.
    static func withdraw() async throws -> AIConsentState {
        let data = try await APIClient.shared.deleteReturningData(path)
        return try await APIClient.shared.decode(data, as: AIConsentState.self)
    }
}

/// This person's answer, as the phone knows it. One per session — the gates
/// on the assistant, the photo hint, the invoice scan and «Дом» all read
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
    /// A fresh read of our own is on its way: what waits on the answer shows
    /// that, rather than a question it may not need to ask.
    private(set) var reading = false
    /// Our own last read failed (not cancelled) and nothing has said since:
    /// what waits on the answer says so and offers to try again, rather than
    /// waiting for an answer that is not coming.
    private(set) var readFailed = false

    /// Moves at the start AND the end of every consent write. A read — a
    /// `/me` or our own — records it when it starts and is adopted only if it
    /// has not moved since: one that started before a write, or during it,
    /// may have been answered by the server before the write landed, and
    /// would undo it here (a `/me` started before a «switch off» answering
    /// after it would turn the switch back on).
    @ObservationIgnored private(set) var writeMark = 0

    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var extraObserver: NSObjectProtocol?
    @ObservationIgnored private let read: @MainActor () async throws -> AIConsentState
    @ObservationIgnored private let sendAgree: @MainActor (String, Bool) async throws -> AIConsentState
    @ObservationIgnored private let sendWithdraw: @MainActor () async throws -> AIConsentState
    @ObservationIgnored private let sendAgreeExtra: @MainActor (String) async throws -> AIConsentState
    @ObservationIgnored private let sendWithdrawExtra: @MainActor () async throws -> AIConsentState

    init(read: @escaping @MainActor () async throws -> AIConsentState = { try await AIConsentAPI.read() },
         agree: @escaping @MainActor (String, Bool) async throws -> AIConsentState = {
             try await AIConsentAPI.agree(version: $0, extraData: $1)
         },
         withdraw: @escaping @MainActor () async throws -> AIConsentState = { try await AIConsentAPI.withdraw() },
         agreeExtra: @escaping @MainActor (String) async throws -> AIConsentState = {
             try await AIConsentAPI.agreeExtraData(version: $0)
         },
         withdrawExtra: @escaping @MainActor () async throws -> AIConsentState = {
             try await AIConsentAPI.withdrawExtraData()
         },
         listens: Bool = true) {
        self.read = read
        self.sendAgree = agree
        self.sendWithdraw = withdraw
        self.sendAgreeExtra = agreeExtra
        self.sendWithdrawExtra = withdrawExtra
        guard listens else { return }
        observer = NotificationCenter.default.addObserver(
            forName: APIClient.aiConsentNotification, object: nil, queue: .main
        ) { [weak self] note in
            let provider = note.userInfo?["provider"] as? String
            let version = note.userInfo?["currentVersion"] as? String
            MainActor.assumeIsolated { self?.refused(provider: provider, currentVersion: version) }
        }
        extraObserver = NotificationCenter.default.addObserver(
            forName: APIClient.aiExtraDataNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refusedFarmData() }
        }
    }

    /// The AI features wait for the person's answer.
    var needsConsent: Bool { state?.required == true }

    /// The second answer is known to be yes. Unknown is NOT yes: where the
    /// app itself would write farm facts into a request, it waits for this.
    var farmDataOn: Bool { state?.farmDataOn == true }

    /// The provider to name, before the server has named one.
    var provider: String { state?.provider ?? AIConsentText.provider }

    /// A fresh `/me` answered. A write in flight is newer than it, and so is
    /// one that started or finished after this read began (`writeMark`). A
    /// caller with no mark (a test) is taken as reading now.
    func adopt(_ fresh: AIConsentState?, readAt mark: Int? = nil) {
        guard let fresh, !saving, mark == nil || mark == writeMark else { return }
        state = fresh
    }

    /// A route refused with `AI_CONSENT_REQUIRED`: the person is asked the
    /// next time they reach for an AI feature, wherever the refusal came from.
    func refused(provider: String?, currentVersion: String?) {
        guard !saving else { return }
        state = .refused(provider: provider, currentVersion: currentVersion, before: state)
    }

    /// A route refused for the second answer
    /// (`AI_EXTRA_DATA_CONSENT_REQUIRED`): it is off, whatever was last read,
    /// and what waits on it offers it again. The first stands.
    func refusedFarmData() {
        guard !saving, let state, state.extraData?.enabled != false else { return }
        self.state = AIConsentState(consentedAt: state.consentedAt, version: state.version,
                                    currentVersion: state.currentVersion, provider: state.provider,
                                    required: state.required,
                                    extraData: .init(enabled: false, consentedAt: nil, version: nil))
    }

    /// Our own read, where nothing has said yet — the gates call it as they
    /// appear. A failed read leaves it unknown, and the request answers for
    /// itself.
    func refreshIfUnknown() async {
        guard state == nil, !reading else { return }
        _ = await readFresh()
    }

    /// Our own read of the state, adopted by the same rule as a `/me`. Nil
    /// when it failed (the state is left as it was) or was overtaken.
    private func readFresh() async -> AIConsentState? {
        let epoch = SessionEpoch.current
        let mark = writeMark
        reading = true
        defer { reading = false }
        let answer: AIConsentState
        do {
            answer = try await read()
        } catch {
            if SessionEpoch.isCurrent(epoch), !Task.isCancelled { readFailed = true }
            return nil
        }
        guard SessionEpoch.isCurrent(epoch) else { return nil }
        readFailed = false
        adopt(answer, readAt: mark)
        return mark == writeMark ? answer : nil
    }

    /// Right before the app sends farm facts it wrote itself («Анализ на
    /// риска»): the second answer as the server holds it NOW. True only on a
    /// fresh yes. A failed read sends nothing and sets no shared `failure`:
    /// the sheet says it itself, and a read cancelled by the sheet closing
    /// must not surface later as an error in Профил.
    func confirmFarmData() async -> Bool {
        guard let answer = await readFresh() else { return false }
        return answer.farmDataOn
    }

    /// «Запазване» with the first switch on: both answers at once, the
    /// second as the person set it. True when the server recorded it.
    @discardableResult
    func agree(farmData: Bool) async -> Bool {
        guard !saving else { return false }
        if let refusal = state?.wordingRefusal {
            failure = refusal
            return false
        }
        saving = true
        failure = nil
        writeMark += 1
        defer { saving = false; writeMark += 1 }
        let epoch = SessionEpoch.current
        do {
            let answer = try await sendAgree(AIConsentText.version, farmData)
            guard SessionEpoch.isCurrent(epoch) else { return false }
            state = answer
            return !answer.required
        } catch {
            guard SessionEpoch.isCurrent(epoch) else { return false }
            if case APIClient.APIError.http(_, "AI_CONSENT_VERSION_MISMATCH"?, _, let params, _) = error {
                // The server serves another wording than this build shows:
                // newer, and the app needs updating; older, and it is the
                // server that has yet to catch up. Each says its own.
                let refused = AIConsentState.refused(provider: nil, currentVersion: params?["currentVersion"],
                                                     before: state)
                state = refused
                failure = refused.wordingRefusal ?? Self.failureText(for: error, fallback: AIConsentText.failed)
                return false
            }
            failure = Self.failureText(for: error, fallback: AIConsentText.failed)
            return false
        }
    }

    /// The first switch off in Профил: both answers withdrawn. True when the
    /// server recorded it.
    @discardableResult
    func withdraw() async -> Bool {
        await write(sendWithdraw)
    }

    /// The second switch on in Профил. The first must be on, at this
    /// build's wording, which the server checks as well.
    ///
    /// Not yet known (a launch with no answer so far): read first. A read
    /// that fails says so rather than leaving the tap without an answer.
    @discardableResult
    func agreeFarmData() async -> Bool {
        if state == nil {
            guard await readFresh() != nil else {
                failure = AIConsentText.loadFailed
                return false
            }
        }
        guard state?.required == false else { return false }
        if let refusal = state?.wordingRefusal {
            failure = refusal
            return false
        }
        return await write { [sendAgreeExtra] in try await sendAgreeExtra(AIConsentText.version) }
    }

    /// The second switch off in Профил; the first stays.
    @discardableResult
    func withdrawFarmData() async -> Bool {
        await write(sendWithdrawExtra)
    }

    /// A switch's write: one at a time, the server's answer adopted whole.
    private func write(_ send: @MainActor () async throws -> AIConsentState) async -> Bool {
        guard !saving else { return false }
        saving = true
        failure = nil
        writeMark += 1
        defer { saving = false; writeMark += 1 }
        let epoch = SessionEpoch.current
        do {
            let answer = try await send()
            guard SessionEpoch.isCurrent(epoch) else { return false }
            state = answer
            return true
        } catch {
            guard SessionEpoch.isCurrent(epoch) else { return false }
            // The first answer is not current on the server (withdrawn on the
            // web, or an older version): it is off here too, so the first
            // switch stops showing as on. `refused` itself skips a refusal
            // that lands while this write is saving.
            if case APIClient.APIError.http(403, "AI_CONSENT_REQUIRED"?, _, let params, _) = error {
                state = .refused(provider: params?["provider"], currentVersion: params?["currentVersion"],
                                 before: state)
            }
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
        reading = false
        readFailed = false
        failure = nil
    }

    /// The screen was closed with «Не сега»: its last failure goes with it.
    func clearFailure() { failure = nil }
}

/// The words, from agri-saas `messages/bg/app.json` `aiConsent.*` at #3789's
/// merge f6a767457 (live 2026-12-22), word for word, so the phone and the
/// web ask the same question.
/// Version 2026-12-26 is agri-saas #3977's, and went out here first: a server
/// that asks for a wording this build lacks switches its AI off.
///
/// The phone's own, where the web's is about a web page: `newerWording` and
/// `olderServer` (the web says to reload the page; the phone needs a newer
/// build), `withdrawn` (said aloud once the switch is off), and the
/// «Анализ на риска» ask (`farmDataAsk`, `farmDataWhere`), which the web
/// doesn't have.
enum AIConsentText {
    /// The wording below. Raise it with the words, and only to a version the
    /// server serves — see `AIConsentState`.
    static let version = "2026-12-26"
    /// Until the server names one.
    static let provider = "Anthropic"

    static let title = "Да се използват ли функциите с ИИ?"
    static func intro(_ provider: String) -> String {
        "Тези функции използват изкуствен интелект на \(provider) — външен доставчик в САЩ. Двете настройки са изключени, докато не ги включите."
    }

    /// The two switches (owner, 2026-12-22). Both start off.
    static let aiSwitch = "Функции с ИИ"
    static let aiLead = "Изпраща се само следното:"
    /// What each feature sends under the first switch, in the web's order.
    static let sent = [
        "Асистентът Агрент: текущият Ви въпрос.",
        "Подсказка по снимка: снимката, без данни за местоположение.",
        "Файл, прикачен към въпрос: снимката или файлът, за да познаем какво е.",
        "Фактура или стокова разписка: снимката или файлът.",
        "Обяснение на предупреждение: културите на блока, времето за последните дни и прогнозата за днес и утре, оставащите подходящи часове за пръскане и самото предупреждение с причините.",
        "Въпрос към базата знания: въпросът Ви и откъси от статиите в общия каталог, в които търсим отговора.",
    ]
    static let farmDataSwitch = "Асистентът да вижда данните на стопанството"
    static func farmDataBody(_ provider: String) -> String {
        "Асистентът Агрент ще може да чете записите на стопанството — дневник, задачи, разходи, блокове и складове, продуктите в „Склад“ (количествата и цените), имената на машините, документите, договорите и другите записи, които отваря или попълва по Ваша молба, сметката от „Калкулатор“ (количеството и стойността на зърното на склад, стойността на посевите, разходите, цената на равновесие, използваните цени и крайния резултат), обявите в „Борса“ и рисковете за полетата — и ще изпраща на \(provider) това, което прочете, заедно с предишните Ви разговори с асистента, запомнените бележки за Вас и екрана, на който сте. За да състави бележките, асистентът автоматично изпраща и Вашите съобщения от приключили разговори, включително отпреди да включите настройката. Базата знания ще търси и в статиите на Вашето стопанство и ще изпраща на \(provider) откъси от тях заедно с въпроса Ви. Обзорът на полетата се прави автоматично, когато отворите „Табло“ (в приложението за телефон: „Дом“), и изпраща имената, културите и площите на блоковете Ви, сателитните показатели, добивите, броя на задачите и записите в дневника и подходящи статии от базата знания. Без тази настройка асистентът получава само текущия Ви въпрос и не помни предишните, дори в същия разговор. Настройката е лична: важи само за Вас, а колега от стопанството може да я включи за себе си."
    }
    static let farmDataNeedsAI = "Може да се включи само заедно с „Функции с ИИ“."
    static let save = "Запазване"
    static func training(_ provider: String) -> String {
        "\(provider) няма право да използва тези данни за обучение на моделите си."
    }
    static let change = "Можете да промените всяка настройка по всяко време в профила си."
    static let privacyLink = "Политика за поверителност"
    static let notNow = "Не сега"
    static let failed = "Отговорът Ви не беше запазен. Опитайте отново."
    /// The phone's own: the server's wording is newer than this build's, and
    /// agreeing here would record a text the person was never shown.
    static let newerWording = "Текстът на съгласието е променен. Обновете приложението, за да го прочетете и потвърдите."
    /// The other way round: this build's text is newer than the server's,
    /// and agreeing would record the old one, which this build no longer
    /// shows.
    static let olderServer = "Функциите с ИИ не могат да се включат в момента. Опитайте отново по-късно."

    // Профил
    static let settingsTitle = "Функции с изкуствен интелект"
    /// «Включени от {date}.»; the year's «г.» is the full stop. Without a
    /// date (never from the server, which stamps it) the phone's «Включени.».
    static func onDescription(date: Date?) -> String {
        date.map { "Включени от " + BgDate.fullEndingSentence($0) } ?? "Включени."
    }
    static func offDescription(_ provider: String) -> String {
        "Изключени за Вас. Нищо не се изпраща на \(provider)."
    }
    static let withdrawn = "Функциите с ИИ вече са изключени за Вас."
    static func farmDataOnDescription(date: Date?) -> String {
        date.map { "Включено от " + BgDate.fullEndingSentence($0) } ?? "Включено."
    }
    static let farmDataOff = "Изключено. Асистентът получава само текущия Ви въпрос и не помни предишните, дори в същия разговор."
    /// The profile's second switch while the first is off.
    static let farmDataNeedsAIFirst = "Първо включете „Функции с ИИ“."
    /// «Анализ на риска» with the second switch off.
    static let farmDataAsk = "За анализа асистентът трябва да види данните на полето: култура, площ, сателитни показатели, реколти и последни дейности. Това става с „Асистентът да вижда данните на стопанството“."
    static let farmDataEnable = "Включване"
    static let farmDataWhere = "Можете да го изключите по всяко време в профила си, във „Функции с изкуствен интелект“."
    static let settingFailed = "Настройката не беше запазена. Опитайте отново."
    /// The web's `aiConsent.prompt.loadFailed`: the answer could not be read.
    static let loadFailed = "Настройката не можа да се зареди. Проверете връзката и опитайте отново."
    /// The web's `aiConsent.prompt.retry`.
    static let retry = "Опитайте отново"

    // «Дом»
    static let briefingPrompt = "Обзорът на полетата използва ИИ. Включете функциите с ИИ, за да го видите."
    static let briefingEnable = "Включване"
    /// The overview with the first switch on and the second off.
    static let briefingFarmDataPrompt = "Обзорът на полетата се прави от данните на стопанството. За да го видите, включете „Асистентът да вижда данните на стопанството“:"
}
