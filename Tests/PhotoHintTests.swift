import UIKit
import XCTest
@testable import Agrent

/// «Подсказка по снимка» (agri-saas P10.8): the path, the multipart field the
/// route reads, the answer's decoding — and that every way it can go wrong
/// reads as «cannot tell», never as a confident hint.
final class PhotoHintTests: XCTestCase {

    private nonisolated static func decode(_ json: String) async throws -> PhotoHintAPI.Hint {
        try await PhotoHintAPI.decode(Data(json.utf8))
    }

    // MARK: - The route

    func testThePathIsTheFarmsAndTakesNoQuery() {
        XCTAssertTrue(PhotoHintAPI.path.hasPrefix(FarmPath.root))
        XCTAssertTrue(PhotoHintAPI.path.hasSuffix("/photo-hint"))
        XCTAssertFalse(PhotoHintAPI.path.contains("?"))
    }

    /// The route reads the part named `photo`; under the default `file` it
    /// answers 400 and the farmer is told nothing useful.
    func testThePhotoTravelsAsThePhotoField() {
        let body = APIClient.multipartBody(
            boundary: "B", file: Data("x".utf8), fileName: "photo.jpg",
            mimeType: "image/jpeg", fields: [:], fileField: "photo")
        let text = String(decoding: body, as: UTF8.self)
        XCTAssertTrue(text.contains(#"name="photo"; filename="photo.jpg""#), text)
        XCTAssertFalse(text.contains(#"name="file""#), "positive control: not the default field")
    }

    func testTheFlagIsTheServersKey() {
        XCTAssertEqual(PhotoHintAPI.flag, "ai.photo-hint")
    }

    // MARK: - The answer

    func testAHintDecodesWithItsCausesAndChecks() async throws {
        let hint = try await Self.decode(#"""
        {"verdict":"hint","observations":"Жълти петна по долните листа.",
         "possibleCauses":[{"name":"Азотен недостиг","likelihood":"likely"},{"name":"Гъбна болест","likelihood":"possible"}],
         "checks":["Огледайте долната страна на листата."],
         "reasonIfCannotTell":null,"locale":"bg","withheld":0}
        """#)
        XCTAssertEqual(hint.verdict, .hint)
        XCTAssertEqual(hint.possibleCauses.map(\.name), ["Азотен недостиг", "Гъбна болест"])
        XCTAssertEqual(hint.possibleCauses.map(\.likelihood.label), ["вероятно", "възможно"])
        XCTAssertEqual(hint.checks.count, 1)
        XCTAssertEqual(hint.withheld, 0)
    }

    /// A «cannot tell» carrying causes would read as a diagnosis; they go.
    func testCausesBelongToAHintOnly() async throws {
        let hint = try await Self.decode(#"""
        {"verdict":"cannot_tell","observations":"","possibleCauses":[{"name":"x","likelihood":"likely"}],
         "checks":[],"reasonIfCannotTell":"Снимката е размазана.","locale":"bg","withheld":2}
        """#)
        XCTAssertEqual(hint.verdict, .cannotTell)
        XCTAssertTrue(hint.possibleCauses.isEmpty)
        XCTAssertEqual(hint.reasonIfCannotTell, "Снимката е размазана.")
        XCTAssertEqual(hint.withheld, 2, "what was withheld is counted, so the screen can say so")
    }

    /// A verdict this build does not know, or none at all, is the cautious
    /// reading — and an odd likelihood is the weaker claim.
    func testTheUnknownReadsAsCannotTell() async throws {
        let odd = try await Self.decode(#"{"verdict":"diagnosis","possibleCauses":[{"name":"x","likelihood":"certain"}]}"#)
        XCTAssertEqual(odd.verdict, .cannotTell)
        XCTAssertTrue(odd.possibleCauses.isEmpty)
        XCTAssertEqual(odd.withheld, 0)

        let bare = try await Self.decode("{}")
        XCTAssertEqual(bare.verdict, .cannotTell)

        let likelihood = try JSONDecoder().decode(PhotoHintAPI.Likelihood.self, from: Data(#""certain""#.utf8))
        XCTAssertEqual(likelihood, .possible)
    }

    func testNotACropIsItsOwnOutcome() async throws {
        let hint = try await Self.decode(#"{"verdict":"not_a_crop","observations":"","possibleCauses":[],"checks":[],"withheld":0}"#)
        XCTAssertEqual(hint.verdict, .notACrop)
    }

    // MARK: - The photo

    /// The longer side is capped before anything leaves the phone; a small
    /// photo is not enlarged.
    func testThePhotoIsDownscaledNotEnlarged() throws {
        func image(_ size: CGSize) -> UIImage {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor.green.setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
        }
        let big = try XCTUnwrap(UIImage(data: XCTUnwrap(PhotoHintAPI.jpeg(image(CGSize(width: 4000, height: 3000))))))
        XCTAssertEqual(max(big.size.width, big.size.height), PhotoHintAPI.maxSide)

        let small = try XCTUnwrap(UIImage(data: XCTUnwrap(PhotoHintAPI.jpeg(image(CGSize(width: 400, height: 300))))))
        XCTAssertEqual(small.size.width, 400, "positive control: a small photo keeps its size")
    }

    // MARK: - The copy

    /// The label the owner ruled, said on every answer.
    func testTheLabelIsTheRulingsWords() {
        XCTAssertEqual(PhotoHintText.label, "Предположение на ИИ")
        XCTAssertEqual(UserMessage.text(for: APIClient.APIError.http(
            status: 503, code: "PHOTO_HINT_UNAVAILABLE", message: nil)),
            "Подсказките по снимка не са настроени в тази инсталация.")
    }
}
