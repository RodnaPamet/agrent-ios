import XCTest
@testable import Agrent

/// A tapped notification's way to its screen (#368): the link, the inbox it
/// waits in, the farm it needs, and the route it becomes. Synthetic slugs
/// and ids.
@MainActor
final class PushLinkTests: XCTestCase {
    // MARK: - The link

    /// The one link sent to phones today: a task assigned to the person
    /// (agri-saas `notifications/assignment.ts`).
    func testATaskLinkNamesItsFarmAndTask() {
        XCTAssertEqual(PushLink.parse("/t/ferma-1/farm-tasks/task-42"), .task(farm: "ferma-1", id: "task-42"))
        XCTAssertEqual(PushLink.parse("/t/ferma-1/farm-tasks/task-42?from=push"),
                       .task(farm: "ferma-1", id: "task-42"), "a query is not part of the path")
        XCTAssertEqual(PushLink.parse("/t/ferma-1/farm-tasks/a%2Fb"), .task(farm: "ferma-1", id: "a/b"),
                       "an encoded separator stays inside the id")
    }

    /// A Борса conversation (#473), first on the approved push list.
    func testAThreadLinkOpensTheConversation() {
        XCTAssertEqual(PushLink.parse("/t/ferma-1/exchange/threads/thr-7"), .thread(farm: "ferma-1", id: "thr-7"))
        XCTAssertEqual(PushLink.parse("/t/ferma-1/exchange/threads/thr-7")?.farm, "ferma-1")
        let route = AppRoute(.thread(farm: "ferma-1", id: "thr-7"))
        XCTAssertEqual(route, .conversation(threadID: "thr-7", commodity: nil))
        XCTAssertEqual(route.home, .exchange)
        XCTAssertNil(PushLink.parse("/t/ferma-1/grain/contracts"), "contracts have no phone screen")
    }

    /// A reply to my post (#584; agri-saas #2987): the channel, with the post
    /// in the query, since the web has no page for one post.
    func testAChannelReplyOpensItsThread() {
        XCTAssertEqual(PushLink.parse("/t/ferma-1/channels/ch-4?post=pst-8"),
                       .channel(farm: "ferma-1", id: "ch-4", post: "pst-8"))
        XCTAssertEqual(PushLink.parse("/t/ferma-1/channels/ch-4"), .channel(farm: "ferma-1", id: "ch-4", post: nil))
        XCTAssertEqual(PushLink.parse("/t/ferma-1/channels/ch-4?post="), .channel(farm: "ferma-1", id: "ch-4", post: nil),
                       "an empty post is the channel")
        XCTAssertEqual(PushLink.parse("/t/ferma-1/channels/ch-4?post=pst-8")?.farm, "ferma-1")
        XCTAssertEqual(AppRoute(.channel(farm: "ferma-1", id: "ch-4", post: "pst-8")), .channelID("ch-4", post: "pst-8"))
        XCTAssertEqual(AppRoute.channelID("ch-4", post: nil).home, .exchange)
        // The post's own page (agri-saas #3030), once the server sends it.
        XCTAssertEqual(PushLink.parse("/t/ferma-1/channels/ch-4/posts/pst-8"),
                       .channel(farm: "ferma-1", id: "ch-4", post: "pst-8"))
        XCTAssertNil(PushLink.parse("/t/ferma-1/channels/ch-4/posts"), "a post path with no post")
        XCTAssertNil(PushLink.parse("/t/ferma-1/channels/ch-4/members/u-1"), "not a post")
        XCTAssertNil(PushLink.parse("/t/ferma-1/channels"), "the directory is a menu sheet")
    }

    /// A personal message (backend 2, 2026-11-13; #593) links to
    /// `/t/{slug}/exchange/threads/dm/{conversationId}`: that conversation,
    /// never a Борса thread whose id is "dm". A push with no link opens the app.
    func testADirectMessageLinkOpensItsConversation() {
        XCTAssertEqual(PushLink.parse("/t/ferma-1/exchange/threads/dm/conv-3"),
                       .directMessage(farm: "ferma-1", id: "conv-3"))
        XCTAssertEqual(PushLink.parse("/t/ferma-1/exchange/threads/dm/conv-3")?.farm, "ferma-1")
        XCTAssertEqual(AppRoute(.directMessage(farm: "ferma-1", id: "conv-3")),
                       .directConversation(id: "conv-3", title: nil))
        XCTAssertNil(PushLink.parse("/t/ferma-1/exchange/threads/dm"), "no conversation: not a thread called «dm»")
        XCTAssertEqual(PushLink.parse("/t/ferma-1/exchange/threads/thr-7"), .thread(farm: "ferma-1", id: "thr-7"),
                       "positive control")
        XCTAssertNil(PushLink.parse(nil), "no link: open the app")
    }

    /// An agro warning opens its block; an interest or inquiry its listing,
    /// named in the fragment (#475).
    /// A machine's alert (#574; agri-saas #2948): that machine's day, on the
    /// farm's map tab.
    func testAMachineAlertOpensTheMachine() {
        XCTAssertEqual(PushLink.parse("/t/ferma-1/machines/ast-7"), .machine(farm: "ferma-1", id: "ast-7"))
        XCTAssertEqual(PushLink.parse("/t/ferma-1/machines/ast-7")?.farm, "ferma-1")
        XCTAssertEqual(AppRoute(.machine(farm: "ferma-1", id: "ast-7")), .machineID("ast-7"))
        XCTAssertEqual(AppRoute.machineID("ast-7").home, .locations)
        XCTAssertNil(PushLink.parse("/machines/ast-7"), "no farm, no link")
        XCTAssertNil(PushLink.parse("/t/ferma-1/machines/ast-7/track"))
    }

    func testABlockAndAListingOpen() {
        XCTAssertEqual(PushLink.parse("/t/ferma-1/locations/loc-3"), .location(farm: "ferma-1", id: "loc-3"))
        XCTAssertEqual(AppRoute(.location(farm: "ferma-1", id: "loc-3")), .locationID("loc-3"))
        XCTAssertEqual(AppRoute.locationID("loc-3").home, .locations)

        XCTAssertEqual(PushLink.parse("/t/ferma-1/exchange/my-interests#listing-lst-9"), .listing(farm: "ferma-1", id: "lst-9"))
        XCTAssertEqual(PushLink.parse("/t/ferma-1/exchange/my-listings#listing-lst-9"), .listing(farm: "ferma-1", id: "lst-9"))
        XCTAssertEqual(AppRoute(.listing(farm: "ferma-1", id: "lst-9")), .listingID("lst-9"))
        XCTAssertEqual(AppRoute.listingID("lst-9").home, .exchange)

        XCTAssertNil(PushLink.parse("/t/ferma-1/exchange/my-listings"), "no fragment: no listing to open")
        XCTAssertNil(PushLink.parse("/t/ferma-1/exchange/my-listings#other-9"))
        XCTAssertNil(PushLink.parse("/t/ferma-1/locations/loc-3/parcels"), "only the block itself")
        XCTAssertNil(PushLink.parse("/t/ferma-1/rent?locationId=loc-3"), "a lease has no phone screen")
    }

    /// The one unprefixed task link resolves only where the caller vouches
    /// for the farm (the notifications list), never for a push.
    func testAnUnprefixedTaskLinkNeedsTheListsFarm() {
        XCTAssertNil(PushLink.parse("/farm-tasks/task-9"), "a push names no farm: no guess")
        XCTAssertEqual(PushLink.parse("/farm-tasks/task-9", inFarm: "ferma-1"), .task(farm: "ferma-1", id: "task-9"))
        XCTAssertNil(PushLink.parse("/farm-tasks/", inFarm: "ferma-1"))
        XCTAssertEqual(PushLink.parse("/t/ferma-2/farm-tasks/task-9", inFarm: "ferma-1"), .task(farm: "ferma-2", id: "task-9"),
                       "a link that names its farm keeps it")
        XCTAssertNil(PushLink.parse("https://evil.example/farm-tasks/1", inFarm: "ferma-1"), "an absolute URL is never a link")
    }

    /// Only paths the server sends, and only ones the app can show.
    /// The quiet-hours summary leads to that farm's «Известия». The bare
    /// `/notifications` it sent before names no farm, and stays no link: on
    /// a phone in two farms it would open the wrong farm's list.
    func testTheSummaryOpensTheFarmsNotifications() {
        XCTAssertEqual(PushLink.parse("/t/ferma-1/notifications"), .notifications(farm: "ferma-1"))
        XCTAssertEqual(PushLink.parse("/t/ferma-1/notifications")?.farm, "ferma-1")
        XCTAssertEqual(PushLink.parse("/t/ferma-1/notifications").map(AppRoute.init), .notifications)
        XCTAssertNil(PushLink.parse("/notifications"))
        XCTAssertNil(PushLink.parse("/t//notifications"))
        XCTAssertNil(PushLink.parse("/t/ferma-1/notifications/n1"))
    }

    func testAnythingElseIsNoLink() {
        for link in [nil, "", "t/ferma-1/farm-tasks/1", "//elsewhere/t/ferma-1/farm-tasks/1",
                     "https://app.agrent.bg/t/ferma-1/farm-tasks/1", "/t/ferma-1/farm-tasks/",
                     "/t/ferma-1/farm-tasks/1/evidence", "/t//farm-tasks/1", "/t/ferma-1/assets/1",
                     "/farm-tasks/1"] {
            XCTAssertNil(PushLink.parse(link), String(describing: link))
        }
    }

    // MARK: - The inbox

    func testTheFarmsTabsTakeTheLinkOnce() {
        let inbox = PushInbox()
        inbox.receive(link: "/t/ferma-1/farm-tasks/task-42")
        XCTAssertNil(inbox.take(in: "ferma-2"), "another farm's tabs don't take it")
        XCTAssertEqual(inbox.take(in: "ferma-1"), .task(farm: "ferma-1", id: "task-42"))
        XCTAssertNil(inbox.take(in: "ferma-1"), "taken once")
    }

    /// The latest tap is what the person asked for: one the app can't show
    /// doesn't leave an older link to open in its place.
    func testTheLatestTapWins() {
        let inbox = PushInbox()
        inbox.receive(link: "/t/ferma-1/farm-tasks/1")
        inbox.receive(link: "/t/ferma-1/farm-tasks/2")
        XCTAssertEqual(inbox.current, .task(farm: "ferma-1", id: "2"))
        // A lease's link: the phone has no screen for it.
        inbox.receive(link: "/t/ferma-1/rent?locationId=9")
        XCTAssertNil(inbox.current)
    }

    /// A link from before a sign-out names the last person's farm.
    func testALinkFromAnotherSessionIsNotOpened() {
        let inbox = PushInbox()
        inbox.receive(link: "/t/ferma-1/farm-tasks/1")
        SessionEpoch.advance()
        XCTAssertNil(inbox.current)
        XCTAssertNil(inbox.take(in: "ferma-1"))
    }

    // MARK: - The farm

    private let farm1 = Farm(slug: "ferma-1", name: "Стопанство 1")
    private let farm2 = Farm(slug: "ferma-2", name: "Стопанство 2")

    func testTheGateOpensTheLinksFarmOnlyFromThePersonsList() {
        let link = PushLink.task(farm: "ferma-2", id: "1")
        XCTAssertEqual(FarmGate.linkStep(link, active: farm2, list: nil), .here)
        XCTAssertEqual(FarmGate.linkStep(link, active: farm1, list: nil), .wait, "the list decides")
        XCTAssertEqual(FarmGate.linkStep(link, active: farm1, list: [farm1, farm2]), .open(farm2))
        XCTAssertEqual(FarmGate.linkStep(link, active: farm1, list: [farm1]), .notYours)
        XCTAssertEqual(FarmGate.linkStep(link, active: nil, list: [farm2]), .open(farm2))
    }

    // MARK: - The screen

    func testATaskLinkOpensTheTaskOnZadachi() {
        let route = AppRoute(.task(farm: "ferma-1", id: "task-42"))
        XCTAssertEqual(route, .taskID("task-42"))
        XCTAssertEqual(route.home, .tasks)
        XCTAssertNotEqual(route, .taskID("task-43"))
    }

    /// The task's own read stands for the row a tap would have started
    /// from: the screen draws its title, kind and status from it.
    func testATaskReadMakesTheRowItsScreenNeeds() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "task-detail-task", withExtension: "json"))
        let item = try await WorkItemAPI.decodeDetail(from: Data(contentsOf: url))
        let row = WorkItemSummary(item: item)
        XCTAssertEqual(row.id, item.id)
        XCTAssertEqual(row.key, item.key)
        XCTAssertEqual(row.title, item.title)
        XCTAssertEqual(row.type, item.type)
        XCTAssertEqual(row.status, item.status)
        XCTAssertEqual(row.severity, item.severity)
        XCTAssertEqual(row.assigneeUserId, item.assigneeUserId)
    }

    /// A night of only personal messages (agri-saas #3133): «Съобщения».
    /// Positive control: one conversation still opens itself.
    func testANightOfMessagesOpensTheInbox() {
        XCTAssertEqual(PushLink.parse("/t/ferma-1/exchange/threads"), .messages(farm: "ferma-1"))
        XCTAssertEqual(PushLink.parse("/t/ferma-1/exchange/threads")?.farm, "ferma-1")
        XCTAssertEqual(AppRoute(.messages(farm: "ferma-1")), .exchangeInbox)
        XCTAssertEqual(AppRoute.exchangeInbox.home, .exchange)
        XCTAssertEqual(PushLink.parse("/t/ferma-1/exchange/threads/dm/clx0abc123"),
                       .directMessage(farm: "ferma-1", id: "clx0abc123"))
        XCTAssertNil(PushLink.parse("/exchange/threads"), "no farm, no link")
    }

    /// The 07:15 digest (#620): «За Вас», never a channel named "for-you".
    /// Positive control: a real channel id still opens its channel.
    func testTheDigestOpensForYouAheadOfTheChannelCase() {
        XCTAssertEqual(PushLink.parse("/t/ferma-1/channels/for-you"), .forYou(farm: "ferma-1"))
        XCTAssertEqual(PushLink.parse("/t/ferma-1/channels/for-you")?.farm, "ferma-1")
        XCTAssertEqual(AppRoute(.forYou(farm: "ferma-1")), .forYou)
        XCTAssertEqual(AppRoute.forYou.home, .exchange)
        XCTAssertEqual(PushLink.parse("/t/ferma-1/channels/clx0abc123"),
                       .channel(farm: "ferma-1", id: "clx0abc123", post: nil))
        XCTAssertNil(PushLink.parse("/channels/for-you"), "the server always sends the farm-shell form")
    }
}
