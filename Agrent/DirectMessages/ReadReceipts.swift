import Foundation

/// «Видяно 14:32» (agri-saas #3859): the newest of MY messages the other
/// person has seen, and when, by the server's clock.
///
/// Absent from a server before the field, and null when there is nothing to
/// say. The server never says why — not seen, a block, either person's switch
/// off — so neither does the phone: it shows nothing.
struct ReadReceipt: Decodable, Equatable, Sendable {
    let messageID: String
    let readAt: Date

    private enum CodingKeys: String, CodingKey { case messageID = "messageId", readAt }

    /// The day too when it was not today, as for a message's own time.
    func text(now: Date = Date(), calendar: Calendar = .current) -> String {
        "Видяно \(BgDate.messageTime(readAt, now: now, calendar: calendar))"
    }
}

/// The person's own switch, on by default and symmetric (owner, agri-saas
/// OD19): off, they neither show nor see it. Read from `/api/auth/me`
/// (`readReceipts`); there is no GET.
///
/// The switch itself is `ChannelDigestSwitch`, which holds nothing of the
/// digest but its default request.
enum ReadReceiptsAPI {
    static let path = "/api/account/read-receipts"

    static let title = "Показване на «Видяно»"
    static let note = "В личните разговори виждате кога са видени съобщенията Ви, и другите виждат кога сте видели техните. "
        + "Ако го изключите, няма да се показва и на двете страни."

    /// Профил's switch. A stored choice goes to the held `/me` too, unless it
    /// was answered after Изход: it is not the next person's.
    @MainActor
    static func makeSwitch() -> ChannelDigestSwitch {
        ChannelDigestSwitch(on: true, send: { wanted in
            let epoch = SessionEpoch.current
            let stored = try await set(wanted)
            if SessionEpoch.isCurrent(epoch) { CurrentUserStore.shared.adoptReadReceipts(stored) }
            return stored
        })
    }

    /// NOT FIRED against production by tests, CI or A11yShots.
    static func set(_ enabled: Bool) async throws -> Bool {
        struct Body: Encodable { let enabled: Bool }
        struct Answer: Decodable { let enabled: Bool }
        let data = try await APIClient.shared.putReturningData(path, body: Body(enabled: enabled))
        return try await APIClient.shared.decode(data, as: Answer.self).enabled
    }
}
