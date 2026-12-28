import UIKit
import XCTest
@testable import Agrent

/// agri-saas#1191 P0.9 — the plan's test, verbatim: account B signing in on
/// the same phone after A signs out sees NOTHING of account A.
///
/// ── What runs for real, and what is a seam ──
///
/// The singletons are the REAL `shared` instances, reset by the real
/// `SessionReset.resetUserState()`. Three things are seams, because this
/// suite runs inside the app on whatever simulator it is pointed at — which
/// may be the owner's signed-in one — and must leave it as it found it:
///
///   · the Keychain: `clearTokens` is a no-op and the identity is a
///     `SessionIdentity` over a variable, not over `TokenStore`;
///   · the response cache: a `ResponseCache` in a directory of its own;
///   · the outbox: an `OutboxStore` over its own `PendingOperations`
///     directory, whose sender records instead of POSTing.
///
/// Where nothing can be observed at runtime — the order of lines in
/// `signOut`, a guard on a request in flight — the checks read the source,
/// each with a positive control so a moved file fails rather than passes.
@MainActor
final class SignOutHygieneTests: XCTestCase {

    // MARK: - fixtures

    private let userA = "user-a-0001"
    private let userB = "user-b-0002"

    /// A `SessionIdentity` whose "Keychain" is this variable.
    private final class FakeKeychain { var owner: String? }

    private func makeIdentity(_ keychain: FakeKeychain) -> SessionIdentity {
        SessionIdentity(load: { keychain.owner }, save: { keychain.owner = $0 })
    }

    private func makeCache() -> ResponseCache {
        ResponseCache(directoryName: "SignOutHygiene-\(UUID().uuidString)")
    }

    /// Records what the drain sends; never touches the network.
    private final class Sent { var ids: [String] = [] }

    private func makeOutbox(identity: SessionIdentity, sent: Sent)
        -> (OutboxStore, PendingOperations) {
        let queue = PendingOperations(directoryName: "SignOutHygiene-\(UUID().uuidString)")
        let store = OutboxStore(
            queue: queue,
            currentOwner: { identity.userID },
            identify: {},
            send: { sent.ids.append($0.id) }
        )
        return (store, queue)
    }

    /// Strictly increasing `createdAt`, so "oldest first" is the order the
    /// test made them in rather than whatever two equal dates sort to.
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)

    private func operation(owner: String?, summary: String) -> PendingOperation {
        clock.addTimeInterval(1)
        return PendingOperation(
            id: UUID().uuidString, locationID: "loc", ownerUserID: owner,
            parcelSummary: summary,
            payload: Data(#"{"operationType":"SPRAY"}"#.utf8),
            createdAt: clock, attempts: 0, lastAttemptAt: nil, lastError: nil)
    }

    private func thread(_ id: String) -> ExchangeThreadSummary {
        ExchangeThreadSummary(id: id, listingId: "l", commodity: "wheat", listingRegionName: nil,
                              listingQuantityTonnes: nil, sellerDisplayName: nil, role: .seller,
                              lastMessageAt: Date(timeIntervalSince1970: 0), closed: false,
                              hasUnread: true)
    }

    private let tooMany = APIClient.APIError.http(
        status: 429, code: "RATE_LIMITED", message: nil, retryAfterSeconds: 60)

    /// The device's real dashboard arrangement, put back after the test that
    /// has to exercise the real `DashboardPreferences.shared`.
    private let dashboardKeys = ["dashboard.blocks", "dashboard.priceCommodity"]
    private var savedDashboard: [String: Any] = [:]

    override func setUp() async throws {
        for key in dashboardKeys {
            if let value = UserDefaults.standard.object(forKey: key) { savedDashboard[key] = value }
        }
    }

    override func tearDown() async throws {
        for key in dashboardKeys {
            if let value = savedDashboard[key] {
                UserDefaults.standard.set(value, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        // Leave the singletons as a fresh launch would have them.
        SessionReset.resetUserState()
    }

    // MARK: - the plan's test

    func testAccountBOnTheSamePhoneSeesNothingOfAccountA() async throws {
        let keychain = FakeKeychain()
        let identity = makeIdentity(keychain)
        let cache = makeCache()
        let sent = Sent()
        let (outbox, queue) = makeOutbox(identity: identity, sent: sent)
        let paths = [MeAPI.path, "/api/t/agrent/journal?limit=50", "/api/t/agrent/admin/members"]

        // ── A is signed in, and leaves a trace in every store ──
        identity.adopt(userA)
        // On the farm the paths above name: a cache entry needs a farm (#192).
        ActiveFarm.shared.set(Farm(slug: Config.pinnedFarmSlug, name: nil))
        let scopeA = try XCTUnwrap(CacheScope.current(for: paths[1], identity: identity))
        for path in paths {
            await cache.write(ResponseCache.key(scope: scopeA, pathAndQuery: path), Data("A's \(path)".utf8))
        }
        let sprayA = operation(owner: userA, summary: "A · Пръскане")
        let fertA = operation(owner: userA, summary: "A · Торене")
        await outbox.enqueue(sprayA)
        await outbox.enqueue(fertA)
        // The live save fails offline; this one is retried, not refused.
        CurrentUserStore.shared.adoptForTesting(
            CurrentUser(id: userA, name: "А", email: "a@example.invalid", role: "MECHANISATOR",
                        bottomTabOrder: ["/tasks"]))
        BottomTabsStore.shared.adopt(["/tasks", "/locations"], isOperator: true)
        ExchangeUnreadStore.shared.apply([thread("t1"), thread("t2")],
                                         asOf: SessionEpoch.current, farm: FarmPath.openSlug)
        RateLimitPause.messages.absorb(tooMany)
        OutboxStore.shared.pause.absorb(tooMany)
        DashboardPreferences.shared.select(.sunflower)
        if !DashboardPreferences.shared.isOn(.tasks) { DashboardPreferences.shared.toggle(.tasks) }
        FeatureFlags.shared.adopt(["social.dm": true])   // A's cohort, not B's

        // Positive controls: A really is visible everywhere before Изход, so
        // the emptiness below is the reset's doing and not the fixture's.
        XCTAssertEqual(outbox.pending.map(\.id), [sprayA.id, fertA.id])
        XCTAssertNotNil(CurrentUserStore.shared.user)
        XCTAssertEqual(BottomTabsStore.shared.storedForTesting, ["/tasks", "/locations"])
        XCTAssertEqual(ExchangeUnreadStore.shared.count, 2)
        XCTAssertTrue(RateLimitPause.messages.isPaused)
        XCTAssertTrue(OutboxStore.shared.pause.isPaused)
        XCTAssertEqual(DashboardPreferences.shared.priceCommodity, .sunflower)
        XCTAssertTrue(FeatureFlags.shared.isOn("social.dm"))
        for path in paths {
            let hit = await cache.read(ResponseCache.key(scope: scopeA, pathAndQuery: path))
            XCTAssertNotNil(hit, "positive control: A's \(path) is cached")
        }

        // ── A signs out ──
        let epochBefore = SessionEpoch.current
        await SessionReset.endSession(clearTokens: {}, identity: identity, cache: cache).value
        // The test outbox stands in for `OutboxStore.shared`, which
        // `resetUserState` reset; give it the same treatment.
        outbox.reset()

        XCTAssertNotEqual(SessionEpoch.current, epochBefore, "in-flight work from A is not invalidated")
        XCTAssertNil(identity.userID)
        XCTAssertNil(keychain.owner, "the identity outlived the session on disk")
        XCTAssertNil(CacheScope.current(for: paths[1], identity: identity), "a cache scope with nobody signed in")
        XCTAssertNil(CacheScope.current(for: MeAPI.path, identity: identity), "a person scope with nobody signed in")
        XCTAssertNil(CurrentUserStore.shared.user)
        XCTAssertNil(BottomTabsStore.shared.storedForTesting, "A's bar order survived")
        XCTAssertFalse(BottomTabsStore.shared.isOperator, "A's role survived")
        XCTAssertEqual(ExchangeUnreadStore.shared.count, 0, "A's unread badge survived")
        XCTAssertFalse(RateLimitPause.messages.isPaused, "A's farm's message pause survived")
        XCTAssertFalse(OutboxStore.shared.pause.isPaused)
        XCTAssertTrue(OutboxStore.shared.pending.isEmpty)
        XCTAssertEqual(DashboardPreferences.shared.blocks, DashboardBlock.defaultOrder)
        XCTAssertEqual(DashboardPreferences.shared.priceCommodity, .wheat)
        XCTAssertFalse(FeatureFlags.shared.isOn("social.dm"), "A's feature flags survived")
        XCTAssertTrue(FeatureFlags.shared.resolved.isEmpty)
        for key in dashboardKeys {
            XCTAssertNil(UserDefaults.standard.object(forKey: key), "\(key) survived")
        }
        XCTAssertTrue(outbox.pending.isEmpty)
        for path in paths {
            let hit = await cache.read(ResponseCache.key(scope: scopeA, pathAndQuery: path))
            XCTAssertNil(hit, "A's \(path) survived the purge")
        }
        // PARKED, NOT DROPPED: A's work is still on disk, still A's.
        let parked = await queue.all()
        XCTAssertEqual(parked.map(\.id), [sprayA.id, fertA.id])
        XCTAssertEqual(Set(parked.compactMap(\.ownerUserID)), [userA])

        // ── B signs in ──
        identity.adopt(userB)
        // The SAME farm as A: the key has to tell them apart by person alone.
        ActiveFarm.shared.set(Farm(slug: Config.pinnedFarmSlug, name: nil))
        let scopeB = try XCTUnwrap(CacheScope.current(for: paths[1], identity: identity))
        // Even a purge that FAILED cannot serve A to B: put A's bytes back,
        // as a crash mid-sign-out would have left them, and look as B.
        for path in paths {
            await cache.write(ResponseCache.key(scope: scopeA, pathAndQuery: path), Data("A".utf8))
            let asB = await cache.read(ResponseCache.key(scope: scopeB, pathAndQuery: path))
            XCTAssertNil(asB, "B was served A's cached \(path)")
        }

        await outbox.refresh()
        XCTAssertTrue(outbox.pending.isEmpty, "B's banner shows A's queued work")
        await outbox.flush()
        XCTAssertTrue(sent.ids.isEmpty, "A's queued work was sent under B's session")

        let sprayB = operation(owner: userB, summary: "B · Пръскане")
        await outbox.enqueue(sprayB)
        XCTAssertEqual(outbox.pending.map(\.id), [sprayB.id], "B sees exactly B's own work")
        await outbox.flush()
        XCTAssertEqual(sent.ids, [sprayB.id], "B's own work did not go, or A's went with it")
        let onDisk = await queue.all()
        XCTAssertEqual(onDisk.map(\.id), [sprayA.id, fertA.id], "A's parked work was destroyed")

        // ── A signs back in: the parked work resumes ──
        await SessionReset.endSession(clearTokens: {}, identity: identity, cache: cache).value
        outbox.reset()
        identity.adopt(userA)
        await outbox.refresh()
        XCTAssertEqual(outbox.pending.map(\.id), [sprayA.id, fertA.id], "A's work did not come back")
        await outbox.flush()
        XCTAssertEqual(sent.ids, [sprayB.id, sprayA.id, fertA.id], "A's work did not resume, in order")
        let drained = await queue.all()
        XCTAssertTrue(drained.isEmpty)

        await cache.removeAll()
    }

    // MARK: - files on disk

    /// A СЕУ or GPS pack is the farm's parcel outlines: gone with the session,
    /// and with the sheet that made it.
    func testAnExportDoesNotOutliveTheSession() throws {
        let url = try ExportsAPI.keep(Data("PK\u{3}\u{4}rest".utf8), named: "agrent-seu.zip")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "positive control: the pack was kept")
        SessionReset.resetUserState()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "the pack survived sign-out")

        let presenters = appSources().map { Self.code($0.text) }.reduce(0) {
            $0 + $1.components(separatedBy: "onDismiss: ExportsAPI.removeKept").count - 1
        }
        XCTAssertEqual(presenters, 3, "every presenter of an export sheet removes the pack when it closes")
        XCTAssertTrue(Self.code(read("Agrent/API/ExportsAPI.swift")).contains("[.atomic, .completeFileProtection]"))
    }

    /// A recording the composer never discarded goes with the session.
    func testAnUnsentRecordingDoesNotOutliveTheSession() throws {
        let folder = VoiceNoteRecorder.directory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let left = folder.appendingPathComponent("glasovo-test.m4a")
        try Data([0]).write(to: left)
        XCTAssertTrue(FileManager.default.fileExists(atPath: left.path), "positive control")
        SessionReset.resetUserState()
        XCTAssertFalse(FileManager.default.fileExists(atPath: left.path), "the recording survived sign-out")
        // And that folder is where the recorder writes.
        XCTAssertTrue(Self.code(read("Agrent/Channels/VoiceNote.swift"))
            .contains("private let url = VoiceNoteRecorder.directory"))
    }

    /// The in-app web view's store goes whole, not one host's part of it.
    func testTheWebViewIsClearedWhateverTheHost() {
        let web = Self.code(read("Agrent/Epord/EpordWebView.swift"))
        XCTAssertTrue(web.contains("modifiedSince: .distantPast"))
        XCTAssertFalse(web.contains("displayName"), "sign-out clears only some hosts")
        XCTAssertTrue(Self.code(read("Agrent/Auth/SessionReset.swift")).contains("EpordWebView.forget()"))
        // The only web view that keeps anything, as the clearing assumes. The
        // farm's own pages (#910) have a store in memory that goes with them.
        let others = appSources().map { Self.code($0.text) }.filter { $0.contains("WKWebView(") && $0 != web }
        XCTAssertEqual(others.count, 1)
        XCTAssertTrue(others.allSatisfy { $0.contains("websiteDataStore = .nonPersistent()") })
    }

    // MARK: - the outbox's ownership rule

    /// Pure, and the whole rule. Unknown fails CLOSED — the web's
    /// `flushOutbox` sent everything when the owner was null (#1005).
    func testOwnershipFailsClosed() {
        let a = operation(owner: userA, summary: "a")
        let legacy = operation(owner: nil, summary: "legacy")
        XCTAssertTrue(OutboxStore.belongs(a, to: userA))
        XCTAssertFalse(OutboxStore.belongs(a, to: userB), "B may send A's work")
        XCTAssertFalse(OutboxStore.belongs(a, to: nil), "nobody-known may send A's work")
        XCTAssertTrue(OutboxStore.belongs(legacy, to: userB), "an unowned row is the signed-in user's")
        XCTAssertFalse(OutboxStore.belongs(legacy, to: nil))
    }

    /// With no identity known, nothing is shown and nothing is sent.
    func testNothingIsShownOrSentWhileNobodyIsKnown() async {
        let identity = makeIdentity(FakeKeychain())
        let sent = Sent()
        let (outbox, queue) = makeOutbox(identity: identity, sent: sent)
        await queue.enqueue(operation(owner: userA, summary: "a"))
        await queue.enqueue(operation(owner: nil, summary: "legacy"))
        await outbox.flush()
        XCTAssertTrue(outbox.pending.isEmpty)
        XCTAssertTrue(sent.ids.isEmpty)
        let all = await queue.all()
        XCTAssertEqual(all.count, 2, "fail-closed must not mean drop")
        XCTAssertNil(all.first { $0.parcelSummary == "legacy" }?.ownerUserID,
                     "an unowned row was claimed by nobody")
    }

    /// A row written before `ownerUserID` existed still DECODES — a
    /// non-optional field would throw `keyNotFound` and `all()`'s `try?`
    /// would hide every one — and is CLAIMED by the next signed-in user, so
    /// it cannot wander to a third account later.
    func testARowFromBeforeOwnershipDecodesAndIsClaimedOnce() async throws {
        let legacy = operation(owner: nil, summary: "legacy")
        var json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as? [String: Any])
        json.removeValue(forKey: "ownerUserID")
        XCTAssertNil(json["ownerUserID"], "positive control: this is an old row's shape")
        let decoded = try JSONDecoder().decode(
            PendingOperation.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(decoded.ownerUserID)

        let keychain = FakeKeychain()
        let identity = makeIdentity(keychain)
        let sent = Sent()
        let (outbox, queue) = makeOutbox(identity: identity, sent: sent)
        await queue.enqueue(decoded)

        identity.adopt(userB)
        await outbox.refresh()
        XCTAssertEqual(outbox.pending.map(\.id), [legacy.id])
        let claimed = await queue.all()
        XCTAssertEqual(claimed.first?.ownerUserID, userB, "the next signed-in user did not claim it")

        // Now it is B's, and A does not get it.
        identity.adopt(userA)
        await outbox.refresh()
        XCTAssertTrue(outbox.pending.isEmpty, "a claimed row moved on to another account")
    }

    /// A sign-out DURING a drain stops the drain at the next item, rather
    /// than sending the rest of A's list under whoever signs in next.
    func testASignOutMidDrainStopsTheDrain() async {
        let keychain = FakeKeychain()
        let identity = makeIdentity(keychain)
        identity.adopt(userA)
        let queue = PendingOperations(directoryName: "SignOutHygiene-\(UUID().uuidString)")
        var sentIDs: [String] = []
        let outbox = OutboxStore(
            queue: queue,
            currentOwner: { identity.userID },
            identify: {},
            send: { item in
                sentIDs.append(item.id)
                // Изход, and B signs in, while the first send is in flight.
                identity.clear()
                identity.adopt("user-b-0002")
            }
        )
        let first = operation(owner: userA, summary: "1")
        let second = operation(owner: userA, summary: "2")
        await queue.enqueue(first)
        await queue.enqueue(second)
        await outbox.flush()
        XCTAssertEqual(sentIDs, [first.id], "the drain kept sending A's work after B signed in")
        let left = await queue.all()
        XCTAssertEqual(left.map(\.id), [second.id], "A's unsent work was dropped")
        XCTAssertTrue(outbox.pending.isEmpty, "B's banner shows A's work after the drain")
    }

    // MARK: - work in flight across Изход

    /// A page fetched under A that lands after Изход is dropped.
    func testAnUnreadPageFromTheOldSessionIsDropped() {
        let saved = ActiveFarm.shared.farm
        defer { ActiveFarm.shared.set(saved) }
        ActiveFarm.shared.set(Farm(slug: "ferma-1", name: nil))
        let store = ExchangeUnreadStore()
        let stale = SessionEpoch.current
        store.apply([thread("x")], asOf: stale, farm: "ferma-1")
        XCTAssertEqual(store.count, 1, "positive control: a current page applies")
        store.reset()
        SessionEpoch.advance()
        store.apply([thread("x"), thread("y")], asOf: stale, farm: "ferma-1")
        XCTAssertEqual(store.count, 0, "A's inbox page landed in B's badge")
    }

    /// A refresh that ANSWERS after Изход must neither write A's new pair back
    /// into the emptied Keychain nor, if refused, clear the next user's.
    func testARefreshThatLandsAfterTheSessionChangedCommitsNothing() {
        let a = Tokens(accessToken: "a", refreshToken: "ra", expiresAt: .distantFuture)
        let b = Tokens(accessToken: "b", refreshToken: "rb", expiresAt: .distantFuture)
        XCTAssertTrue(APIClient.mayCommitRefresh(seen: a, stored: a), "positive control")
        XCTAssertFalse(APIClient.mayCommitRefresh(seen: a, stored: nil),
                       "a refresh after Изход resurrects A's session")
        XCTAssertFalse(APIClient.mayCommitRefresh(seen: a, stored: b),
                       "A's refused refresh clears B's tokens")

        // EVERY late write of the pair compares and writes under ONE lock
        // (#289): the refresh's commit, the terms mark, the suspension's three
        // and a refused refresh's clear. A bare `save` or `clear` here would
        // check the session and write in two steps, and an Изход between them
        // would be undone.
        let api = read("Agrent/API/APIClient.swift")
        XCTAssertEqual(api.components(separatedBy: "TokenStore.save(").count - 1, 0,
                       "a write of the pair outside the compare-and-swap")
        XCTAssertEqual(api.components(separatedBy: "TokenStore.clear()").count - 1, 0,
                       "a clear of the pair outside the compare-and-swap")
        XCTAssertEqual(api.components(separatedBy: "TokenStore.update(ifRefreshToken: seen.refreshToken").count - 1, 7,
                       "positive control: the refresh, the terms mark, the access mark (agri-saas #3463), "
                     + "the age mark (agri-saas OD33) and the suspension's three")
        XCTAssertEqual(api.components(separatedBy: "TokenStore.clear(ifRefreshToken: seen.refreshToken)").count - 1, 1,
                       "a refused refresh clears whichever session is stored now")
        // The current session's by construction: the terms just accepted and
        // the farm just gained (#297), each marking the token it holds.
        // And a key just spent (agri-saas #3463), and an age just declared
        // (agri-saas OD33), the same way. And the key screen's re-check (#898):
        // the access mark off once the server no longer holds the account.
        // `AuthClient.recheckAccess` checks the session right before; were it
        // to land on the next session all the same, the server's next 403 puts
        // the mark back.
        XCTAssertEqual(api.components(separatedBy: "TokenStore.updateCurrent").count - 1, 5,
                       "positive control: the five writes that are the current session's by construction")

        // And the lock is the one Изход and a sign-in take.
        let store = read("Agrent/Auth/TokenStore.swift")
        XCTAssertNotNil(store.range(of: #"static func save\(_ tokens: Tokens\) \{\s*lock\.withLock"#,
                                    options: .regularExpression), "a sign-in's save skips the lock")
        XCTAssertNotNil(store.range(of: #"static func clear\(\) \{\s*lock\.withLock"#,
                                    options: .regularExpression), "Изход's clear skips the lock")

        // The decision itself, pure: only the session that asked is written.
        XCTAssertNil(TokenStore.swapped(nil, expected: "ra") { $0.termsPending = true },
                     "a late answer after Изход resurrected the pair")
        XCTAssertNil(TokenStore.swapped(b, expected: "ra") { $0.termsPending = true },
                     "A's late answer wrote B's pair")
        let written = TokenStore.swapped(a, expected: "ra") { $0.termsPending = true }
        XCTAssertEqual(written?.after.termsPending, true, "positive control")
        XCTAssertNil(written?.before.termsPending)
    }

    /// `/me` and a bar save that answer after Изход write nothing. No runtime
    /// hook short of a network, so the guards are read.
    func testInFlightIdentityAndBarSaveAreEpochGuarded() {
        let me = read("Agrent/API/CurrentUser.swift")
        guard let capture = me.range(of: "let epoch = SessionEpoch.current"),
              let guardLine = me.range(of: "guard SessionEpoch.isCurrent(epoch) else { return nil }"),
              let assign = me.range(of: "answered = resolved") else {
            return XCTFail("positive control: CurrentUserStore.load captures and checks the epoch")
        }
        XCTAssertLessThan(capture.lowerBound, guardLine.lowerBound)
        XCTAssertLessThan(guardLine.lowerBound, assign.lowerBound,
                          "a /me resolved after Изход is written before the check")
        // `identity` is `SessionIdentity.shared` in the app (an init default);
        // the refresh path's epoch guard is driven at runtime in
        // `CurrentUserRefreshTests`.
        XCTAssertTrue(me.contains("identity.adopt(resolved.id)"),
                      "the identity is not adopted from /me")

        let tabs = read("Agrent/Tabs/BottomTabsStore.swift")
        guard let check = tabs.range(of: "guard SessionEpoch.isCurrent(epoch) else { return false }"),
              let rollback = tabs.range(of: "stored = previous") else {
            return XCTFail("positive control: the save's rollback is guarded")
        }
        XCTAssertLessThan(check.lowerBound, rollback.lowerBound,
                          "a failed save after Изход restores A's bar for B")

        let inbox = read("Agrent/Exchange/MessagingStores.swift")
        XCTAssertFalse(inbox.contains("ExchangeUnreadStore.shared.apply(page.threads)\n"),
                       "the inbox applies its page without an epoch")
    }

    // MARK: - the response cache

    /// No identity, no cache — and a response that lands after the session
    /// changed is not written.
    func testTheCacheIsOffWithoutAnIdentityAndChecksBeforeWriting() {
        let saved = ActiveFarm.shared.farm
        defer { ActiveFarm.shared.set(saved) }
        ActiveFarm.shared.set(Farm(slug: "ferma-1", name: nil))
        XCTAssertNil(CacheScope.current(for: MeAPI.path, identity: makeIdentity(FakeKeychain())))
        let keychain = FakeKeychain()
        keychain.owner = userA
        XCTAssertEqual(CacheScope.current(for: MeAPI.path, identity: makeIdentity(keychain))?.userID, userA,
                       "positive control: a stored owner is loaded")

        let source = read("Agrent/Core/CachedResource.swift")
        XCTAssertTrue(source.contains("guard let scope = CacheScope.current(for: pathAndQuery) else {"),
                      "the cache-first path reads with no identity")
        guard let check = source.range(of: "if let key, CacheScope.current(for: pathAndQuery) == scope {"),
              let write = source.range(of: "await ResponseCache.shared.write(key, data, etag: etag, scope: scope)") else {
            return XCTFail("positive control: the write is guarded by the scope it was read under")
        }
        XCTAssertLessThan(check.lowerBound, write.lowerBound)
        XCTAssertFalse(source.contains("key(tenant:"), "a cache key without a user is back")
    }

    // MARK: - the identity

    func testTheIdentityPersistsAndClearsWithTheTokens() {
        let keychain = FakeKeychain()
        let identity = makeIdentity(keychain)
        XCTAssertNil(identity.userID)
        identity.adopt(userA)
        XCTAssertEqual(keychain.owner, userA)
        XCTAssertEqual(makeIdentity(keychain).userID, userA, "a relaunch forgets who is signed in")
        identity.adopt(userB)
        XCTAssertEqual(keychain.owner, userB, "the server's answer did not replace a stale owner")
        identity.clear()
        XCTAssertNil(keychain.owner)

        let tokens = read("Agrent/Auth/TokenStore.swift")
        guard let clear = tokens.range(of: "static func clear() {") else {
            return XCTFail("positive control: TokenStore.clear exists")
        }
        let body = tokens[clear.upperBound...].prefix(400)
        XCTAssertTrue(body.contains("SessionIdentity.shared.clear()"),
                      "tokens can be cleared and leave their owner behind")
    }

    /// Nothing of a session moves to another phone in a backup: every item is
    /// stored for this device only. From the source, because the Keychain a
    /// test would write to may be a signed-in simulator's.
    func testTheSessionStaysOnThisDevice() {
        let written = Self.code(read("Agrent/Auth/TokenStore.swift"))
            .components(separatedBy: "\n")
            .filter { $0.contains("[kSecAttrAccessible as String] =") }
        XCTAssertEqual(written.count, 2, "positive control: the pair and its owner")
        for line in written {
            XCTAssertTrue(line.hasSuffix("kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly"), line)
        }
        // And the key of the messages with no signal (#145).
        let vault = Self.code(read("Agrent/DirectMessages/MessageVault.swift"))
        XCTAssertTrue(vault.contains(
            "[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly"))
        // The two files that write to the Keychain.
        let writers = appSources().filter { Self.code($0.text).contains("SecItemAdd(") }
        XCTAssertEqual(Set(writers.map { ($0.path as NSString).lastPathComponent }),
                       ["TokenStore.swift", "MessageVault.swift"])
    }

    // MARK: - sign-out and sign-in, as written

    /// Local first, whole, and with no network in front of it; the revoke
    /// (agri-saas#1206) runs after it, detached, once; the web's cookie
    /// logout is nowhere.
    func testSignOutIsLocalFirstAndTheRevokeIsASeam() throws {
        let auth = read("Agrent/Auth/AuthClient.swift")
        guard let start = auth.range(of: "func signOut() {"),
              let end = auth.range(of: "// MARK: - internals") else {
            return XCTFail("positive control: signOut is where this expects it")
        }
        let signOut = String(auth[start.upperBound..<end.lowerBound])
        // The real path is the one after the seam's `#endif`.
        let real = try XCTUnwrap(signOut.components(separatedBy: "#endif").last)
        guard let local = real.range(of: "SessionReset.endSession()"),
              let revoke = real.range(of: "SessionRevocation.revokeThisDevice("),
              let flip = real.range(of: "state = .signedOut") else {
            return XCTFail("signOut no longer resets, revokes and flips, in that shape")
        }
        XCTAssertLessThan(local.lowerBound, revoke.lowerBound, "the revoke runs before the local clear")
        XCTAssertLessThan(revoke.lowerBound, flip.lowerBound)
        XCTAssertFalse(real.contains("await "), "sign-out waits on something")

        // Nothing in the app CALLS the web's cookie logout. Comments may name
        // it — two do, to say why not — so they are stripped first, and the
        // positive control is that the stripped-out mention exists.
        XCTAssertTrue(auth.contains("/api/auth/logout"), "positive control: the reason is written down")
        XCTAssertFalse(appSources().contains { Self.code($0.text).contains("/api/auth/logout") },
                       "/api/auth/logout clears a web cookie and revokes nothing native")

        // The refresh token is captured BEFORE the clear deletes it. After,
        // the Keychain read returns nil and the revoke silently sends nothing.
        guard let capture = real.range(of: "let refreshToken = TokenStore.load()?.refreshToken") else {
            return XCTFail("positive control: signOut reads the refresh token where this expects it")
        }
        XCTAssertLessThan(capture.lowerBound, local.lowerBound,
                          "the refresh token is read after the local clear has deleted it")

        // The revoke itself: one detached attempt, nothing awaited in front of
        // the caller, no retry, no bearer.
        let reset = read("Agrent/Auth/SessionReset.swift")
        guard let seam = reset.range(of: "static func revokeThisDevice("),
              let seamEnd = reset[seam.upperBound...].range(of: "\n    }\n") else {
            return XCTFail("positive control: the revoke exists where this expects it")
        }
        let seamBody = Self.code(String(reset[seam.upperBound..<seamEnd.lowerBound]))
        XCTAssertTrue(seamBody.contains("Task.detached"), "the revoke is no longer detached")
        guard let detached = seamBody.range(of: "Task.detached") else { return }
        XCTAssertFalse(seamBody[..<detached.lowerBound].contains("await"),
                       "the revoke awaits before detaching, so sign-out would wait on it")
        for loop in ["while ", "for ", "repeat ", "retry", "Task.sleep"] {
            XCTAssertFalse(seamBody.contains(loop), "the revoke grew a retry (`\(loop)`): it is one attempt")
        }
        XCTAssertFalse(Self.code(reset).contains("Authorization"),
                       "the revoke route is NO_AUTH; the refresh token in the body is the credential")
    }

    /// The revoke returns before its request has done anything — with a
    /// sender that never answers, the call still comes straight back, so the
    /// sign-out after it is not held up. Runtime, not source.
    func testTheRevokeDoesNotBlockItsCaller() async {
        let started = expectation(description: "the request was handed to the sender")
        let task = SessionRevocation.revokeThisDevice(refreshToken: "rt-A") { req in
            XCTAssertEqual(req.url?.path, "/api/auth/native/revoke")
            started.fulfill()
            try await Task.sleep(for: .seconds(3600))   // never answers
            return 200
        }
        // Reaching this line at all is the assertion: the call did not wait.
        XCTAssertNotNil(task, "a present token sends a request")
        // A limit for a hang, not a measurement: the send runs at `.utility`,
        // and a busy CI machine took more than 5 s to start it.
        await fulfillment(of: [started], timeout: 60)
        task?.cancel()

        // Nothing to present → no request, and nothing to wait on either.
        XCTAssertNil(SessionRevocation.revokeThisDevice(refreshToken: nil) { _ in
            XCTFail("sent with no token"); return 0
        })
        XCTAssertNil(SessionRevocation.revokeThisDevice(refreshToken: "") { _ in
            XCTFail("sent an empty token, which the route answers 400"); return 0
        })
    }

    /// An offline revoke is one failure, logged and dropped — not a throw out
    /// of sign-out, and not a second attempt.
    func testAFailedRevokeIsOneAttempt() async {
        final class Count: @unchecked Sendable { var n = 0 }
        let count = Count()
        let task = SessionRevocation.revokeThisDevice(refreshToken: "rt-A") { _ in
            count.n += 1
            throw URLError(.notConnectedToInternet)
        }
        await task?.value
        XCTAssertEqual(count.n, 1)
    }

    /// A sign-in starts from nothing, before the new pair is saved.
    func testSignInStartsFromNothing() {
        let auth = read("Agrent/Auth/AuthClient.swift")
        guard let fresh = auth.range(of: "SessionReset.beginFreshSession()"),
              let save = auth.range(of: "TokenStore.save(Tokens(") else {
            return XCTFail("positive control: the exchange resets, then saves")
        }
        XCTAssertLessThan(fresh.lowerBound, save.lowerBound,
                          "the reset runs after the new tokens are saved and would clear them")
    }

    /// Every queued operation is stamped with who recorded it.
    func testAKeptEntryIsStampedWithItsOwner() {
        XCTAssertTrue(read("Agrent/API/TreatmentAPI.swift")
            .contains("ownerUserID: owner"), "a queued entry has no owner")
    }

    // MARK: - the singleton guard

    /// Singletons a sign-out deliberately does NOT reset, each with where it
    /// is handled instead. Everything else found must be called in
    /// `SessionReset.resetUserState()`.
    private static let notReset: [String: String] = [
        "APIClient.shared": "no user data; its in-flight refresh is guarded by mayCommitRefresh and joined only by its own session",
        "SeedBurst.shared": "no user data; an animation in flight and the last crop and charge drawn",
        "OrthoTileCache.shared": "МЗХ's public orthophoto tiles, keyed by z/x/y, the same for every farm",
        "ResponseCache.shared": "purged by endSession and keyed on CacheScope",
        "PendingOperations.shared": "parked by owner, never cleared",
        "AppSwitcherCover.shared": "a blank window while the app is in the background; no user data",
        "SessionIdentity.shared": "cleared by endSession and TokenStore.clear",
        "ActiveFarm.shared": "a mirror only FarmStore writes, and FarmStore.reset() clears it",
        "JournalChanges.shared": "a counter that cues the journal to read again; holds no user data",
        "StockChanges.shared": "a counter that cues «Склад» to read again; holds no user data",
        "CostChanges.shared": "a counter that cues the calculator to read again; holds no user data",
        "DeviceLocation.shared": "the phone's own position, in memory while a map or «Дом» is open and forgotten when it closes; never stored, and sent only rounded to about 5 km for «Дом»'s weather (#492, #671)",
        "OpenMeteoCache.shared": "the same public weather grid over Bulgaria for every farm and person, in memory for 30 minutes; no user data",
        "ScrollChrome.shared": "whether the corner buttons are tucked away while a page scrolls down; no user data, and reset on every screen",
    ]

    /// A type's instance of ITSELF held in a static — `static let messages =
    /// RateLimitPause()` inside `RateLimitPause` — plus anything spelled
    /// `static … shared`, however it is built.
    ///
    /// Keyed on "the type stores itself" rather than on any `= Something()`,
    /// because `Trace`'s `static let lock = NSLock()` and `start = Date()` are
    /// values, not app-wide stores, and a guard that fires on them teaches the
    /// next person to work around it.
    /// The source with every `//` comment removed — a comment that SAYS
    /// `static let shared`, or names a route, is not code that does either.
    ///
    /// A comment starts at a `//` with whitespace (or nothing) before it, so
    /// the `//` of `"https://…/api/auth/logout"` in a string literal is NOT
    /// taken for one — that is exactly the call this must still see.
    static func code(_ raw: String) -> String {
        raw.replacingOccurrences(of: #"(?m)(^|\s)//.*$"#, with: "$1", options: .regularExpression)
    }

    static func singletons(in raw: String) -> Set<String> {
        let source = code(raw)
        var found = Set<String>()
        let typeDecl = try! NSRegularExpression(
            pattern: #"(?:class|actor|struct|enum|extension)\s+([A-Z]\w*)"#)
        let single = try! NSRegularExpression(
            pattern: #"static\s+(?:let|var)\s+(\w+)\b(?:\s*(?::\s*[\w.]+\s*)?=\s*([A-Z]\w*)\(\))?"#)
        let ns = source as NSString
        let all = NSRange(location: 0, length: ns.length)
        let decls = typeDecl.matches(in: source, range: all)
        for match in single.matches(in: source, range: all) {
            let name = ns.substring(with: match.range(at: 1))
            // The owning type is the nearest declaration above the match.
            guard let decl = decls.last(where: { $0.range.location < match.range.location }) else { continue }
            let owner = ns.substring(with: decl.range(at: 1))
            let built = match.range(at: 2).location == NSNotFound ? nil : ns.substring(with: match.range(at: 2))
            if name == "shared" || built == owner {
                found.insert("\(owner).\(name)")
            }
        }
        return found
    }

    /// A NEW user-data singleton cannot be added without joining the reset
    /// list (or being argued into `notReset` above, in review).
    func testEverySingletonIsAccountedFor() {
        let found = appSources().reduce(into: Set<String>()) { $0.formUnion(Self.singletons(in: $1.text)) }

        // Positive control: the scan sees the ones that exist today.
        let known: Set<String> = [
            "CurrentUserStore.shared", "BottomTabsStore.shared", "ExchangeUnreadStore.shared",
            "OutboxStore.shared", "RateLimitPause.messages", "DashboardPreferences.shared",
            "APIClient.shared", "ResponseCache.shared", "PendingOperations.shared",
            "SessionIdentity.shared", "FeatureFlags.shared", "AccountAvatarStore.shared",
        ]
        XCTAssertTrue(known.isSubset(of: found), "the scan misses: \(known.subtracting(found).sorted())")

        let reset = read("Agrent/Auth/SessionReset.swift")
        guard let start = reset.range(of: "static func resetUserState() {"),
              let end = reset[start.upperBound...].range(of: "\n    }\n") else {
            return XCTFail("positive control: resetUserState is where this expects it")
        }
        let body = reset[start.upperBound..<end.lowerBound]
        for singleton in found.sorted() where Self.notReset[singleton] == nil {
            XCTAssertTrue(body.contains("\(singleton)."),
                          "\(singleton) holds state across sign-out and is not in "
                          + "SessionReset.resetUserState() — reset it there, or argue it into notReset")
        }
        for exempt in Self.notReset.keys {
            XCTAssertTrue(found.contains(exempt), "\(exempt) is exempted but no longer exists")
        }
    }

    /// The mutation proof: the matcher flags a singleton it has never seen,
    /// in both spellings the app uses.
    func testTheSingletonScanCatchesANewOne() {
        let added = """
        @Observable
        @MainActor
        final class FarmFlagsStore {
            static let shared = FarmFlagsStore()
            private init() {}
        }
        actor InboxCache {
            static let shared: InboxCache = { InboxCache() }()
        }
        enum Palette { static let accent = Color(hex: 0x0) }
        """
        XCTAssertEqual(Self.singletons(in: added), ["FarmFlagsStore.shared", "InboxCache.shared"],
                       "a value constant was taken for a singleton, or a singleton was missed")

        // And the comment stripper keeps a URL's `//` while dropping a comment.
        let call = #"let u = URL(string: "https://h/api/auth/logout") // not this"#
        XCTAssertTrue(Self.code(call).contains("/api/auth/logout"), "a real call was stripped as a comment")
        XCTAssertFalse(Self.code("    /// static let shared = X()").contains("shared"))
    }

    // MARK: - the app switcher

    /// Covered while signed in, never signed out, and always uncovered on the
    /// way back.
    func testTheAppSwitcherCoverFollowsTheSession() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let windows = scene.windows.count

        let signedOut = AppSwitcherCover(signedIn: { false })
        signedOut.cover(scene)
        XCTAssertFalse(signedOut.isCovering(scene))
        XCTAssertEqual(scene.windows.count, windows)

        let cover = AppSwitcherCover(signedIn: { true })
        cover.cover(scene)
        XCTAssertTrue(cover.isCovering(scene))
        XCTAssertFalse(scene.windows.contains { $0.isKeyWindow && $0.windowLevel.rawValue > UIWindow.Level.alert.rawValue }, "the cover took the keyboard")
        cover.uncover(scene)
        XCTAssertFalse(cover.isCovering(scene))
        XCTAssertEqual(scene.windows.count, windows, "the cover outlived the return")
    }

    /// On the background only: `inactive` is also Face ID, a passkey and a
    /// permission alert.
    func testTheCoverWaitsForTheBackground() {
        let source = Self.code(read("Agrent/Core/AppSwitcherCover.swift"))
        XCTAssertTrue(source.contains("UIScene.didEnterBackgroundNotification"), "positive control")
        XCTAssertTrue(source.contains("UIScene.willEnterForegroundNotification"))
        XCTAssertTrue(source.contains("UIScene.didActivateNotification"))
        XCTAssertFalse(source.contains("willDeactivate"))
        XCTAssertFalse(source.contains("willResignActive"))
        XCTAssertTrue(Self.code(read("Agrent/AgrentApp.swift")).contains("AppSwitcherCover.shared.install()"))
    }

    // MARK: - helpers

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    private func read(_ path: String) -> String {
        (try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)) ?? ""
    }

    private func appSources() -> [(path: String, text: String)] {
        let dir = root.appendingPathComponent("Agrent")
        guard let walker = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)
        else { return [] }
        return walker.compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" }
            .compactMap { url in
                (try? String(contentsOf: url, encoding: .utf8)).map { (url.path, $0) }
            }
    }
}
