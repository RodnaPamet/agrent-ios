import MapKit
import UIKit

/// The orthophoto's tiles, through the farm's own API (`OrthophotoAPI`).
///
/// `canReplaceMapContent`: the photo IS the map here. Apple's imagery under
/// it would show through any tile the server has no photo for, and the two
/// sources disagree about where a field edge is by several metres, which on
/// a map of field edges is the one disagreement that matters.
///
/// With no signal, or no photo for a tile, it draws the schematic's plain
/// ground instead of MapKit's empty grid, so the parcels' and blocks'
/// outlines still read as a map. That is what replaced «Схема»'s offline
/// promise (owner, 2026-10-27).
final class OrthophotoTileOverlay: MKTileOverlay {
    init() {
        super.init(urlTemplate: nil)
        canReplaceMapContent = true
        // The server clamps to 10–19 (agri-saas #2425): the source is 25 cm,
        // so beyond 19 a tile is the same pixels larger, and below 10 one
        // tile fans across the country. Asking outside it would be refused,
        // and a refusal is asked again forever.
        minimumZ = 10
        maximumZ = 19
    }

    override func loadTile(at path: MKTileOverlayPath) async throws -> Data {
        // Signed in and stamped like every other read (`APIClient`), never
        // MapKit's own loader.
        // Kept on the phone once fetched (`OrthoTileCache`): a zoom out and
        // back in is answered here, not by another round of downloads.
        let key = OrthoTileCache.key(z: path.z, x: path.x, y: path.y)
        if let kept = await OrthoTileCache.shared.tile(key) { return kept }
        let data = try await Self.fetchRetrying { try await APIClient.shared.data(for: OrthophotoAPI.tilePath(path)) }
        // A 204 (no year has a photo here) or anything that isn't an image:
        // the ground, for good, as there is nothing to wait for. Only a real
        // photo is kept: the ground is cheap to make again.
        guard !data.isEmpty, UIImage(data: data) != nil else { return Self.groundTile }
        await OrthoTileCache.shared.store(data, for: key)
        return data
    }

    /// The waits before asking again for a tile that failed for a passing
    /// reason (#845; owner, 2026-12-21: a triangle of the map stayed black).
    /// The server lets four tile requests to МЗХ run at once for everyone and
    /// answers «unavailable» to one that waited 10 s, which a zoomed-out view
    /// of 20–40 tiles can reach. MapKit then drew its empty grid there and did
    /// NOT ask again until the map moved — so a busy second left a hole for
    /// good. Two more tries, spaced out, let the queue drain first.
    nonisolated static let retryDelays: [Duration] = [.milliseconds(1_500), .seconds(4)]

    /// One tile, asked for again after `retryDelays` while the failure is a
    /// passing one. Ground for a final answer (no photo, no network); thrown
    /// when the tries run out, so MapKit asks again on the next move rather
    /// than keeping ground for a server that has since recovered.
    static func fetchRetrying(
        delays: [Duration] = retryDelays,
        sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        _ fetch: @Sendable () async throws -> Data
    ) async throws -> Data {
        var waits = delays[...]
        while true {
            do {
                return try await fetch()
            } catch {
                if Self.isFinal(error) { return Self.groundTile }
                guard let wait = waits.popFirst(), !Task.isCancelled else { throw error }
                try await sleep(wait)
            }
        }
    }

    /// Whether a failed tile should be drawn as ground rather than asked for
    /// again: no photo for it, or no network at all.
    static func isFinal(_ error: Error) -> Bool {
        // 404: no photo, or no route yet. 501: the server doesn't implement
        // it at all, which the UI test seam also answers for a tile it has
        // no fixture for. Both are answers, not hiccups.
        if case APIClient.APIError.http(let status, _, _, _, _) = error, status == 404 || status == 501 { return true }
        guard let url = error as? URLError else { return false }
        return [.notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
                .cannotConnectToHost, .dataNotAllowed, .internationalRoamingOff].contains(url.code)
    }

    /// The flat ground, one colour, made once.
    static let groundTile: Data = {
        let size = CGSize(width: 256, height: 256)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor(Palette.Map.ground).setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        return image.pngData() ?? Data()
    }()
}
