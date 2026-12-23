import Network
import XCTest
@testable import Agrent

/// The access token lists the person's farms, as they were when it was minted.
/// A farm joined in the browser is refused by the server's edge until a
/// refresh — and a refresh the server puts off is waited out, by everybody.
/// The rules are pure: nothing here asks a server or touches the Keychain.
@MainActor
final class FarmTokenTests: XCTestCase {
    private let start = ContinuousClock.now

    // MARK: - the refusal

    func testOnlyTheEdgesTwoAnswersMeanAnOldToken() {
        XCTAssertTrue(APIClient.tokenMayPredateFarm(status: 403, code: "cross_tenant_access_denied"))
        XCTAssertTrue(APIClient.tokenMayPredateFarm(status: 403, code: "no_tenant_access"),
                      "a first farm by invitation: the token lists none")
        for code in ["FORBIDDEN", "ACCESS_KEY_REQUIRED", "MFA_REQUIRED", nil] {
            XCTAssertFalse(APIClient.tokenMayPredateFarm(status: 403, code: code), code ?? "no code")
        }
        XCTAssertFalse(APIClient.tokenMayPredateFarm(status: 404, code: "cross_tenant_access_denied"))
    }

    /// The edge sends the code as a bare string, not as `error.code`.
    func testTheEdgesBareStringIsReadAsACode() {
        let body = Data(#"{"error":"cross_tenant_access_denied"}"#.utf8)
        XCTAssertEqual(APIClient.envelope(from: body)?.code, "cross_tenant_access_denied")
    }

    // MARK: - one refresh, never a loop

    func testAFarmThatStaysRefusedCostsOneRefresh() {
        var asks = FarmTokenAsks()
        XCTAssertTrue(asks.allow("ferma-1", session: "s1", at: start))
        XCTAssertFalse(asks.allow("ferma-1", session: "s1", at: start), "the refusal is asked about again and again")
        XCTAssertFalse(asks.allow("ferma-1", session: "s1", at: start.advanced(by: .seconds(299))))
        XCTAssertTrue(asks.allow("ferma-2", session: "s1", at: start), "another farm is another question")
        XCTAssertTrue(asks.allow("ferma-1", session: "s2", at: start), "another person's sign-in inherits the wait")
        XCTAssertTrue(asks.allow("ferma-1", session: "s1", at: start.advanced(by: FarmTokenAsks.interval)))
    }

    /// No runtime hook short of a network: the request is sent at most three
    /// times in the source — once, after a 401, OR after the farm's refusal —
    /// and nothing loops.
    func testTheRetryIsWrittenOnce() throws {
        let source = SignOutHygieneTests.code(try String(
            contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Agrent/API/APIClient.swift"), encoding: .utf8))
        let from = try XCTUnwrap(source.range(of: "private func sendWithResponseOnce("))
        let to = try XCTUnwrap(source.range(of: "switch http.statusCode {", range: from.upperBound..<source.endIndex))
        let body = source[from.upperBound..<to.lowerBound]
        XCTAssertEqual(body.components(separatedBy: "try await perform(").count - 1, 3)
        XCTAssertTrue(body.contains("} else if let farm = FarmPath.slug(in: path)"),
                      "a 401's retry and the farm's can both run")
        for loop in ["while ", "for ", "repeat "] {
            XCTAssertFalse(body.contains(loop), loop)
        }
    }

    // MARK: - the mark

    /// Marked, not expired: a refresh the server puts off must leave the
    /// person's other farms working. And the next pair is free of it.
    func testTheMarkIsNotAnExpiryAndGoesWithTheNextPair() {
        var stored = Tokens(accessToken: "a", refreshToken: "r1", expiresAt: Date().addingTimeInterval(900))
        stored.farmsStale = true
        stored.termsPending = true
        XCTAssertFalse(stored.isExpired)
        let fresh = Tokens(accessToken: "b", refreshToken: "r2", expiresAt: Date().addingTimeInterval(900))
        let next = APIClient.rotated(stored, to: fresh)
        XCTAssertNil(next.farmsStale, "every request would refresh for ever")
        XCTAssertEqual(next.termsPending, true, "positive control: the session's own marks are carried")
    }

    /// A pair stored by an earlier build has no such key and still opens.
    func testAPairFromBeforeTheMarkDecodes() throws {
        let old = Data(#"{"accessToken":"a","refreshToken":"r","expiresAt":0}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(Tokens.self, from: old).farmsStale)
    }

    // MARK: - a refresh the server puts off

    func testARefusedRefreshIsWaitedOut() throws {
        let refused = APIClient.APIError.http(
            status: 429, code: "RATE_LIMITED", message: nil, retryAfterSeconds: 40)
        let wait = try XCTUnwrap(RateLimitGate.wait(for: refused))
        let pause = RefreshPause(sessionID: "s1", code: "RATE_LIMITED", wait: wait, at: start)

        guard case .http(let status, let code, _, _, let left)? =
                pause.refusal(for: "s1", at: start.advanced(by: .milliseconds(10_500))) else {
            return XCTFail("a refresh went out before the server's moment")
        }
        XCTAssertEqual(status, 429)
        XCTAssertEqual(code, "RATE_LIMITED")
        XCTAssertEqual(left, 30, "the seconds left, rounded up")
        XCTAssertNil(pause.refusal(for: "s1", at: start.advanced(by: .seconds(40))), "never asks again")
        XCTAssertNil(pause.refusal(for: "s2", at: start), "another person's sign-in inherits the wait")
    }

    /// The server's lockout is a quarter of an hour, for an address the phone
    /// may have left: one try a minute, whatever it says.
    func testTheWaitIsNeverLongerThanAMinute() {
        let pause = RefreshPause(sessionID: "s1", code: nil, wait: .seconds(900), at: start)
        XCTAssertEqual(pause.refusal(for: "s1", at: start)?.retryAfterSeconds, 60)
        XCTAssertNotNil(pause.refusal(for: "s1", at: start.advanced(by: .seconds(59))))
        XCTAssertNil(pause.refusal(for: "s1", at: start.advanced(by: .seconds(60))))
    }

    /// Another address is another network, not another bar of signal.
    func testAnotherNetworkIsTold() {
        let home = NWEndpoint.hostPort(host: "192.0.2.1", port: 0), cafe = NWEndpoint.hostPort(host: "198.51.100.1", port: 0)
        let wifi = NetworkInUse(interface: .wifi, gateways: [home])
        XCTAssertEqual(wifi, NetworkInUse(interface: .wifi, gateways: [home]))
        XCTAssertNotEqual(wifi, NetworkInUse(interface: .cellular, gateways: []))
        XCTAssertNotEqual(wifi, NetworkInUse(interface: .wifi, gateways: [cafe]), "another Wi-Fi")
    }

    /// Every pull reaches it through one place, or by name.
    func testAPullMayTryOnceMore() throws {
        let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Agrent")
        let pull = try String(contentsOf: app.appendingPathComponent("Core/PullToRefresh.swift"), encoding: .utf8)
        XCTAssertTrue(pull.contains("await APIClient.shared.tryRefreshAgain()"))
        let files = try XCTUnwrap(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
        var pulls = 0
        for case let file as URL in files where file.pathExtension == "swift" {
            let parts = SignOutHygieneTests.code(try String(contentsOf: file, encoding: .utf8))
                .components(separatedBy: ".refreshable {").dropFirst()
            for part in parts {
                pulls += 1
                let start = part.prefix(120)
                XCTAssertTrue(start.contains("PullToRefresh.bounded") || start.contains("tryRefreshAgain()"),
                              "a pull in \(file.lastPathComponent) stays refused on the phone")
            }
        }
        XCTAssertGreaterThan(pulls, 30, "positive control: the pulls were found")
    }

    func testAPairIsFreshForTwoMinutes() {
        let minted = Date(timeIntervalSince1970: 1_800_000_000)
        var pair = Tokens(accessToken: "a", refreshToken: "r", expiresAt: minted.addingTimeInterval(900))
        XCTAssertFalse(pair.isFresh(at: minted), "a pair from before the date was kept")
        pair.mintedAt = minted
        XCTAssertTrue(pair.isFresh(at: minted.addingTimeInterval(119)))
        XCTAssertFalse(pair.isFresh(at: minted.addingTimeInterval(120)))
        XCTAssertFalse(pair.isFresh(at: minted.addingTimeInterval(-60)), "the clock was changed")
    }

    /// Kept signed in: only a 401 says the token is dead.
    func testARateLimitNeverEndsTheSession() {
        XCTAssertFalse(APIClient.invalidatesToken(status: 429))
        XCTAssertTrue(APIClient.invalidatesToken(status: 401), "positive control")
    }
}
