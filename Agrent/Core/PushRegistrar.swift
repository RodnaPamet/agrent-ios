import UIKit
import UserNotifications

/// Keeps this phone registered for push with every farm its person belongs
/// to (agrent-ios#272).
///
/// ── What it does, and what it does not yet ──
///
/// It asks iOS for the APNs token on every signed-in launch, and sends it to
/// each farm (`PushAPI.register`) — again whenever the token changes or the
/// farm list gains a farm. Registering needs no permission from the person:
/// a token says where the phone is, and only an ALERT needs their yes.
///
/// It never asks for that yes. The owner's decision (2026-10-14): the ask is
/// a card in «Задачи» plus a switch in Профил, and both stay hidden until the
/// server actually delivers (agri-saas #1764 step 3) — nobody should grant
/// permission and then hear nothing.
///
/// ── Except on a development-signed build ──
///
/// "No permission" is what Apple documents, and what PRODUCTION tokens
/// (TestFlight, App Store) should do; no TestFlight build has measured it
/// yet. A development-signed build gets a SANDBOX
/// token, and iOS doesn't hand one over until notifications are allowed:
/// the request reaches the push service and waits there, with neither
/// callback, because the phone connects to Apple's sandbox server only for
/// an app with permission. Measured on the owner's iPhone, iOS 27.0.1,
/// 2026-10-20 (#359): no token in five traced launches, through a restart and
/// with the VPN off, then a token 110 ms after Allow and a 201 from each farm.
/// So a build installed from this Mac registers only after the ask, which
/// calls `start()` again once the person says yes.
///
/// ── Never from a development machine ──
///
/// A simulator signed in to the owner's account would register real rows on
/// production, and the unit tests run inside the app on exactly such a
/// simulator. So nothing here asks iOS for a token there — see
/// `mayRegister`.
@MainActor
final class PushRegistrar {
    static let shared = PushRegistrar()

    /// This install's APNs token, lowercase hex. The PHONE's, not a person's:
    /// Изход keeps it, and the next person to sign in registers the same
    /// token with their own farms.
    private(set) var deviceToken: String?

    /// The farms this token is registered with in THIS session. Изход and a
    /// new token both empty it.
    private(set) var registered: Set<String> = []

    /// Registrations on their way, so two overlapping `sync`s do not both
    /// send one. Keyed by token and session as well as farm: the token is the
    /// phone's and the same across people, so a marker of A's still in
    /// flight must not stand in for B's registration — nor an old token's
    /// for a new one.
    private struct Sending: Hashable {
        let farm: String
        let token: String
        let epoch: Int
    }

    private var sending: Set<Sending> = []

    /// One more pass after a registration a later attempt could fix, soon
    /// rather than at the next launch: since agri-saas #3818 the server drops
    /// a phone's push row when the session that made it ends, so a sign-in
    /// whose registration failed would otherwise hear nothing until the
    /// person next opens the app. Two, a while apart; then the next
    /// launch, return or farm-list change, as before.
    static let retryDelays: [Duration] = [.seconds(30), .seconds(120)]
    /// The pass waiting to go, if any. Ended by `reset`.
    private(set) var pendingRetry: Task<Void, Never>?
    private let pause: @MainActor (Duration) async -> Void

    private let register: @MainActor (_ token: String, _ farm: String) async throws -> Void
    private let unregister: @MainActor (_ token: String, _ farm: String) async throws -> Void
    private let farms: @MainActor () -> [String]
    /// False once the person has switched notifications off in Профил.
    private let wanted: @MainActor () -> Bool
    /// Stops this phone receiving, at a session's end — see `quiet`.
    private let silence: @MainActor () -> Void

    init(
        register: @escaping @MainActor (_ token: String, _ farm: String) async throws -> Void = {
            try await PushAPI.register($0, in: $1)
        },
        unregister: @escaping @MainActor (_ token: String, _ farm: String) async throws -> Void = {
            try await PushAPI.unregister($0, from: $1)
        },
        farms: @escaping @MainActor () -> [String] = { FarmStore.shared.memberSlugs },
        wanted: @escaping @MainActor () -> Bool = { !PushPermission.shared.storedSwitchedOff },
        silence: @escaping @MainActor () -> Void = { PushRegistrar.quiet() },
        pause: @escaping @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) {
        self.pause = pause
        self.register = register
        self.unregister = unregister
        self.farms = farms
        self.wanted = wanted
        self.silence = silence
    }

    /// False on a simulator, and under the screenshot harness — the
    /// machines this app is developed on, never a farmer's phone.
    static let mayRegister: Bool = {
        #if DEBUG
        if UITestSeam.isActive { return false }
        #endif
        return !isSimulator
    }()

    private static var isSimulator: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }

    /// Ask iOS for the token. Every signed-in launch, as Apple asks: the
    /// token can change, and iOS answers at once when it has not.
    ///
    /// Each step from here to the server's answer logs at a level iOS keeps
    /// (`.notice`, `.error`), not `.info`, which it drops. Until #359 no
    /// registration had ever reached the server, and nothing on the phone
    /// said which step stopped. The token itself is never logged.
    func start() {
        guard Self.mayRegister else { return }
        let before = UIApplication.shared.isRegisteredForRemoteNotifications
        Log.auth.notice("push: asking iOS for a token (registered before: \(before, privacy: .public))")
        UIApplication.shared.registerForRemoteNotifications()
    }

    /// The token iOS handed over. A new one is registered with every farm
    /// afresh; the same one only where it is not registered yet.
    @discardableResult
    func adopt(_ token: Data) -> Task<Void, Never> {
        let hex = PushAPI.hex(token)
        let kind = hex == deviceToken ? "same" : "new"
        Log.auth.notice("push: iOS handed over a token (\(kind, privacy: .public))")
        if hex != deviceToken {
            deviceToken = hex
            registered = []
        }
        return Task { await sync() }
    }

    /// Register the token with each of the person's farms that does not have
    /// it yet. A failure a later attempt could fix (no signal, a 5xx) is
    /// tried again after `retryDelays`; any other is left for the next
    /// call — the next launch, return or farm-list change.
    func sync() async {
        await sync(attempt: 0)
    }

    private func sync(attempt: Int) async {
        guard let token = deviceToken else { return }
        var worthRetrying = false
        defer { if worthRetrying { scheduleRetry(after: attempt) } }
        let epoch = SessionEpoch.current
        let all = farms()
        let due = all.filter { !registered.contains($0) }.count
        Log.auth.notice("push: \(due, privacy: .public) of \(all.count, privacy: .public) farms to register")
        for farm in all {
            // Again on every pass, because each pass awaits: a person who
            // signed out — or switched notifications off — while the last farm
            // was sent is not registered with the rest of their farms.
            guard SessionEpoch.isCurrent(epoch), token == deviceToken, wanted() else { return }
            let marker = Sending(farm: farm, token: token, epoch: epoch)
            guard !registered.contains(farm), !sending.contains(marker) else { continue }
            sending.insert(marker)
            do {
                try await register(token, farm)
                Log.auth.notice("push: registered with a farm")
                // Not if the session ended, or the token changed, while it
                // was on its way: `registered` now belongs to that change.
                if SessionEpoch.isCurrent(epoch), token == deviceToken {
                    registered.insert(farm)
                }
            } catch {
                Log.auth.error("push register not sent: \(Log.summary(for: error), privacy: .public)")
                if PendingOperations.isWorthRetrying(error) { worthRetrying = true }
            }
            sending.remove(marker)
        }
    }

    /// The next pass, unless one is already waiting or the delays are spent.
    /// It goes only in the session that failed.
    private func scheduleRetry(after attempt: Int) {
        guard pendingRetry == nil, attempt < Self.retryDelays.count else { return }
        let epoch = SessionEpoch.current
        let wait = Self.retryDelays[attempt]
        pendingRetry = Task { [weak self] in
            await self?.pause(wait)
            guard let self, !Task.isCancelled, SessionEpoch.isCurrent(epoch) else { return }
            self.pendingRetry = nil
            await self.sync(attempt: attempt + 1)
        }
    }

    /// Профил's switch turned off: remove this phone from every farm the
    /// person belongs to. A removal that fails is tried again by the next
    /// `withdraw` — the switch turned off again — and `sync` registers
    /// nothing meanwhile, so the farm hears from this phone no more than it
    /// did.
    func withdraw() async {
        guard let token = deviceToken else { return }
        let epoch = SessionEpoch.current
        for farm in registered.union(farms()).sorted() {
            guard SessionEpoch.isCurrent(epoch) else { return }
            do {
                try await unregister(token, farm)
                registered.remove(farm)
            } catch {
                Log.auth.info("push withdraw not sent: \(Log.summary(for: error), privacy: .public)")
            }
        }
    }

    /// What Изход removes from the server, read BEFORE the local clear.
    ///
    /// Every farm the person belongs to, not only those confirmed: a
    /// registration still on its way may land, and removing a row that was
    /// never made answers 200 all the same (`deleteMany`).
    func farewell(accessToken: String?) -> PushFarewell? {
        guard let deviceToken, let accessToken, !accessToken.isEmpty else { return nil }
        let all = registered.union(sending.map(\.farm)).union(farms())
        guard !all.isEmpty else { return nil }
        return PushFarewell(deviceToken: deviceToken, farms: all.sorted(), accessToken: accessToken)
    }

    /// The end of a session, however it ended: nothing is registered for
    /// whoever signs in next, and the phone stops receiving until they do.
    /// The token stays — see `deviceToken`.
    func reset() {
        pendingRetry?.cancel()
        pendingRetry = nil
        registered = []
        sending = []
        silence()
    }

    /// The half of a session's end that needs neither a signal nor a bearer.
    ///
    /// The server's rows are removed by `farewell`'s requests, and those need
    /// both: a session the server refused has no bearer left, and «Изход» in a
    /// field has no signal. Until the rows go, the farm goes on sending. So
    /// iOS is told to stop accepting this app's notifications, and the ones
    /// already on the lock screen, which are the last person's, are taken off.
    ///
    /// `FarmGate` calls `start()` when it appears, which is after EVERY
    /// sign-in and not only at a launch, so the next session turns it on again.
    /// A sign-in resets too (`SessionReset.beginFreshSession`), before the
    /// gate is on screen; that order is what makes calling this there safe.
    ///
    /// Not where `mayRegister` is false, which never registered anything.
    static func quiet() {
        if mayRegister { UIApplication.shared.unregisterForRemoteNotifications() }
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }
}
