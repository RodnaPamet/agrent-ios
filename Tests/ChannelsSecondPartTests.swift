import XCTest
@testable import Agrent

/// The second part of «Канали» (#1001; agri-saas #3858, #3785, #2938): what is
/// offered, «@», «Полезно», closed and slowed-down channels, a ban from one
/// channel, and «Цени днес». Invented people and channels; nothing is sent.
final class ChannelsSecondPartTests: XCTestCase {

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    // MARK: - What is offered, and closed channels

    private let answer = Data("""
    {"channels":[
      {"id":"c1","key":"crop:wheat","nameBg":"Пшеница","joined":true,"banned":false,"suggested":false},
      {"id":"c2","key":"crop:barley","nameBg":"Ечемик","joined":false,"banned":false,"suggested":true},
      {"id":"c3","key":"oblast:BG-15","nameBg":"Плевен","joined":false,"banned":false,"suggested":true},
      {"id":"c4","key":"topic:water","nameBg":"Напояване","joined":false,"banned":false,"suggested":false},
      {"id":"c5","key":"input:diesel","nameBg":"Дизел","joined":false,"banned":false}
     ],
     "closed":[{"id":"c9","key":"topic:old","nameBg":"Стар канал","nameEn":"Old","banned":false},
               {"id":"c8","key":"topic:ban","nameBg":"Друг канал","nameEn":"Other","banned":true}]}
    """.utf8)

    func testWhatSuitsTheFarmIsInItsOwnGroupOnly() async throws {
        let channels = try await APIClient.shared.decode(answer, as: ChannelDirectory.self).channels
        let sections = ChannelWords.sections(channels)
        XCTAssertEqual(sections.map(\.title),
                       ["Моите канали", "Предложени за Вас", "Теми", "Торове, препарати и горива"])
        XCTAssertEqual(sections[1].channels.map(\.id), ["c2", "c3"])
        // Joined, it is one's own like any other.
        var joined = channels
        joined[1].joined = true
        let after = ChannelWords.sections(joined)
        XCTAssertEqual(after[0].channels.map(\.id), ["c2", "c1"])
        XCTAssertEqual(after[1].channels.map(\.id), ["c3"])
    }

    func testTheListIsAskedForTheOpenFarm() {
        XCTAssertEqual(ChannelsAPI.directoryPath(farm: "ferma-1"), "/api/social/channels?tenantSlug=ferma-1")
        XCTAssertEqual(ChannelsAPI.directoryPath(farm: nil), "/api/social/channels")
        XCTAssertEqual(ChannelsAPI.directoryPath(farm: ""), "/api/social/channels")
    }

    /// Offered, never joined for the person: the one join is their own button.
    func testNobodyIsJoinedByTheApp() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let files = try XCTUnwrap(FileManager.default.enumerator(
            at: root.appendingPathComponent("Agrent"), includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        XCTAssertGreaterThan(files.count, 50, "positive control")
        let joins = try files.flatMap { file in
            try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
                .filter { $0.contains("ChannelsAPI.join(") }.map { _ in file.lastPathComponent }
        }
        XCTAssertEqual(joins, ["ChannelsView.swift"])
        XCTAssertTrue(try source("Agrent/Channels/ChannelsView.swift")
            .contains(#"Button("Присъедини се") { Task { await setJoined(true) } }"#))
    }

    /// In no list, but a link to it finds it: its name, and its members' right
    /// to the photos, with nothing to write in.
    func testAClosedChannelIsFoundAndReadOnly() async throws {
        let directory = try await APIClient.shared.decode(answer, as: ChannelDirectory.self)
        XCTAssertFalse(directory.channels.contains { $0.id == "c9" })
        let closed = try XCTUnwrap(directory.channel("c9"))
        XCTAssertEqual(closed.nameBg, "Стар канал")
        XCTAssertTrue(closed.joined, "a member, so the server serves its photos")
        XCTAssertFalse(closed.banned)
        XCTAssertFalse(closed.mayWrite)
        XCTAssertEqual(directory.channel("c8")?.banned, true)
        XCTAssertEqual(directory.channel("c1")?.mayWrite, true, "positive control")
        XCTAssertNil(directory.channel("c7"))
        // A server from before `closed`.
        let older = try await APIClient.shared.decode(Data(#"{"channels":[]}"#.utf8), as: ChannelDirectory.self)
        XCTAssertEqual(older.closed, [])
        XCTAssertTrue(try source("Agrent/Channels/ChannelLinkView.swift").contains("ChannelsAPI.directory().channel(channelID)"))
    }

    // MARK: - Refusals

    func testARefusedPostSaysWhy() {
        func said(_ status: Int, _ code: String) -> String {
            UserMessage.text(for: APIClient.APIError.http(status: status, code: code, message: "In English."))
        }
        XCTAssertEqual(said(400, "CHANNEL_SLOW_MODE"),
                       "Каналът е в бавен режим. Изчакайте малко, преди да публикувате отново.")
        XCTAssertEqual(said(400, "CHANNEL_ARCHIVED"), "Този канал е затворен.")
        XCTAssertEqual(said(403, "CHANNEL_BANNED"), "Вече не можете да публикувате в този канал.")
        XCTAssertEqual(said(403, "CHANNEL_NOT_A_MEMBER"), "Присъединете се към канала, преди да публикувате в него.")
        XCTAssertEqual(said(400, "CHANNEL_TOO_MANY_MENTIONS"),
                       "В една публикация можете да споменете най-много пет души.")
        XCTAssertNotEqual(said(400, "CHANNEL_NO_SUCH_CODE"), said(400, "CHANNEL_ARCHIVED"), "positive control")
    }

    func testABanSaysWhereItsReasonWentAndHowToAsk() throws {
        XCTAssertTrue(ChannelWords.bannedHere.contains("Причината изпращаме на имейла Ви."))
        XCTAssertEqual(ChannelWords.bannedAppeal, "Как да поискате преразглеждане")
        let feed = try source("Agrent/Channels/ChannelsView.swift")
        XCTAssertTrue(feed.contains("Link(ChannelWords.bannedAppeal, destination: PolicyPage.contact.url)"))
        // A refused photo: for the ban, not for want of joining.
        XCTAssertTrue(try source("Agrent/Channels/ChannelAttachmentView.swift")
            .contains("note(banned ? ChannelWords.attachmentBanned : VoiceNoteWords.membersOnly)"))
        let thread = try source("Agrent/Channels/ChannelThreadView.swift")
        XCTAssertEqual(thread.components(separatedBy: "ChannelPostRow(").count - 1, 2, "positive control")
        XCTAssertEqual(thread.components(separatedBy: "showsMedia: true, banned: channel.banned)").count - 1, 2)
    }

    // MARK: - «@»

    private let ivan = ChannelMention(userId: "u1", name: "Иван")
    private let petrov = ChannelMention(userId: "u2", name: "Иван Петров")

    func testAPersonIsMentionedOnlyWhileTheNameStands() {
        let picks = [ivan, petrov]
        XCTAssertEqual(ChannelMentions.ids(in: "@Иван Петров и @Иван, елате", picks), ["u2", "u1"])
        XCTAssertEqual(ChannelMentions.ids(in: "@Иван Петров, елате", picks), ["u2"], "not the one whose name begins it")
        XCTAssertEqual(ChannelMentions.ids(in: "@Иванка знае", picks), [], "the name ends where its word ends")
        XCTAssertEqual(ChannelMentions.ids(in: "@Иванка знае, @Иван също", picks), ["u1"])
        XCTAssertEqual(ChannelMentions.ids(in: "Иван Петров", picks), [], "«@» deleted")
        XCTAssertEqual(ChannelMentions.ids(in: "", picks), [])
        XCTAssertEqual(ChannelMentions.ids(in: "@Иван @Иван", [ivan, ivan]), ["u1"], "told once")
    }

    func testANameGoesAtTheEndOfTheText() {
        XCTAssertEqual(ChannelMentions.naming(ivan, in: "", []).text, "@Иван ")
        XCTAssertEqual(ChannelMentions.naming(ivan, in: "Питам", []).text, "Питам @Иван ")
        XCTAssertEqual(ChannelMentions.naming(ivan, in: "Питам @", []).text, "Питам @Иван ", "one «@», not two")
        let twice = ChannelMentions.naming(petrov, in: "@Иван ", [ivan])
        XCTAssertEqual(ChannelMentions.ids(in: twice.text, twice.picks), ["u2", "u1"])
    }

    /// Two people of one name: the one named last is told, not the one whose
    /// name was deleted.
    func testANamesakeDoesNotTakeAnothersMention() {
        let first = ChannelMention(userId: "a", name: "ЗК Пример")
        let second = ChannelMention(userId: "b", name: "ЗК Пример")
        let now = ChannelMentions.naming(second, in: "Без никого ", [first])
        XCTAssertEqual(ChannelMentions.ids(in: now.text, now.picks), ["b"])
        XCTAssertEqual(now.picks, [second], "the deleted one is forgotten")
        // Both named, both told; one deleted, the later stays.
        let both = ChannelMentions.naming(second, in: "@ЗК Пример ", [first])
        XCTAssertEqual(Set(ChannelMentions.ids(in: both.text, both.picks)), ["a", "b"])
        XCTAssertEqual(ChannelMentions.ids(in: "@ЗК Пример ", both.picks), ["b"])
    }

    func testNeverMoreThanFive() {
        let picks = (1...7).map { ChannelMention(userId: "u\($0)", name: "Човек \($0)") }
        let text = picks.map { "@\($0.name)" }.joined(separator: " ")
        XCTAssertEqual(ChannelMentions.ids(in: text, picks).count, 5)
    }

    /// Two letters before anybody is looked for, and the look-up's path.
    func testThePickerWaitsForTwoLetters() throws {
        XCTAssertEqual(ChannelMentions.searchMinimum, 2)
        XCTAssertEqual(ChannelsAPI.mentionablePath("c1", query: "a b"), "/api/social/channels/c1/mentionable?q=a%20b")
        XCTAssertTrue(try source("Agrent/Channels/ChannelMentions.swift")
            .contains("guard words.count >= ChannelMentions.searchMinimum"))
    }

    func testThePeopleNamedGoWithTheMessage() throws {
        func sent(_ body: some Encodable) throws -> [String: Any] {
            try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as? [String: Any])
        }
        let post = try sent(ChannelsAPI.NewPost(body: "т", kind: "POST", tenantSlug: "ferma-1", mentionUserIds: ["u1"]))
        XCTAssertEqual(post["mentionUserIds"] as? [String], ["u1"])
        let reply = try sent(ChannelsAPI.NewReply(body: "т", alsoToChannel: false, tenantSlug: nil, mentionUserIds: ["u2"]))
        XCTAssertEqual(reply["mentionUserIds"] as? [String], ["u2"])
        XCTAssertNil(try sent(ChannelsAPI.NewPost(body: "т", kind: "POST", tenantSlug: nil))["mentionUserIds"],
                     "nobody named: the field is left out")

        // With a photo: one form field for each person.
        let form = APIClient.multipartBody(boundary: "B", file: Data("x".utf8), fileName: "a.jpg", mimeType: "image/jpeg",
                                           fields: ["body": "т"],
                                           repeated: [(name: "mentionUserIds", value: "u1"), (name: "mentionUserIds", value: "u2")],
                                           fileField: "photo")
        let text = try XCTUnwrap(String(data: form, encoding: .utf8))
        XCTAssertTrue(text.contains("name=\"mentionUserIds\"\r\n\r\nu1\r\n"))
        XCTAssertTrue(text.contains("name=\"mentionUserIds\"\r\n\r\nu2\r\n"))
        // What was typed decides, at sending.
        XCTAssertTrue(try source("Agrent/Channels/ChannelThreadView.swift")
            .contains("let named = ChannelMentions.ids(in: trimmed, mentions)"))
    }

    // MARK: - «Полезно»

    func testThePostCarriesItsCount() async throws {
        let page = try await APIClient.shared.decode(Data("""
        {"posts":[
          {"id":"p1","authorUserId":"u1","body":"т","createdAt":"2026-12-28T09:00:00.000Z","helpful":{"count":3,"mine":true}},
          {"id":"p2","authorUserId":"u1","body":"т","createdAt":"2026-12-28T08:00:00.000Z"},
          {"id":"p3","authorUserId":"u1","body":"","createdAt":"2026-12-28T07:00:00.000Z","deleted":true,
           "helpful":{"count":3,"mine":true}}
        ],"hasMore":false}
        """.utf8), as: ChannelPage.self)
        XCTAssertEqual(page.posts.map(\.helpful), [.init(count: 3, mine: true), .init(), .init()])
        XCTAssertEqual(page.posts[0].collapsed.helpful, .init(), "a deleted post says nothing")
        XCTAssertEqual(ChannelWords.helpfulCount(3), "Полезно: 3")
        XCTAssertEqual(ChannelWords.helpfulCount(0), "Полезно")
        XCTAssertEqual(ChannelsAPI.helpfulPath("p1"), "/api/social/channel-posts/p1/helpful")
    }
}

/// The press itself, with an invented server.
@MainActor
final class ChannelHelpfulTests: XCTestCase {
    private final class Server {
        var asked: [(String, Bool)] = []
        var answer = ChannelPost.Helpful()
        var refusal: Error?
    }

    private func post(_ count: Int = 2, mine: Bool = false, by author: String = "other", deleted: Bool = false) -> ChannelPost {
        var post = ChannelPost(id: "p", authorUserId: author, body: "т", kind: "POST", createdAt: Date(timeIntervalSince1970: 0),
                               deleted: deleted, resolvedAt: nil, replyCount: 0)
        post.helpful = .init(count: count, mine: mine)
        return post
    }

    private func helpful(_ server: Server) -> ChannelHelpful {
        ChannelHelpful { id, wanted in
            server.asked.append((id, wanted))
            if let refusal = server.refusal { throw refusal }
            return server.answer
        }
    }

    func testAPressCountsAndTheServersCountIsKept() async {
        let server = Server()
        server.answer = .init(count: 7, mine: true)
        let helpful = helpful(server)
        await helpful.toggle(post())
        XCTAssertEqual(helpful.now(post()), .init(count: 7, mine: true))
        // A later read says something else, and it counts from then on.
        XCTAssertEqual(helpful.now(post(9, mine: true)), .init(count: 9, mine: true))

        // Taken back, and somebody else took theirs back too.
        server.answer = .init(count: 5, mine: false)
        await helpful.toggle(post())
        XCTAssertEqual(helpful.now(post()), .init(count: 5, mine: false), "taken back")
        XCTAssertEqual(server.asked.map(\.1), [true, false])
    }

    func testARefusalTakesItBackAndSaysWhy() async {
        let server = Server()
        server.refusal = APIClient.APIError.http(status: 400, code: "CHANNEL_ARCHIVED", message: nil)
        let helpful = helpful(server)
        await helpful.toggle(post())
        XCTAssertEqual(helpful.now(post()), .init(count: 2, mine: false))
        XCTAssertEqual(helpful.refusal, .init(postID: "p", text: "Този канал е затворен."))
        helpful.reset()
        XCTAssertNil(helpful.refusal)
    }

    func testWhoMayPress() {
        let helpful = helpful(Server())
        XCTAssertTrue(helpful.mayPress(post(), me: "me", mayWrite: true))
        XCTAssertFalse(helpful.mayPress(post(by: "me"), me: "me", mayWrite: true), "not one's own")
        XCTAssertFalse(helpful.mayPress(post(deleted: true), me: "me", mayWrite: true))
        XCTAssertFalse(helpful.mayPress(post(), me: "me", mayWrite: false), "not joined, banned or closed")
        XCTAssertTrue(helpful.mayPress(post(mine: true), me: "me", mayWrite: false), "one's own can be taken back")
        XCTAssertFalse(helpful.mayPress(post(), me: nil, mayWrite: true), "before /me answers")
    }
}

/// «Цени днес» above a channel.
final class ChannelPriceTests: XCTestCase {
    func testOnlyAChannelWithAPriceHasOne() {
        XCTAssertEqual(ChannelPrice.priced("crop:wheat"), .wheat)
        XCTAssertEqual(ChannelPrice.priced("input:ammonium-nitrate"), .ammoniumNitrate)
        XCTAssertNil(ChannelPrice.priced("crop:lavender"), "no price is published")
        XCTAssertNil(ChannelPrice.priced("oblast:BG-15"))
        XCTAssertNil(ChannelPrice.priced("topic:wheat"), "by the prefix")
        XCTAssertNil(ChannelPrice.priced("wheat"))
    }

    private func price(on day: String, points: String? = nil) async throws -> ChannelPrice? {
        let points = points ?? #"[{"date":"\#(day)","price":187.5}]"#
        return ChannelPrice(try await APIClient.shared.decode(Data("""
        {"commodity":"wheat","range":"3m","generatedAt":"2026-12-28T10:00:00.000Z","series":[
          {"source":"mzh","region":"BG","stage":null,"unit":"EUR/t","currency":"EUR","label":null,
           "lastObservedAt":"\(day)","points":\(points)}]}
        """.utf8), as: PricesResponse.self))
    }

    func testAnOldPriceIsNotTodays() async throws {
        let fresh = try await price(on: "2026-12-21")
        XCTAssertEqual(fresh?.title, "Цени днес", "seven days, by the server's clock")
        XCTAssertEqual(fresh?.price.hasPrefix("187,5"), true)
        XCTAssertEqual(fresh?.details, ["МЗХ / САПИ", "Средна изкупна цена", "21 декември"])
        let old = try await price(on: "2026-12-20")
        XCTAssertEqual(old?.title, "Последна цена")
        let older = try await price(on: "2026-11-28")
        XCTAssertEqual(older?.details.last, "преди 30 дни")
        let none = try await price(on: "2026-12-21", points: "[]")
        XCTAssertNil(none, "no price, no row")
    }
}
