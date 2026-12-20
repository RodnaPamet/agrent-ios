import Foundation
import UIKit

/// «Предположение на ИИ» — a hint from ONE crop photo (agri-saas P10.8,
/// owner ruling OD28; agri-saas#1201). `GET`/`POST /api/t/{farm}/photo-hint`.
///
/// ── What the server promises, and this client relies on ──
///
/// - The photo is never stored: scanned, stripped of metadata, read and
///   dropped. So nothing here keeps it either — the bytes live in memory for
///   the one request and the answer is never cached (`NoURLCache`, and this
///   file never touches `ResponseCache`).
/// - There is no dose, ever. The server's schema has no treatment field, and
///   any sentence that read as a dose or a mix is removed and COUNTED in
///   `withheld`. The phone says so when it is non-zero rather than pretending
///   the answer was whole.
/// - It is a suggestion. `cannotTell` and `notACrop` are honest outcomes, not
///   errors, and are shown as themselves.
///
/// ── Behind the server's `ai.photo-hint` flag ──
///
/// Default OFF. The entry point shows only when `/me` resolved the flag on
/// (`FeatureFlags`), so a farm outside the cohort never sees it; the server
/// refuses the route as well, which is the real gate.
enum PhotoHintAPI {
    static let flag = "ai.photo-hint"

    static var path: String { "\(FarmPath.root)/photo-hint" }

    /// The longer side the phone sends. The server downscales to the same
    /// figure itself; doing it here first is what keeps the upload a few
    /// hundred kilobytes from a field rather than several megabytes.
    static let maxSide: CGFloat = 1568
    static let quality: CGFloat = 0.7

    struct Availability: Decodable, Sendable {
        let available: Bool
    }

    enum Verdict: String, LenientDecodable, Sendable {
        case hint
        case cannotTell = "cannot_tell"
        case notACrop = "not_a_crop"

        /// A verdict this build does not know reads as «cannot tell» — the
        /// cautious reading, never a confident one.
        static var unknownCase: Verdict { .cannotTell }
    }

    enum Likelihood: String, LenientDecodable, Sendable {
        case possible
        case likely

        /// Unknown is the weaker claim.
        static var unknownCase: Likelihood { .possible }

        var label: String {
            switch self {
            case .possible: "възможно"
            case .likely: "вероятно"
            }
        }
    }

    struct Cause: Decodable, Equatable, Sendable {
        let name: String
        let likelihood: Likelihood
    }

    struct Hint: Decodable, Equatable, Sendable {
        let verdict: Verdict
        let observations: String
        let possibleCauses: [Cause]
        let checks: [String]
        let reasonIfCannotTell: String?
        let withheld: Int

        private enum CodingKeys: String, CodingKey {
            case verdict, observations, possibleCauses, checks, reasonIfCannotTell, withheld
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            verdict = try c.decodeIfPresent(Verdict.self, forKey: .verdict) ?? .cannotTell
            observations = try c.decodeIfPresent(String.self, forKey: .observations) ?? ""
            let causes = try c.decodeIfPresent([Cause].self, forKey: .possibleCauses) ?? []
            // Causes belong to a hint only — the server already says so, and a
            // «cannot tell» that listed causes would read as a diagnosis.
            possibleCauses = verdict == .hint ? causes : []
            checks = try c.decodeIfPresent([String].self, forKey: .checks) ?? []
            reasonIfCannotTell = try c.decodeIfPresent(String.self, forKey: .reasonIfCannotTell)
            withheld = try c.decodeIfPresent(Int.self, forKey: .withheld) ?? 0
        }
    }

    /// Whether this installation has a vision backend at all.
    static func availability() async throws -> Bool {
        try await APIClient.shared.decode(APIClient.shared.data(for: path), as: Availability.self).available
    }

    /// One photo up, one hint back. No `Idempotency-Key`: nothing is written,
    /// so a retry costs a second read and never a duplicate record.
    static func request(_ jpeg: Data) async throws -> Hint {
        UsageEvents.note(.photoHintRequested)
        let data = try await APIClient.shared.postMultipart(
            path, file: jpeg, fileName: "photo.jpg", mimeType: "image/jpeg", fileField: "photo")
        let hint = try await decode(data)
        UsageEvents.note(.photoHintShown)
        return hint
    }

    static func decode(_ data: Data) async throws -> Hint {
        try await APIClient.shared.decode(data, as: Hint.self)
    }

    /// The photo as the JPEG that is sent: the longer side at most `maxSide`.
    /// A redrawn `UIImage` carries no EXIF, so the camera's position never
    /// leaves the phone even before the server strips it again.
    static func jpeg(_ image: UIImage) -> Data? {
        let longer = max(image.size.width, image.size.height)
        guard longer > 0 else { return nil }
        let scale = longer > maxSide ? maxSide / longer : 1
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: quality)
    }
}
