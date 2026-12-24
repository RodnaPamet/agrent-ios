import XCTest
@testable import Agrent

/// Which farm the app opens, and where a queued record goes once farms can
/// change (agrent-ios#179). `FarmStore` is driven with its own identity,
/// memory, mirror and `/me` — nothing here touches the phone's real choice or
/// sends a request.
@MainActor
final class FarmStoreTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!

    /// The ASYNC overrides (#195): they take this class's main-actor
    /// isolation, which XCTest's synchronous `setUp`/`tearDown` can't.
    override func setUp() async throws {
        try await super.setUp()
        suite = "test.farms.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        try await super.tearDown()
    }

    private func identity(_ userID: String?) -> SessionIdentity {
        SessionIdentity(load: { userID }, save: { _ in })
    }

    private func me(_ id: String, tenant: (slug: String, name: String)?) -> CurrentUser {
        CurrentUser(id: id, name: nil, email: nil, role: "OWNER",
                    tenant: tenant.map { .init(id: "ten_\($0.slug)", name: $0.name, slug: $0.slug) })
    }

    /// The farm list, one answer per request (the last one repeats); nil is
    /// a request that fails. `onAsk` runs while a request is on its way —
    /// where a sign-out or a new farm lands in the tests that need one.
    @MainActor
    private final class FarmList {
        private var answers: [[FarmsAPI.Membership]?]
        private(set) var asked = 0
        var onAsk: (() -> Void)?

        init(_ answers: [[FarmsAPI.Membership]?]) { self.answers = answers }

        func load() throws -> [FarmsAPI.Membership] {
            asked += 1
            onAsk?()
            let answer = answers.count > 1 ? answers.removeFirst() : (answers.first ?? nil)
            guard let answer else { throw URLError(.notConnectedToInternet) }
            return answer
        }
    }

    /// A store whose `/me` is `answer`, counting how often it is asked — and
    /// adopting the answer's id as the real store does, since `/me` is how a
    /// fresh sign-in learns who it is. The farm list fails unless one is
    /// given, and the roles the store announces are collected rather than
    /// handed to the app's `CurrentUserStore`.
    private func store(
        identity: SessionIdentity, memory: FarmMemory? = nil, mirror: ActiveFarm = ActiveFarm(),
        answer: CurrentUser?, asked: (() -> Void)? = nil, changed: (() -> Void)? = nil,
        list: FarmList? = nil, roles: ((String?) -> Void)? = nil,
        dropped: (@Sendable (String, Set<String>) async -> Void)? = nil,
        gained: (() -> Void)? = nil
    ) -> FarmStore {
        let list = list ?? FarmList([nil])
        return FarmStore(
            identity: identity,
            memory: memory ?? FarmMemory(defaults: defaults),
            mirror: mirror,
            loadMe: {
                asked?()
                if let answer { identity.adopt(answer.id) }
                return answer
            },
            loadFarms: { try list.load() },
            // Never the app's real cache from a test.
            dropLostFarms: dropped ?? { _, _ in },
            // Never the simulator's real Keychain from a test.
            farmGained: { gained?() },
            onFarmChange: { changed?() },
            adoptRole: { roles?($0?.role) })
    }

    /// The server refuses `/api/social/` to somebody who is a MECHANISATOR in
    /// every farm of theirs, and to nobody else, whichever farm is open.
    func testOnlyAnOperatorInEveryFarmIsRefusedTheSocialSide() async {
        for (roles, expected) in [(["MECHANISATOR"], true), (["MECHANISATOR", "MECHANISATOR"], true),
                                  (["MECHANISATOR", "OWNER"], false), (["READER"], false), ([], false)] {
            let list = roles.enumerated().map { member("ferma-\($0.offset)", "Ферма", $0.element) }
            let farms = store(identity: identity("usr_a"), answer: nil, list: FarmList([list]))
            XCTAssertFalse(farms.isOperatorEverywhere, "nothing is hidden before the list is read")
            await farms.refreshFarms()
            XCTAssertEqual(farms.isOperatorEverywhere, expected, "\(roles)")
        }
    }

    /// #708: the farm list the server sent is what the cache keeps; a farm
    /// missing from it loses its cached responses.
    func testAReadListDropsTheCacheOfFarmsNoLongerListed() async {
        let list = FarmList([[member("ferma-1", "Ферма 1", "OWNER")]])
        let asked = expectation(description: "the cache was told which farms remain")
        let seen = Recorded()
        let farms = store(identity: identity("usr_a"), answer: nil, list: list, dropped: { user, slugs in
            await seen.set(user, slugs)
            asked.fulfill()
        })
        await farms.refreshFarms()
        await fulfillment(of: [asked], timeout: 60)
        let call = await seen.value
        XCTAssertEqual(call?.0, "usr_a")
        XCTAssertEqual(call?.1, ["ferma-1"])
    }

    /// A list that cannot be read says nothing about which farms are gone,
    /// so nothing is dropped: offline must not empty the cache.
    func testAnUnreadableListDropsNothing() async {
        let none = expectation(description: "no drop")
        none.isInverted = true
        let farms = store(identity: identity("usr_a"), answer: nil, list: FarmList([nil]),
                          dropped: { _, _ in none.fulfill() })
        await farms.refreshFarms()
        await fulfillment(of: [none], timeout: 0.5)
    }

    // MARK: - A farm joined in the browser (the token predates it)

    /// A farm new to the list marks the token, once, and before it is opened.
    func testAFarmNewToTheListMarksTheToken() async {
        let one = member("ferma-1", "Ферма 1", "OWNER"), two = member("ferma-2", "Ферма 2", "AGRONOMIST")
        var marks = 0
        let farms = store(identity: identity(nil), answer: me("usr_b", tenant: ("ferma-1", "Ферма 1")),
                          list: FarmList([[one], [one, two], [one, two], [two]]), gained: { marks += 1 })
        await farms.resolve()
        await farms.refreshFarms()
        XCTAssertEqual(marks, 0, "the open farm is not new")
        await farms.refreshFarms()
        XCTAssertEqual(marks, 1, "a farm joined since opens with a token that lacks it")
        await farms.refreshFarms()
        XCTAssertEqual(marks, 1, "every read of the same list costs a refresh")
        await farms.refreshFarms()
        XCTAssertEqual(marks, 1, "a farm that went is not one that came")
    }

    /// The first list after a launch has nothing to be compared with: a person
    /// with two farms must not pay a refresh on every launch.
    func testTheFirstListAfterALaunchMarksNothing() async {
        let memory = FarmMemory(defaults: defaults)
        memory.remember(Farm(slug: "ferma-2", name: "Ферма 2"), for: "usr_a")
        var marks = 0
        let farms = store(identity: identity("usr_a"), memory: memory, answer: nil,
                          list: FarmList([[member("ferma-1", "Ферма 1", "OWNER"),
                                           member("ferma-2", "Ферма 2", "OWNER")]]), gained: { marks += 1 })
        await farms.refreshFarms()
        XCTAssertEqual(farms.memberSlugs, ["ferma-1", "ferma-2"], "positive control: the list was read")
        XCTAssertEqual(marks, 0)
    }

    /// Invited while the phone said «Нямате стопанство»: the token lists no
    /// farm at all, and is marked while the farm is still closed.
    func testAFirstFarmByInvitationMarksTheTokenBeforeItOpens() async {
        let mirror = ActiveFarm()
        var openAtMark: [String?] = []
        let farms = store(identity: identity(nil), mirror: mirror, answer: me("usr_b", tenant: nil),
                          list: FarmList([[member("ferma-1", "Ферма 1", "AGRONOMIST")]]),
                          gained: { openAtMark.append(mirror.farm?.slug) })
        await farms.resolve()
        XCTAssertEqual(farms.state, .none, "positive control")
        await farms.refreshFarms()
        XCTAssertEqual(openAtMark, [nil], "the farm opened before the token was marked")
        XCTAssertEqual(mirror.farm?.slug, "ferma-1")
    }

    private actor Recorded {
        var value: (String, Set<String>)?
        func set(_ user: String, _ slugs: Set<String>) { value = (user, slugs) }
    }

    private func member(_ slug: String, _ name: String, _ role: String) -> FarmsAPI.Membership {
        FarmsAPI.Membership(slug: slug, name: name, role: role)
    }

    // MARK: - The order

    /// A returning person's farm is open before the first frame, and `/me`
    /// is not asked for it — the launch waits on nothing.
    func testARememberedFarmOpensWithoutAsking() async {
        let memory = FarmMemory(defaults: defaults)
        memory.remember(Farm(slug: "ferma-2", name: "Ферма 2"), for: "usr_a")
        var asks = 0
        let mirror = ActiveFarm()
        let farms = store(identity: identity("usr_a"), memory: memory, mirror: mirror,
                          answer: me("usr_a", tenant: ("ferma-1", "Ферма 1")), asked: { asks += 1 })

        XCTAssertEqual(farms.state, .active(Farm(slug: "ferma-2", name: "Ферма 2")), "not open at init")
        XCTAssertEqual(mirror.farm?.slug, "ferma-2", "paths would still be built for another farm")
        await farms.resolve()
        XCTAssertEqual(asks, 0, "a remembered farm waited on /me")
    }

    /// What push registers with (#272): the open farm before the list has
    /// been read, then every farm on the list — not only the open one, or a
    /// person would hear nothing from their other farms.
    func testThePushFarmsAreTheOpenOneThenTheWholeList() async {
        let farms = store(identity: identity(nil), answer: me("usr_b", tenant: ("ferma-1", "Ферма 1")),
                          list: FarmList([[member("ferma-1", "Ферма 1", "OWNER"),
                                           member("ferma-2", "Ферма 2", "MECHANISATOR")]]))
        XCTAssertEqual(farms.memberSlugs, [], "nothing is known before /me")
        await farms.resolve()
        XCTAssertEqual(farms.memberSlugs, ["ferma-1"], "the open farm, before any list")
        await farms.refreshFarms()
        XCTAssertEqual(farms.memberSlugs, ["ferma-1", "ferma-2"])
        farms.reset()
        XCTAssertEqual(farms.memberSlugs, [], "Изход leaves farms to register with")
    }

    /// A first sign-in on this phone starts at `/me`'s farm and remembers it
    /// — with `/me`'s role, which is the role on that same membership.
    func testAFirstSignInStartsAtMesFarm() async {
        let who = identity(nil)
        var roles: [String?] = []
        let farms = store(identity: who, answer: me("usr_b", tenant: ("ferma-1", "Ферма 1")),
                          roles: { roles.append($0) })
        XCTAssertEqual(farms.state, .resolving)

        await farms.resolve()
        XCTAssertEqual(farms.state, .active(Farm(slug: "ferma-1", name: "Ферма 1", role: "OWNER")))
        XCTAssertEqual(roles, ["OWNER"], "the first farm opened on no role at all")
        XCTAssertEqual(FarmMemory(defaults: defaults).farm(for: "usr_b")?.slug, "ferma-1",
                       "the next launch would wait on /me again")
    }

    /// Who it is is only known once `/me` answers — and then a farm this
    /// person chose before on this phone beats their OLDEST membership.
    func testAChoiceMadeOnThisPhoneBeatsTheOldestMembership() async {
        FarmMemory(defaults: defaults).remember(Farm(slug: "ferma-2", name: "Ферма 2"), for: "usr_a")
        let farms = store(identity: identity(nil), answer: me("usr_a", tenant: ("ferma-1", "Ферма 1")))

        await farms.resolve()
        XCTAssertEqual(farms.activeFarm?.slug, "ferma-2")
    }

    func testNoTenantIsNoFarm() async {
        let mirror = ActiveFarm()
        let farms = store(identity: identity(nil), mirror: mirror, answer: me("usr_c", tenant: nil))
        await farms.resolve()
        XCTAssertEqual(farms.state, .none)
        XCTAssertNil(mirror.farm)
    }

    /// No answer is not "no farm": offline on a first sign-in, the person may
    /// well have one.
    func testNoAnswerIsFailureNotNoFarm() async {
        let farms = store(identity: identity(nil), answer: nil)
        await farms.resolve()
        XCTAssertEqual(farms.state, .failed)
    }

    // MARK: - Never a farm nobody chose

    /// Somebody signed in with nothing remembered — a reinstall keeps the
    /// Keychain's session and loses `UserDefaults` — waits for `/me`. They
    /// are NOT opened on the farm the app was pinned to, member or not (#192).
    func testNothingRememberedOpensNoFarmBeforeMe() async {
        let mirror = ActiveFarm()
        let farms = store(identity: identity("usr_a"), mirror: mirror,
                          answer: me("usr_a", tenant: ("ferma-1", "Ферма 1")))
        XCTAssertEqual(farms.state, .resolving, "a farm was opened that nobody chose")
        XCTAssertNil(mirror.farm)
        XCTAssertNil(FarmMemory(defaults: defaults).farm(for: "usr_a"))

        await farms.resolve()
        XCTAssertEqual(farms.activeFarm?.slug, "ferma-1", "positive control: /me's farm opens")
    }

    // MARK: - Switching, naming, signing out

    /// The farm's own shared stores are reset on a CHANGE of farm — not on
    /// the first farm, and not on re-activating the same one.
    func testAChangeOfFarmResetsTheFarmsStores() {
        var resets = 0
        let farms = store(identity: identity("usr_a"), answer: nil, changed: { resets += 1 })
        farms.activate(Farm(slug: "ferma-1", name: nil))
        farms.activate(Farm(slug: "ferma-1", name: "Ферма 1"))
        XCTAssertEqual(resets, 0)
        farms.activate(Farm(slug: "ferma-2", name: nil))
        XCTAssertEqual(resets, 1)
    }

    /// A farm remembered by slug alone — as #179's seed left one — can be
    /// named by `/me`, and only by `/me` naming THAT farm.
    func testMeNamesTheOpenFarmOnly() {
        FarmMemory(defaults: defaults).remember(Farm(slug: "ferma-1", name: nil), for: "usr_a")
        let farms = store(identity: identity("usr_a"), answer: nil)
        farms.adoptName(from: .init(id: "ten_x", name: "Друга ферма", slug: "druga"))
        XCTAssertNil(farms.activeFarm?.name, "another farm's name was taken")
        farms.adoptName(from: .init(id: "ten_1", name: "Ферма 1", slug: "ferma-1"))
        XCTAssertEqual(farms.activeFarm, Farm(slug: "ferma-1", name: "Ферма 1"))
        XCTAssertEqual(FarmMemory(defaults: defaults).farm(for: "usr_a")?.name, "Ферма 1")
    }

    /// Изход closes the farm for whoever signs in next, and keeps the choice
    /// for the person who made it.
    func testSignOutClosesTheFarmAndKeepsTheChoice() {
        FarmMemory(defaults: defaults).remember(Farm(slug: "ferma-1", name: nil), for: "usr_a")
        let mirror = ActiveFarm()
        let farms = store(identity: identity("usr_a"), mirror: mirror, answer: nil)
        XCTAssertNotNil(mirror.farm, "positive control: a farm was open")
        farms.reset()
        XCTAssertEqual(farms.state, .resolving)
        XCTAssertNil(mirror.farm)
        XCTAssertEqual(FarmMemory(defaults: defaults).farm(for: "usr_a")?.slug, "ferma-1")
    }

    // MARK: - The farm list (stage 3)

    /// The list names a farm remembered by slug alone, says this person's
    /// role in it, and that role is what gates the screens — remembered for
    /// a launch with no signal. The same farm, so nothing is rebuilt.
    func testTheListNamesTheOpenFarmAndSaysTheRoleThere() async {
        FarmMemory(defaults: defaults).remember(Farm(slug: "ferma-1", name: nil), for: "usr_a")
        var roles: [String?] = []
        var resets = 0
        let list = FarmList([[member("ferma-1", "Ферма 1", "MECHANISATOR"),
                               member("ferma-2", "Ферма 2", "OWNER")]])
        let farms = store(identity: identity("usr_a"), answer: nil, changed: { resets += 1 },
                          list: list, roles: { roles.append($0) })
        XCTAssertEqual(farms.activeFarm, Farm(slug: "ferma-1", name: nil),
                       "positive control: the remembered farm, unnamed and with no role")

        await farms.refreshFarms()
        let named = Farm(slug: "ferma-1", name: "Ферма 1", role: "MECHANISATOR")
        XCTAssertEqual(farms.activeFarm, named)
        XCTAssertEqual(roles.last, "MECHANISATOR", "the screens would gate on the oldest membership's role")
        XCTAssertEqual(resets, 0, "the same farm was treated as a switch")
        XCTAssertEqual(FarmMemory(defaults: defaults).farm(for: "usr_a"), named,
                       "a launch with no signal would forget the role")
        XCTAssertEqual(farms.farms?.map(\.slug), ["ferma-1", "ferma-2"], "Профил has no list")
        XCTAssertNil(farms.lostAccess)
        XCTAssertFalse(farms.listUnavailable)
    }

    /// A remembered farm the list no longer has is CLOSED — the spec's
    /// "unreachable, not merely unlisted" — for the oldest membership, and
    /// the person is told which.
    func testAFarmNoLongerListedIsClosed() async {
        FarmMemory(defaults: defaults).remember(Farm(slug: "ferma-2", name: "Ферма 2", role: "OWNER"),
                                                for: "usr_a")
        var resets = 0
        var roles: [String?] = []
        let mirror = ActiveFarm()
        let farms = store(identity: identity("usr_a"), mirror: mirror, answer: nil,
                          changed: { resets += 1 },
                          list: FarmList([[member("ferma-1", "Ферма 1", "EDITOR")]]),
                          roles: { roles.append($0) })
        XCTAssertEqual(farms.activeFarm?.slug, "ferma-2", "positive control: the remembered farm opened")

        await farms.refreshFarms()
        XCTAssertEqual(farms.activeFarm, Farm(slug: "ferma-1", name: "Ферма 1", role: "EDITOR"))
        XCTAssertEqual(mirror.farm?.slug, "ferma-1", "paths would still be built for the farm that is gone")
        XCTAssertEqual(farms.lostAccess?.name, "Ферма 2", "the person would not be told")
        XCTAssertEqual(resets, 1, "the gone farm's badge and pauses would carry over")
        XCTAssertEqual(roles.last, "EDITOR")
        XCTAssertEqual(FarmMemory(defaults: defaults).farm(for: "usr_a")?.slug, "ferma-1",
                       "the next launch would open the gone farm again")

        farms.acknowledgeLostAccess()
        XCTAssertNil(farms.lostAccess)
    }

    /// No farm left is no farm — and nothing remembered, so the next launch
    /// does not open the gone one again.
    func testNoFarmLeftIsNoFarm() async {
        FarmMemory(defaults: defaults).remember(Farm(slug: "ferma-2", name: "Ферма 2", role: "OWNER"),
                                                for: "usr_a")
        var roles: [String?] = []
        let mirror = ActiveFarm()
        let farms = store(identity: identity("usr_a"), mirror: mirror, answer: nil,
                          list: FarmList([[]]), roles: { roles.append($0) })

        await farms.refreshFarms()
        XCTAssertEqual(farms.state, .none)
        XCTAssertNil(mirror.farm)
        XCTAssertEqual(farms.lostAccess?.slug, "ferma-2")
        XCTAssertNil(FarmMemory(defaults: defaults).farm(for: "usr_a"))
        XCTAssertEqual(roles.last, .some(nil), "the closed farm's role would still gate the screens")
    }

    /// Offline, nothing changes but the note — and the note goes once the
    /// list can be read.
    func testAListThatCannotBeReadChangesNothing() async {
        let remembered = Farm(slug: "ferma-2", name: "Ферма 2", role: "OWNER")
        FarmMemory(defaults: defaults).remember(remembered, for: "usr_a")
        let list = FarmList([nil, [member("ferma-2", "Ферма 2", "OWNER")]])
        let farms = store(identity: identity("usr_a"), answer: nil, list: list)

        await farms.refreshFarms()
        XCTAssertEqual(farms.activeFarm, remembered, "a failed read closed or changed the farm")
        XCTAssertNil(farms.farms)
        XCTAssertTrue(farms.listUnavailable, "Профил would not say why the list is missing")
        XCTAssertNil(farms.lostAccess)

        await farms.refreshFarms()
        XCTAssertFalse(farms.listUnavailable)
        XCTAssertEqual(farms.farms, [remembered])
    }

    /// A list asked for before a farm was CREATED does not have it, and must
    /// not close it: the answer is set aside and the list asked for again.
    func testAListFromBeforeAFarmWasCreatedDoesNotCloseIt() async {
        FarmMemory(defaults: defaults).remember(Farm(slug: "ferma-1", name: "Ферма 1", role: "OWNER"),
                                                for: "usr_a")
        let created = Farm(slug: "nova", name: "Нова ферма", role: "OWNER")
        let list = FarmList([[member("ferma-1", "Ферма 1", "OWNER")],
                             [member("ferma-1", "Ферма 1", "OWNER"), member("nova", "Нова ферма", "OWNER")]])
        var farms: FarmStore?
        // The wizard finishes while the first list is on its way.
        list.onAsk = { [unowned list] in if list.asked == 1 { farms?.open(created) } }
        farms = store(identity: identity("usr_a"), answer: nil, list: list)

        await farms?.refreshFarms()
        XCTAssertEqual(list.asked, 2, "the answer from before the farm existed was acted on")
        XCTAssertEqual(farms?.activeFarm, created, "a list from before the farm existed closed it")
        XCTAssertNil(farms?.lostAccess)
        XCTAssertEqual(farms?.farms?.map(\.slug), ["ferma-1", "nova"])
    }

    /// A's list answering after Изход is nobody's: it opens nothing, lists
    /// nothing, and rewrites nothing A chose.
    func testAListThatAnswersAfterIzhodIsDropped() async {
        FarmMemory(defaults: defaults).remember(Farm(slug: "ferma-2", name: "Ферма 2"), for: "usr_a")
        let list = FarmList([[member("ferma-1", "Ферма 1", "OWNER")]])
        var farms: FarmStore?
        list.onAsk = {
            SessionEpoch.advance()
            farms?.reset()
        }
        farms = store(identity: identity("usr_a"), answer: nil, list: list)
        XCTAssertEqual(farms?.activeFarm?.slug, "ferma-2", "positive control")

        await farms?.refreshFarms()
        XCTAssertEqual(farms?.state, .resolving, "A's list opened a farm for whoever signs in next")
        XCTAssertNil(farms?.farms, "A's farms would be listed in the next person's Профил")
        XCTAssertNil(farms?.lostAccess)
        XCTAssertEqual(FarmMemory(defaults: defaults).farm(for: "usr_a")?.slug, "ferma-2",
                       "A's choice was rewritten after Изход")
    }

    /// A farm the list closed is not reopened from `/me`, whose tenant still
    /// names it until it is re-read. Before the gate's modifiers moved off a
    /// `Group`, every change of state ran `resolve()` again, and this was a
    /// loop: reopened from `/me`, closed by the list, reopened…
    func testAClosedFarmIsNotReopenedFromMe() async {
        FarmMemory(defaults: defaults).remember(Farm(slug: "ferma-2", name: "Ферма 2", role: "OWNER"),
                                                for: "usr_a")
        var asks = 0
        let farms = store(identity: identity("usr_a"), answer: me("usr_a", tenant: ("ferma-2", "Ферма 2")),
                          asked: { asks += 1 }, list: FarmList([[]]))
        await farms.refreshFarms()
        XCTAssertEqual(farms.state, .none, "positive control: the list closed it")

        await farms.resolve()
        XCTAssertEqual(farms.state, .none, "/me reopened the farm the list had just closed")
        XCTAssertEqual(asks, 0, "/me was asked although the list had answered")
        XCTAssertNil(FarmMemory(defaults: defaults).farm(for: "usr_a"), "the closed farm was remembered again")
    }

    /// Invited on the web while this phone said «Нямате стопанство»: the next
    /// list lets them in, rather than leaving the wizard to make a second farm.
    func testAFarmGivenWhileThereWasNoneOpens() async {
        let farms = store(identity: identity(nil), answer: me("usr_c", tenant: nil),
                          list: FarmList([[member("ferma-1", "Ферма 1", "EDITOR")]]))
        await farms.resolve()
        XCTAssertEqual(farms.state, .none, "positive control: no farm yet")

        await farms.refreshFarms()
        XCTAssertEqual(farms.activeFarm, Farm(slug: "ferma-1", name: "Ферма 1", role: "EDITOR"))
        XCTAssertNil(farms.lostAccess, "nothing was lost")
    }

    /// A first sign-in that could not reach `/me` gets its farm from the list
    /// when the list can be read.
    func testAFirstSignInThatFailedOpensFromTheList() async {
        let farms = store(identity: identity(nil), answer: nil,
                          list: FarmList([[member("ferma-1", "Ферма 1", "OWNER")]]))
        await farms.resolve()
        XCTAssertEqual(farms.state, .failed, "positive control")

        await farms.refreshFarms()
        XCTAssertEqual(farms.activeFarm?.slug, "ferma-1")
    }

    /// Изход forgets the list and the role with the farm.
    func testSignOutForgetsTheListAndTheRole() async {
        var roles: [String?] = []
        let farms = store(identity: identity("usr_a"), answer: nil,
                          list: FarmList([[member("ferma-1", "Ферма 1", "OWNER")]]),
                          roles: { roles.append($0) })
        await farms.refreshFarms()
        XCTAssertNotNil(farms.farms, "positive control")
        farms.reset()
        XCTAssertNil(farms.farms)
        XCTAssertEqual(roles.last, .some(nil))
    }

    // MARK: - Words

    func testTheLostFarmIsNamedWithTheOneOpenNow() {
        XCTAssertEqual(
            FarmGate.lostAccessMessage(Farm(slug: "f2", name: "Ферма 2"), now: Farm(slug: "f1", name: "Ферма 1")),
            "«Ферма 2» вече не е сред стопанствата Ви. Отворено е стопанство «Ферма 1».")
        XCTAssertEqual(
            FarmGate.lostAccessMessage(Farm(slug: "ferma-3", name: nil), now: nil),
            "Стопанството, което беше отворено, вече не е сред стопанствата Ви.")
    }

    func testRolesAreSaidInBulgarianOrNotAtAll() {
        XCTAssertEqual(ProfileView.roleLabel("OWNER"), "Собственик")
        XCTAssertEqual(ProfileView.roleLabel("MECHANISATOR"), "Механизатор")
        XCTAssertNil(ProfileView.roleLabel("SUPERVISOR"), "an English token on a Bulgarian page")
        XCTAssertNil(ProfileView.roleLabel(nil))
    }
}

/// Paths follow the open farm, and a queued record follows the farm it was
/// made on — whichever is open when it is sent.
final class FarmPathTests: XCTestCase {
    private var saved: Farm?

    override func setUp() {
        super.setUp()
        saved = ActiveFarm.shared.farm
    }

    override func tearDown() {
        ActiveFarm.shared.set(saved)
        super.tearDown()
    }

    func testPathsFollowTheOpenFarm() {
        ActiveFarm.shared.set(Farm(slug: "ferma-1", name: nil))
        XCTAssertEqual(FarmPath.openSlug, "ferma-1")
        XCTAssertEqual(LocationsAPI.listPath, "/api/t/ferma-1/locations?kind=FIELD")
        ActiveFarm.shared.set(Farm(slug: "ferma-2", name: nil))
        XCTAssertEqual(LocationsAPI.listPath, "/api/t/ferma-2/locations?kind=FIELD", "a path kept the farm before")
    }

    /// With no farm open a farm path names NO farm — never the pinned one —
    /// and is refused before a request is built (#192, P4.3).
    func testWithNoFarmOpenAPathGoesNowhere() {
        ActiveFarm.shared.set(nil)
        let path = LocationsAPI.listPath
        XCTAssertEqual(path, "/api/t//locations?kind=FIELD", "a farm the person did not choose was put in the path")
        XCTAssertTrue(FarmPath.isUnscoped(path))
        XCTAssertThrowsError(try APIClient.url(for: path)) { error in
            guard case APIClient.APIError.noFarmOpen = error else { return XCTFail("refused as \(error)") }
        }
        XCTAssertEqual(UserMessage.text(for: APIClient.APIError.noFarmOpen), "Няма отворено стопанство.")

        ActiveFarm.shared.set(Farm(slug: "ferma-1", name: nil))
        XCTAssertFalse(FarmPath.isUnscoped(LocationsAPI.listPath))
        XCTAssertNoThrow(try APIClient.url(for: LocationsAPI.listPath), "positive control: a farm is open")
    }

    /// No farm, no cache key for a FARM path: its entry has to belong to a
    /// farm, and keying it under the pinned one is the guess #192 stopped
    /// making. The person's own `/me` is no farm's, and is cached either way —
    /// once per person, so an offline launch with no farm still has it.
    func testWithNoFarmOpenOnlyThePersonsDataIsCached() {
        let identity = SessionIdentity(load: { "usr_a" }, save: { _ in })
        ActiveFarm.shared.set(nil)
        XCTAssertNil(CacheScope.current(for: LocationsAPI.listPath, identity: identity))
        XCTAssertEqual(CacheScope.current(for: MeAPI.path, identity: identity),
                       CacheScope(userID: "usr_a", tenant: ""), "/me went uncached with no farm open")

        ActiveFarm.shared.set(Farm(slug: "ferma-1", name: nil))
        XCTAssertEqual(CacheScope.current(for: LocationsAPI.listPath, identity: identity),
                       CacheScope(userID: "usr_a", tenant: "ferma-1"))
        XCTAssertEqual(CacheScope.current(for: MeAPI.path, identity: identity),
                       CacheScope(userID: "usr_a", tenant: ""), "/me is kept per farm, so a switch loses it")
    }

    /// Every shape of a farm path with no farm in it is refused; a real one
    /// and anything merely similar are not.
    func testEveryUnscopedShapeIsCaught() {
        for unscoped in ["/api/t/", "/api/t/?q=1", "/api/t//locations", "/api/t//x?y=z"] {
            XCTAssertTrue(FarmPath.isUnscoped(unscoped), unscoped)
        }
        for scoped in ["/api/t/ferma-1/locations", "/api/t/ferma-1", "/api/tx/y", "/api/auth/me"] {
            XCTAssertFalse(FarmPath.isUnscoped(scoped), scoped)
        }
    }

    private func create(farm: String?) -> PendingOperation {
        PendingOperation(id: "op_1", locationID: "loc_1", ownerUserID: "usr_a", tenantSlug: farm,
                         parcelSummary: "x", payload: Data(), createdAt: Date(),
                         attempts: 0, lastAttemptAt: nil, lastError: nil)
    }

    /// A spray queued on one farm goes to that farm after a switch — sent to
    /// the farm open now, its location id would be "not found" and refused.
    func testAQueuedRecordGoesToTheFarmItWasMadeOn() {
        ActiveFarm.shared.set(Farm(slug: "ferma-1", name: nil))
        XCTAssertEqual(OutboxStore.replay(for: create(farm: "ferma-2")),
                       .create(path: "/api/t/ferma-2/locations/loc_1/operations", idempotencyKey: "op_1"))

        let mark = PendingOperation.mark(
            PendingOperation.LineMark(taskID: "tsk_1", lineID: "opl_1", status: "DONE", seenVersion: 3),
            ownerUserID: "usr_a", summary: "x", payload: Data(), reason: nil)
        var stampedMark = mark
        stampedMark.tenantSlug = "ferma-2"
        XCTAssertEqual(OutboxStore.replay(for: stampedMark),
                       .mark(path: "/api/t/ferma-2/field-operations/tsk_1/parcels/opl_1", seenVersion: 3))
    }

    /// A row from before records carried a farm was made on the pinned one.
    func testARowFromBeforeFarmsGoesToThePinnedFarm() throws {
        ActiveFarm.shared.set(Farm(slug: "ferma-1", name: nil))
        let encoded = try JSONEncoder().encode(create(farm: nil))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertNil(object["tenantSlug"], "positive control: a nil farm is not written")
        object.removeValue(forKey: "tenantSlug")
        let legacy = try JSONDecoder().decode(
            PendingOperation.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(legacy.tenant, Config.pinnedFarmSlug)
        XCTAssertEqual(OutboxStore.replay(for: legacy),
                       .create(path: "/api/t/\(Config.pinnedFarmSlug)/locations/loc_1/operations",
                               idempotencyKey: "op_1"))
    }

    /// Queued on the farm open now; a row that already says its farm keeps it.
    func testEnqueueStampsTheOpenFarm() {
        ActiveFarm.shared.set(Farm(slug: "ferma-1", name: nil))
        XCTAssertEqual(OutboxStore.stamped(create(farm: nil)).tenantSlug, "ferma-1")
        XCTAssertEqual(OutboxStore.stamped(create(farm: "ferma-2")).tenantSlug, "ferma-2")
        // No farm open: nothing to stamp — and not the pinned farm either.
        ActiveFarm.shared.set(nil)
        XCTAssertNil(OutboxStore.stamped(create(farm: nil)).tenantSlug, "a row was given a farm nobody had open")
    }
}

/// The open farm's role is the role every screen gates on: `CurrentUserStore`
/// hands it out in `user`, and tells the bar (agrent-ios#179, stage 3).
@MainActor
final class FarmRoleTests: XCTestCase {
    private var operatorFlags: [Bool] = []
    private var tabs: [CurrentUser] = []

    private func store(answer: CurrentUser?) -> CurrentUserStore {
        CurrentUserStore(
            fetchCacheFirst: { .init(user: answer) },
            fetchFresh: { answer.map { .loaded($0, .fresh) } ?? .failed("offline") },
            identity: SessionIdentity(load: { nil }, save: { _ in }),
            flags: FeatureFlags(),
            adoptTabs: { [unowned self] in self.tabs.append($0) },
            adoptOperator: { [unowned self] in self.operatorFlags.append($0) })
    }

    private let oldest = CurrentUser(id: "usr_a", name: "А", email: "a@example.invalid", role: "OWNER",
                                     bottomTabOrder: ["/tasks"])

    func testTheOpenFarmsRoleIsTheUsersRole() async {
        let store = store(answer: oldest)
        let first = await store.load()
        XCTAssertEqual(first?.role, "OWNER", "positive control: /me's role until a farm says")

        store.adoptRoleHere("MECHANISATOR", permissions: .init(canWrite: false))
        XCTAssertEqual(store.user?.role, "MECHANISATOR")
        XCTAssertEqual(store.user?.isOperator, true)
        XCTAssertEqual(store.user?.mayWrite, false, "the farm's own tier, not the oldest membership's")
        XCTAssertEqual(operatorFlags, [true], "the bar kept the oldest membership's tabs")
        let later = await store.load()
        XCTAssertEqual(later?.role, "MECHANISATOR", "a screen loading /me got the oldest membership's role")
        let settled = await store.settled()
        XCTAssertEqual(settled?.role, "MECHANISATOR")

        store.adoptRoleHere(nil)
        XCTAssertEqual(store.user?.role, "OWNER", "no farm role: /me's stands")
        XCTAssertEqual(operatorFlags, [true, false])
    }

    /// Known before `/me` answers — a remembered farm on an offline launch —
    /// it shapes the bar at once, and the bar `/me` then builds.
    func testARoleKnownBeforeMeAnswersShapesTheBar() async {
        let store = store(answer: oldest)
        store.adoptRoleHere("MECHANISATOR")
        XCTAssertEqual(operatorFlags, [true], "an operator's offline launch drew tabs that 403")

        _ = await store.load()
        XCTAssertEqual(tabs.last?.isOperator, true, "/me's answer put the oldest membership's tabs back")
        XCTAssertEqual(tabs.last?.bottomTabOrder, ["/tasks"], "the bar order is the person's, not the farm's")
    }

    /// A foreground refresh hands out the farm's role too.
    func testARefreshKeepsTheFarmsRole() async {
        let store = store(answer: oldest)
        store.adoptRoleHere("READER")
        let fresh = await store.refresh()
        XCTAssertEqual(fresh?.role, "READER")
        XCTAssertEqual(tabs.last?.role, "READER")
    }

    func testIzhodForgetsTheRole() async {
        let store = store(answer: oldest)
        _ = await store.load()
        store.adoptRoleHere("READER")
        store.clear()
        store.adoptForTesting(oldest)
        XCTAssertEqual(store.user?.role, "OWNER", "the departing farm's role reached the next session")
    }

    /// Only the role moves: everything else is the person's own.
    func testInFarmReplacesTheRoleAlone() {
        let there = oldest.inFarm(role: "READER")
        XCTAssertEqual(there.role, "READER")
        XCTAssertEqual(there.id, oldest.id)
        XCTAssertEqual(there.bottomTabOrder, oldest.bottomTabOrder)
        XCTAssertEqual(oldest.inFarm(role: nil), oldest)
    }

    // MARK: - The server's permission tier (#312, agri-saas #1768)

    private func meAnswering(role: String, permissions: String?) throws -> CurrentUser {
        let tier = permissions.map { #","permissions":\#($0)"# } ?? ""
        let json = #"{"user":{"id":"usr_1","role":"\#(role)"\#(tier)},"tenant":null}"#
        return try JSONDecoder().decode(CurrentUser.self, from: Data(json.utf8))
    }

    /// The server's own `canWrite` decides, in both directions, whatever the
    /// role says — so a role whose level moves on the server moves here too.
    func testTheServersTierDecidesWhoIsOfferedAWrite() throws {
        let tier = #"{"canRead":true,"canWrite":%@,"canAdmin":false,"canAudit":false,"canExport":false}"#
        let editorRefused = try meAnswering(role: "EDITOR", permissions: tier.replacingOccurrences(of: "%@", with: "false"))
        XCTAssertEqual(editorRefused.permissions, .init(canWrite: false, canAdmin: false, canExport: false))
        XCTAssertFalse(editorRefused.mayWrite, "an editor the server says may not write")
        let readerAllowed = try meAnswering(role: "READER", permissions: tier.replacingOccurrences(of: "%@", with: "true"))
        XCTAssertTrue(readerAllowed.mayWrite, "a reader the server says may write")
        XCTAssertTrue(readerAllowed.mayCreateOperations)
    }

    /// Not told is not "no": absent, null or unreadable offers the write —
    /// the copied ladder is gone (#312) — and costs nothing else of `/me`.
    func testWithoutATierTheWriteIsOffered() throws {
        for permissions in [nil, "null", #"{"canWrite":"yes"}"#, "[]"] {
            let reader = try meAnswering(role: "READER", permissions: permissions)
            XCTAssertNil(reader.permissions, permissions ?? "absent")
            XCTAssertTrue(reader.mayWrite, "a role alone is not a tier")
            XCTAssertEqual(reader.id, "usr_1")
        }
    }

    /// `/me`'s tier is its OLDEST membership's, as its role is. The open
    /// farm's own tier, from the farm list, replaces it; another farm's role
    /// without one drops it rather than lend the oldest farm's to this one.
    func testTheOpenFarmsTierReplacesTheOldestMemberships() throws {
        let owner = try meAnswering(role: "OWNER", permissions: #"{"canRead":true,"canWrite":true,"canAdmin":true,"canAudit":true,"canExport":true}"#)
        let readerHere = owner.inFarm(role: "READER", permissions: .init(canWrite: false))
        XCTAssertEqual(readerHere.role, "READER")
        XCTAssertFalse(readerHere.mayWrite, "the oldest farm's write tier leaked into a farm where they read")

        let untold = owner.inFarm(role: "READER")
        XCTAssertNil(untold.permissions, "another farm's role kept the oldest membership's tier")
        XCTAssertTrue(untold.mayWrite, "no tier for the open farm fails open")

        XCTAssertEqual(owner.inFarm(role: "OWNER").permissions, owner.permissions, "the same role keeps /me's")
        XCTAssertEqual(owner.inFarm(role: nil), owner)
        XCTAssertFalse(owner.inFarm(role: "OWNER", permissions: .init(canWrite: false)).mayWrite,
                       "the farm's own tier wins even where the role agrees")
    }

    /// The administrator's tier offers the abandon of an unfinished treatment
    /// (#326). The server's `canAdmin` decides. A tier written before the
    /// field, by an older build remembering its farm, still reads, and
    /// offers it: not told is not "no", as for the write.
    func testTheServersTierDecidesWhoIsOfferedTheAbandon() throws {
        let tier = #"{"canRead":true,"canWrite":true,"canAdmin":%@,"canAudit":false,"canExport":false}"#
        let editor = try meAnswering(role: "EDITOR", permissions: tier.replacingOccurrences(of: "%@", with: "false"))
        XCTAssertFalse(editor.mayAdmin, "an editor the server says may not administer")
        let admin = try meAnswering(role: "ADMIN", permissions: tier.replacingOccurrences(of: "%@", with: "true"))
        XCTAssertTrue(admin.mayAdmin)

        let older = try JSONDecoder().decode(CurrentUser.Permissions.self, from: Data(#"{"canWrite":true}"#.utf8))
        XCTAssertNil(older.canAdmin, "a remembered tier without the field")
        XCTAssertTrue(editor.inFarm(role: "EDITOR", permissions: older).mayAdmin, "not told offers it")
        XCTAssertTrue(try meAnswering(role: "READER", permissions: nil).mayAdmin, "no tier at all offers it")
    }

    /// The export right offers the ДНЕВНИК as a PDF and the СЕУ and GPS packs
    /// (agri-saas #3877): the server's `canExport`, and not told offers it.
    func testTheServersTierDecidesWhoIsOfferedAnExport() throws {
        let tier = #"{"canRead":true,"canWrite":false,"canAdmin":false,"canAudit":false,"canExport":%@}"#
        let reader = try meAnswering(role: "READER", permissions: tier.replacingOccurrences(of: "%@", with: "false"))
        XCTAssertFalse(reader.mayExport, "a reader the server refuses every export")
        let auditor = try meAnswering(role: "AUDITOR", permissions: tier.replacingOccurrences(of: "%@", with: "true"))
        XCTAssertTrue(auditor.mayExport, "an auditor may export without writing")

        let older = try JSONDecoder().decode(CurrentUser.Permissions.self, from: Data(#"{"canWrite":false}"#.utf8))
        XCTAssertNil(older.canExport, "a remembered tier without the field")
        XCTAssertTrue(reader.inFarm(role: "READER", permissions: older).mayExport, "not told offers it")
        XCTAssertTrue(try meAnswering(role: "READER", permissions: nil).mayExport, "no tier at all offers it")

        // The open farm's own right, not the oldest membership's.
        XCTAssertFalse(auditor.inFarm(role: "READER", permissions: .init(canWrite: false, canExport: false)).mayExport)
    }

    // MARK: - The farm list's tier (agri-saas #1787)

    private func farms(_ rows: String) async throws -> [FarmsAPI.Membership] {
        try await FarmsAPI.decodeFarms(from: Data(#"{"farms":[\#(rows)]}"#.utf8))
    }

    /// Each row carries its own farm's tier, read leniently: one that will
    /// not decode costs the tier, never the row — while a row without its
    /// role still fails the list, as before.
    func testEachFarmCarriesItsOwnTier() async throws {
        let rows = try await farms(
            #"{"slug":"a","name":"А","role":"OWNER","permissions":{"canRead":true,"canWrite":true,"canAdmin":true,"canAudit":true,"canExport":true}},"#
            + #"{"slug":"b","name":"Б","role":"READER","permissions":{"canRead":true,"canWrite":false,"canAdmin":false,"canAudit":false,"canExport":false}},"#
            + #"{"slug":"c","name":"В","role":"EDITOR","permissions":"tier"},"#
            + #"{"slug":"d","name":"Г","role":"EDITOR"}"#)
        XCTAssertEqual(rows.map(\.permissions),
                       [.init(canWrite: true, canAdmin: true, canExport: true),
                        .init(canWrite: false, canAdmin: false, canExport: false), nil, nil])
        XCTAssertEqual(Farm(rows[1]).permissions, .init(canWrite: false, canAdmin: false, canExport: false),
                       "the farm keeps its row's tier")

        do {
            _ = try await farms(#"{"slug":"x","name":"Х","permissions":{"canWrite":true}}"#)
            XCTFail("a row without its role was read")
        } catch {}
    }

    /// Remembered with the farm, so an offline launch offers this farm's
    /// writes; a farm remembered before the tier reads as untold.
    func testARememberedFarmKeepsItsTier() throws {
        let farm = Farm(slug: "b", name: "Б", role: "READER", permissions: .init(canWrite: false))
        let back = try JSONDecoder().decode(Farm.self, from: JSONEncoder().encode(farm))
        XCTAssertEqual(back.permissions, .init(canWrite: false))
        let before = try JSONDecoder().decode(Farm.self, from: Data(#"{"slug":"b","name":"Б","role":"READER"}"#.utf8))
        XCTAssertNil(before.permissions)
    }
}
