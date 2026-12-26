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

    /// The folder the packs are written to — nothing else goes in it.
    static var directory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("exports")
    }

    /// Called when a sheet that made one closes, on its PRESENTER's dismissal
    /// as `FarmRecordAPI.removeGenerated` is; at launch; and when the session
    /// ends. The outlines of a farm's parcels are not the next person's.
    static func removeKept() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Written under `directory`, the last pack replacing the one before, and
    /// readable only while the phone is unlocked — as the ДНЕВНИК's PDF.
    static func keep(_ data: Data, named name: String) throws -> URL {
        // A zip starts «PK»; anything else is an error page, not a pack.
        guard data.count > 4, data.prefix(2) == Data("PK".utf8) else { throw Failure.notAZip }
        removeKept()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let safe = name.replacingOccurrences(of: "/", with: "-")
        let url = directory.appendingPathComponent(safe.hasSuffix(".zip") ? safe : safe + ".zip")
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        // Every zip lands here: the first of the day plays the fanfare.
        DownloadFanfare.downloaded()
        return url
    }

    enum Failure: Error { case notAZip }

    /// Any other file, beside the packs and removed with them. As it came: a
    /// saved document can be of any type.
    static func keepFile(_ data: Data, named name: String) throws -> URL {
        removeKept()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name.replacingOccurrences(of: "/", with: "-"))
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        DownloadFanfare.downloaded()
        return url
    }

    // MARK: Selected physical blocks (agri-saas #3629)

    static var seuBlocksPreviewPath: String { "\(FarmPath.root)/agro/exports/seu/blocks/preview" }
    static var seuBlocksPath: String { "\(FarmPath.root)/agro/exports/seu/blocks" }

    /// The selection as the server takes it: each ФБ's number and the outline
    /// the map drew — in the body, as a document request's.
    struct BlocksBody: Encodable, Equatable {
        struct Block: Encodable, Equatable {
            struct Geometry: Encodable, Equatable {
                let type = "MultiPolygon"
                let coordinates: [[[[Double]]]]
            }
            let id: String
            let geometry: Geometry
        }
        let blocks: [Block]

        init(_ blocks: [OrthoBlock]) {
            self.blocks = blocks.map { Block(id: $0.id, geometry: .init(coordinates: $0.polygons)) }
        }
    }

    static func previewBlocks(_ blocks: [OrthoBlock]) async throws -> SeuPreview {
        try await APIClient.shared.postAllowedToThink(seuBlocksPreviewPath, body: BlocksBody(blocks), as: SeuPreview.self)
    }

    static func downloadBlocks(_ blocks: [OrthoBlock]) async throws -> URL {
        let (data, served) = try await APIClient.shared.postForDocument(seuBlocksPath, body: BlocksBody(blocks))
        return try keep(data, named: served ?? "agrent-seu-fb.zip")
    }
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
