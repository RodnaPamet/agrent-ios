import XCTest
@testable import Agrent

/// When a form's `Idempotency-Key` is kept and when it ends (agri-saas #3896).
final class CreateKeyTests: XCTestCase {

    private func http(_ status: Int, _ code: String) -> Error {
        APIClient.APIError.http(status: status, code: code, message: nil, params: nil)
    }

    func testTheKeyIsKeptWhileTheAnswerIsMissing() {
        var form = CreateKey<String>()
        let first = form.key(for: "Синтетичен запис")
        form.failed(URLError(.timedOut))
        XCTAssertEqual(form.key(for: "Синтетичен запис"), first)
        form.failed(http(500, "INTERNAL_ERROR"))
        XCTAssertEqual(form.key(for: "Синтетичен запис"), first)
    }

    func testChangedContentIsAnotherCreate() {
        var form = CreateKey<String>()
        let first = form.key(for: "Синтетичен запис")
        XCTAssertNotEqual(form.key(for: "Друг запис"), first)
    }

    func testACreateThatWorkedEndsTheKey() {
        var form = CreateKey<String>()
        let first = form.key(for: "Синтетичен запис")
        form.succeeded()
        XCTAssertNotEqual(form.key(for: "Синтетичен запис"), first)
    }

    func testAKeyTheServerWillNotAnswerIsDropped() {
        var form = CreateKey<String>()
        let first = form.key(for: "Синтетичен запис")
        let refusal = http(409, "IDEMPOTENCY_KEY_REUSED")
        form.failed(refusal)
        XCTAssertNotEqual(form.key(for: "Синтетичен запис"), first)
        XCTAssertEqual(UserMessage.text(for: refusal),
                       "Записът не беше запазен заради техническа грешка. Опитайте пак.")
    }

    /// Every create the server answers once takes its key from the caller. A
    /// key made inside the API function would be new on each press.
    func testTheCreatesTakeTheirKeyFromTheForm() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Agrent")
        let creates = [
            ("API/ExchangeAPI.swift", "createListing"), ("API/TaskLibraryAPI.swift", "save"),
            ("Epord/EpordAPI.swift", "create"), ("API/LocationsAPI.swift", "create"),
            ("API/FarmMarkersAPI.swift", "create"), ("Machines/MachinesAPI.swift", "createAsset"),
            ("API/LandscapeFeaturesAPI.swift", "create")
        ]
        for (file, name) in creates {
            let source = try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8)
            let start = try XCTUnwrap(source.range(of: "static func \(name)("), "\(file) has no \(name)")
            let signature = source[start.lowerBound...].prefix { $0 != "{" }
            XCTAssertTrue(signature.contains("idempotencyKey: String"), "\(file) \(name)")
        }
    }
}
