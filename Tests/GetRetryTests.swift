import XCTest
@testable import Agrent

/// A GET that meets a server restarting is asked once more (#858): the
/// gateway's 502/503/504 or a connection dropped mid-swap — and nothing else.
final class GetRetryTests: XCTestCase {
    private typealias Client = APIClient
    private func http(_ status: Int) -> Error { APIClient.APIError.http(status: status, code: nil, message: nil) }

    func testARestartIsAskedAgain() {
        for status in [502, 503, 504] {
            XCTAssertTrue(Client.retriesOnce(method: "GET", after: http(status)), "\(status)")
        }
        for code: URLError.Code in [.networkConnectionLost, .cannotConnectToHost, .badServerResponse] {
            XCTAssertTrue(Client.retriesOnce(method: "GET", after: URLError(code)), "\(code)")
        }
    }

    func testAnAnswerIsNotAskedAgain() {
        // The app answered and was wrong, or said no: asking again changes nothing.
        for status in [400, 401, 403, 404, 409, 429, 500] {
            XCTAssertFalse(Client.retriesOnce(method: "GET", after: http(status)), "\(status)")
        }
        // No network, or a wait already long.
        for code: URLError.Code in [.notConnectedToInternet, .timedOut, .cancelled] {
            XCTAssertFalse(Client.retriesOnce(method: "GET", after: URLError(code)), "\(code)")
        }
        XCTAssertFalse(Client.retriesOnce(method: "GET", after: APIClient.APIError.noFarmOpen))
    }

    func testOnlyAGetIsAskedAgain() {
        // A write is the outbox's to retry, under its idempotency key.
        for method in ["POST", "PUT", "PATCH", "DELETE"] {
            XCTAssertFalse(Client.retriesOnce(method: method, after: http(503)), method)
        }
        // Positive control: the same failure on a GET is.
        XCTAssertTrue(Client.retriesOnce(method: "GET", after: http(503)))
    }

    func testOnceAndBriefly() throws {
        XCTAssertEqual(Client.getRetryDelay, .seconds(2))
        // Once: the retry is the second call, and nothing loops on it.
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Agrent/API/APIClient.swift"), encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "private func sendWithResponse("))
        let end = try XCTUnwrap(source.range(of: "static let getRetryDelay", range: start.upperBound..<source.endIndex))
        let body = source[start.upperBound..<end.lowerBound]
        XCTAssertEqual(body.components(separatedBy: "sendWithResponseOnce(").count - 1, 2, "one call, one retry")
        XCTAssertFalse(body.contains("while"), "the retry must not loop")
    }
}
