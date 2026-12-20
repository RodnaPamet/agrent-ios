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
/// One opaque code per person, the same under every farm, and two COUNTS:
/// how many times the link was opened and how many people went on to register
/// their first farm. Never who — the server does not have an endpoint that
/// could say.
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

/// `OwnReferral` in the spec.
struct OwnReferral: Decodable, Equatable, Sendable {
    let code: String?
    let url: URL?
    let opened: Int
    let registered: Int

    private enum CodingKeys: String, CodingKey { case code, url, opened, registered }

    init(code: String?, url: URL?, opened: Int, registered: Int) {
        self.code = code
        self.url = url
        self.opened = opened
        self.registered = registered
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
    static let countsPrivacy = "Виждате само броя. Агрент не показва кой е отворил връзката или кой се е регистрирал."

    static func opened(_ n: Int) -> String { "Отворили връзката: \(n)" }
    static func registered(_ n: Int) -> String { "Регистрирали стопанство: \(n)" }
}
