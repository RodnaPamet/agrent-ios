import Foundation

/// The shapefile packs (agri-saas #3593 / #3608 / #3614; on the phone since
/// agrent-ios #782, owner 2026-12-19): the СЕУ upload pack and the GPS-terminal
/// pack, for the whole farm or one block. A block is in the PATH, never a
/// query — iOS writes full request URLs to the device log.
enum ExportsAPI {
    // Each path whole, so the route guard sees every one.
    static func previewPath(_ locationID: String?) -> String {
        guard let locationID else { return "\(FarmPath.root)/agro/exports/seu/preview" }
        return "\(FarmPath.root)/agro/locations/\(URLEscape.segment(locationID))/exports/seu/preview"
    }
    static func seuPath(_ locationID: String?) -> String {
        guard let locationID else { return "\(FarmPath.root)/agro/exports/seu" }
        return "\(FarmPath.root)/agro/locations/\(URLEscape.segment(locationID))/exports/seu"
    }
    static func terminalPath(_ locationID: String?) -> String {
        guard let locationID else { return "\(FarmPath.root)/agro/exports/terminal" }
        return "\(FarmPath.root)/agro/locations/\(URLEscape.segment(locationID))/exports/terminal"
    }

    static func preview(locationID: String?) async throws -> SeuPreview {
        try await APIClient.shared.get(previewPath(locationID), as: SeuPreview.self)
    }

    enum Pack: Sendable { case seu, terminal }

    /// The zip, saved where the share sheet can hand it on.
    static func download(_ pack: Pack, locationID: String?) async throws -> URL {
        let path = pack == .seu ? seuPath(locationID) : terminalPath(locationID)
        let (data, served) = try await APIClient.shared.getForDocument(path)
        let fallback = pack == .seu ? "agrent-seu.zip" : "agrent-gps.zip"
        return try keep(data, named: served ?? fallback)
    }

    /// Written under Caches/exports, the last pack replacing the one before.
    static func keep(_ data: Data, named name: String) throws -> URL {
        // A zip starts «PK»; anything else is an error page, not a pack.
        guard data.count > 4, data.prefix(2) == Data("PK".utf8) else { throw Failure.notAZip }
        let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("exports")
        try? FileManager.default.removeItem(at: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let safe = name.replacingOccurrences(of: "/", with: "-")
        let url = directory.appendingPathComponent(safe.hasSuffix(".zip") ? safe : safe + ".zip")
        try data.write(to: url, options: .atomic)
        // Every zip lands here: the first of the day plays the fanfare.
        DownloadFanfare.downloaded()
        return url
    }

    enum Failure: Error { case notAZip }
}

/// What the СЕУ pack would hold (agri-saas `SeuExportPreview`).
struct SeuPreview: Decodable, Equatable, Sendable {
    struct Rejected: Decodable, Equatable, Sendable, Identifiable {
        enum Reason: String, LenientDecodable, Sendable {
            case invalidGeometry = "invalid-geometry", tooManyPoints = "too-many-points", other
            static var unknownCase: Self { .other }
        }
        let parcelId: String
        let name: String
        let reason: Reason
        let detail: String?
        var id: String { parcelId }
    }
    let parcels: Int
    let records: Int
    let rejected: [Rejected]

    /// Parcels that go into the СЕУ file.
    var exported: Int { parcels - rejected.count }
    /// Parcels that go into the GPS pack: only an invalid outline is left out.
    var forTerminal: Int { parcels - rejected.filter { $0.reason == .invalidGeometry }.count }
}
