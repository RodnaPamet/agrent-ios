import Foundation
import UIKit

/// A farm's own map markers (agrent-ios#805; agri-saas #3661, owner
/// 2026-12-20/21): a point, a note and an optional photo, which every member
/// sees on the farm's maps. `GET`/`POST /api/t/{slug}/map-markers`,
/// `PATCH`/`DELETE …/{id}`, `POST`/`GET …/{id}/photo`.
///
/// The photo is scanned, stripped of its EXIF/GPS and fitted inside 1600 px
/// on the server; the phone sends a JPEG it has already scaled, because a
/// field photo over rural LTE should not be twelve megapixels.
enum FarmMarkersAPI {
    private static var base: String { "\(FarmPath.root)/map-markers" }
    static var listPath: String { base }
    static func markerPath(_ id: String) -> String { "\(base)/\(URLEscape.segment(id))" }
    static func photoPath(_ id: String) -> String { "\(markerPath(id))/photo" }

    struct Marker: Decodable, Identifiable, Equatable, Hashable, Sendable {
        let id: String
        let lat: Double
        let lon: Double
        let note: String
        let hasPhoto: Bool
        let createdByUserId: String?
    }

    struct List: Decodable, Equatable, Sendable {
        let markers: [Marker]
    }

    struct NewMarker: Encodable, Equatable, Sendable {
        let lat: Double
        let lon: Double
        let note: String
    }

    struct NoteChange: Encodable, Equatable, Sendable {
        let note: String
    }

    static func list() async throws -> [Marker] {
        try await APIClient.shared.get(listPath, as: List.self).markers
    }

    static func create(_ marker: NewMarker, idempotencyKey: String) async throws -> Marker {
        try await APIClient.shared.post(listPath, body: marker, as: Marker.self, idempotencyKey: idempotencyKey)
    }

    static func updateNote(_ id: String, note: String) async throws -> Marker {
        let data = try await APIClient.shared.patchReturningData(markerPath(id), body: NoteChange(note: note))
        return try await APIClient.shared.decode(data, as: Marker.self)
    }

    static func delete(_ id: String) async throws {
        _ = try await APIClient.shared.deleteReturningData(markerPath(id))
    }

    static func attachPhoto(_ id: String, jpeg: Data) async throws -> Marker {
        let data = try await APIClient.shared.postMultipart(
            photoPath(id), file: jpeg, fileName: "marker.jpg", mimeType: "image/jpeg")
        return try await APIClient.shared.decode(data, as: Marker.self)
    }

    static func photo(_ id: String) async throws -> Data {
        try await APIClient.shared.data(for: photoPath(id))
    }

    /// A picked or taken photo as the JPEG the upload sends: the photo hint's
    /// scaling, which keeps a field photo to a few hundred KB.
    static func jpeg(_ image: UIImage) -> Data? { PhotoHintAPI.jpeg(image) }
}
