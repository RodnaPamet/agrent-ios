import Foundation

/// «Покани земеделец» — referrals through Viber (P10.5, agri-saas #1201;
/// owner ruling OD28). Contract: agri-saas `/api/social/referrals`.
///
/// ── A referral grants NOTHING ──
///
/// The invitee registers a farm of their OWN through the ordinary sign-up,
/// and is held for an access key like anybody else. Nothing here — on either
/// side of the wire — joins anybody to a farm. Inviting a colleague INTO this
/// farm is a different act (`TenantInvite`, «Членове») with a different noun.
///
/// ── What the inviter sees ──
///
/// One opaque code per person, the same under every farm; how many times the
/// link was opened; and the farms that registered through it, by the farm's
/// PUBLISHED name only, else «Стопанство (непубликувано)» (owner ruling
/// 2026-12-20). Never the person.
///
/// ── The OTHER invitation ──
///
/// A МЕХАНИЗАТОР joins THIS farm, so that one IS a grant, and it is not this
/// API: it is the existing staff invite (`POST {farm}/admin/members`, role
/// MECHANISATOR) — single-use, bound to one e-mail, and the only way past the
/// access-key gate. `MechanisatorInviteAPI` below; the screen keeps the two
/// visibly apart.
///
/// Person-scoped (`/api/social/`, not `/api/t/{slug}`), so the server's
/// operator confinement refuses a MECHANISATOR: the menu row is hidden from
/// them rather than offered and refused. Behind `social.referrals`, off by
/// default. Not cached: the counts are live, and `ResponseCache` is for
/// screens a farmer reads offline.
enum ReferralsAPI {
    static let flag = "social.referrals"
    static let path = "/api/social/referrals"

    /// GET: the caller's code and counts, `code` nil until minted.
    static func read() async throws -> OwnReferral {
        try await APIClient.shared.get(path, as: OwnReferral.self)
    }

    /// POST: mint on first ask, the same code afterwards (a link already
    /// forwarded to a Viber group must keep working). No body.
    static func ensure() async throws -> OwnReferral {
        try await APIClient.shared.post(path, body: EmptyBody(), as: OwnReferral.self)
    }

    /// GET, then POST only when there is no code yet: opening the screen IS
    /// asking for a link.
    static func load() async throws -> OwnReferral {
        let current = try await read()
        return current.code == nil ? try await ensure() : current
    }

    private struct EmptyBody: Encodable {}
}

/// A farm registered through the link: its PUBLISHED name, or nil.
struct ReferredFarm: Decodable, Equatable, Sendable {
    let name: String?
    let registeredAt: String
}

/// `OwnReferral` in the spec.
struct OwnReferral: Decodable, Equatable, Sendable {
    let code: String?
    let url: URL?
    let opened: Int
    let registered: Int
    let farms: [ReferredFarm]

    private enum CodingKeys: String, CodingKey { case code, url, opened, registered, farms }

    init(code: String?, url: URL?, opened: Int, registered: Int, farms: [ReferredFarm] = []) {
        self.code = code
        self.url = url
        self.opened = opened
        self.registered = registered
        self.farms = farms
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decodeIfPresent(String.self, forKey: .code)
        // An https URL or nothing: a link we would hand to Viber must not be
        // whatever a malformed answer happened to contain.
        url = (try c.decodeIfPresent(String.self, forKey: .url))
            .flatMap(URL.init(string:))
            .flatMap { $0.scheme == "https" ? $0 : nil }
        opened = (try? c.decodeIfPresent(Int.self, forKey: .opened)) ?? 0
        registered = (try? c.decodeIfPresent(Int.self, forKey: .registered)) ?? 0
        // Older servers sent no list; a missing one is an empty one.
        farms = (try? c.decodeIfPresent([ReferredFarm].self, forKey: .farms)) ?? []
    }
}

/// The personal МЕХАНИЗАТОР invitation (owner ruling 2026-12-20, §1a): the
/// existing staff invite with role MECHANISATOR. The server sends the
/// invitation e-mail itself and returns the personal link to forward too.
enum MechanisatorInviteAPI {
    static var path: String { "\(FarmPath.root)/admin/members" }

    struct Created: Decodable, Equatable, Sendable {
        let url: String?
        let emailSent: Bool?
    }

    private struct Body: Encodable {
        let email: String
        let role = "MECHANISATOR"
    }

    /// Mints ONE invitation for ONE e-mail. Never called by a test.
    static func create(email: String) async throws -> Created {
        try await APIClient.shared.post(path, body: Body(email: email), as: Created.self)
    }

    /// The server returns a path (`/invite/{token}`); the link to share is it
    /// on the server's own origin.
    static func link(from created: Created, base: URL) -> URL? {
        guard let path = created.url, path.hasPrefix("/invite/") else { return nil }
        return URL(string: path, relativeTo: base)?.absoluteURL
    }

    static func isValidEmail(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard let at = t.firstIndex(of: "@"), at != t.startIndex else { return false }
        let domain = t[t.index(after: at)...]
        return !t.contains(" ") && domain.contains(".") && !domain.hasPrefix(".") && !domain.hasSuffix(".")
    }

    /// The default text: personal, names the e-mail it is for, link last.
    static func message(email: String) -> String {
        "Здравейте! Каня Ви в стопанството ни в Агрент като механизатор. Влезте с \(email) чрез тази лична връзка (важи 7 дни):"
    }
}

/// The invitation's text, in one place so the screen and its tests agree.
enum ReferralMessage {
    /// The default the sender can rewrite — the web's `referrals.invite.defaultMessage`.
    static let defaultText =
        "Здравейте! Водя стопанството си в Агрент — дневник на полето, борса и канали за земеделци. Регистрирайте и Вие своето стопанство тук:"
    /// The web's `REFERRAL_MESSAGE_MAX`.
    static let maxLength = 500

    /// Text, then the link LAST (Viber previews the final url), with an
    /// em dash — the web's `shareKitForMessage`. An emptied message falls back
    /// to the default rather than sending a bare link with no explanation.
    static func compose(_ text: String, url: URL) -> String {
        let trimmed = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxLength))
        let body = trimmed.isEmpty ? defaultText : trimmed
        return "\(body) — \(url.absoluteString)"
    }

    /// `viber://forward?text=` — opens Viber's contact picker with the text
    /// filled in; the farmer still chooses who receives it.
    static func viberURL(for message: String) -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        guard let encoded = message.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "viber://forward?text=\(encoded)")
    }
}

enum ReferralWords {
    static let title = "Покани земеделец"
    static let lead = "Изпратете връзка на друг земеделец — най-лесно във Viber. Той ще може да регистрира свое стопанство в Агрент."
    static let ownFarm = "Поканата не добавя никого към Вашето стопанство и не дава достъп до него. Поканеният регистрира свое собствено стопанство."
    static let message = "Съобщение"
    static let messageHint = "Можете да го промените. Връзката се добавя накрая."
    static let viber = "Изпрати във Viber"
    static let share = "Сподели…"
    static let copy = "Копирай връзката"
    static let copied = "Копирано"
    static let viberMissing = "Viber не е инсталиран на този телефон. Използвайте «Сподели…»."
    static let countsPrivacy = "Виждате броя отваряния и стопанствата, регистрирани чрез Вашата покана — с публичното им име, ако са го публикували. Агрент не показва кой е отворил връзката."
    static let unpublishedFarm = "Стопанство (непубликувано)"
    static let farmsHeader = "Регистрирани стопанства"

    // The mechanisator invitation — a different thing, said so.
    static let mechTitle = "Покани механизатор в стопанството"
    static let mechLead = "Механизаторът влиза във Вашето стопанство и вижда само задачите и машините си. Не му трябва ключ за достъп."
    static let mechPersonal = "Тази връзка е лична: важи за един човек, за посочения имейл, веднъж и 7 дни. Не я публикувайте в група — за това е поканата по-горе."
    static let mechEmail = "Имейл на механизатора"
    static let mechCreate = "Създай лична покана"
    static let mechFailed = "Поканата не можа да бъде създадена. Проверете имейла и опитайте отново."
    static func mechCreated(_ email: String, emailed: Bool) -> String {
        emailed
            ? "Поканата е изпратена на \(email). Можете да му я препратите и във Viber."
            : "Поканата за \(email) е създадена, но имейлът не беше изпратен. Изпратете му връзката във Viber."
    }

    static func opened(_ n: Int) -> String { "Отворили връзката: \(n)" }
    static func registered(_ n: Int) -> String { "Регистрирали стопанство: \(n)" }
}
