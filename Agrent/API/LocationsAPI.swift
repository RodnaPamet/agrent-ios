import Foundation

enum LocationsAPI {
    private static var base: String { "\(FarmPath.root)/locations" }

    /// A BARE ARRAY, not an envelope. Measured.
    ///
    /// Fields only (`kind=FIELD`): a Location is a block of parcels OR a
    /// silo or warehouse, by `kind`. The owner's words, 2026-10-16 (agri-saas
    /// #1966): «блок» for a group of parcels, «силоз» for a bin, «склад» for
    /// a warehouse. The owner chose fields only for the tab — «Блокове» then,
    /// «Карта» since 2026-11-19 — as on the web, whose silos have a page of
    /// their own. Every caller here is a
    /// field context: the tab, the journal's block filter, the farm record
    /// and the risk picker. The server's `kind` is never null (it defaults to
    /// FIELD), so the filter hides no field.
    static var listPath: String { "\(base)?kind=FIELD" }

    /// The parcels live HERE, not on the location detail: that route returns a
    /// flat row with no `parcels` key at all. The optional-parcels DTO on the
    /// server documents `getLocationWithParcels`, which nothing calls.
    static func parcelsPath(_ locationID: String) -> String {
        "\(base)/\(URLEscape.segment(locationID))/parcels"
    }

    static func decodeList(from data: Data) async throws -> [Location] {
        try await APIClient.shared.decode(data, as: [Location].self)
    }

    static func decodeParcels(from data: Data) async throws -> ParcelsResponse {
        try await APIClient.shared.decode(data, as: ParcelsResponse.self)
    }

    // MARK: - Reference data

    /// Items are the farm's catalogue. Not `?category=` filtered: the
    /// product/fertiliser split is a CLIENT-side negation — see
    /// `InputItem.isFertilizer` — and asking the server for one category
    /// would make the other list impossible to build from the same call.
    static var itemsPath: String { "\(FarmPath.root)/items" }

    /// `measure=RATE` is not optional: 4 units against 20, and the 20
    /// include `kg`, `ha`, `t` and `%`, none of which is a dose rate.
    ///
    /// `Unit` has no write path and the server caches the list for 24h,
    /// so this is effectively static — cached hard on the device through
    /// the ordinary `CachedResource` path.
    static var rateUnitsPath: String { "\(FarmPath.root)/units?measure=RATE" }

    static func decodeItems(from data: Data) async throws -> [InputItem] {
        try await APIClient.shared.decode(data, as: [InputItem].self)
    }

    static func decodeUnits(from data: Data) async throws -> [Unit] {
        try await APIClient.shared.decode(data, as: [Unit].self)
    }

    // MARK: - Writes

    /// Where a block is made: the list's own path, without its query.
    ///
    /// `createLocation` (agri-saas `locations/route.ts`), `{name}` in and the
    /// new row out, 201 and bare — the list's `LocationListItem` shape, with
    /// `kind` FIELD by the column's default, so the new block is one this
    /// app's FIELD-only list shows.
    static var createPath: String { base }

    /// A new block, for the boundary import's «Нов блок» (owner, 2026-12-03,
    /// #712) — the phone's FIRST write that creates a block.
    ///
    /// THE KEY IS THE IMPORT WINDOW'S (agri-saas #3896): the server allows
    /// two blocks of one name, so only the key tells a repeat from a second
    /// block. An import window still makes at most one (`SpatialImportRun`):
    /// a refused create, which made nothing, can be sent again. A create whose
    /// reply was lost may have made one, and the next window has a new key.
    /// The window then says so and the list behind re-reads, so the next
    /// window finds that block. The plan caps how many a farm may have
    /// (`PLAN_LIMIT_EXCEEDED`, counting silos and warehouses too), and a role
    /// that may not write is refused (`WRITE_FORBIDDEN_FOR_ROLE`);
    /// `SpatialImportRun.NotMade` says both.
    static func create(name: String, idempotencyKey: String) async throws -> Location {
        let data = try await APIClient.shared.postReturningData(
            createPath, body: ["name": name], idempotencyKey: idempotencyKey)
        return try await APIClient.shared.decode(data, as: Location.self)
    }

    /// A field operation on one or more parcels.
    ///
    /// SAFE TO RETRY — `field-operation` is one of the four usecases that
    /// honour `Idempotency-Key`, so a replay produces one operation. The
    /// key is minted ONCE by the caller and reused across attempts; a new
    /// key per attempt defeats the dedupe entirely, which is the same rule
    /// `TreatmentAttempt` records.
    /// Where a field operation is posted. Named so the outbox can replay
    /// to the same place without reconstructing it from a literal — and
    /// given the farm, because a queued row goes to the farm it was made on,
    /// not the one open when it is replayed (#179).
    static func operationsPath(_ locationID: String, tenant: String? = FarmPath.openSlug) -> String {
        "\(FarmPath.root(for: tenant))/locations/\(URLEscape.segment(locationID))/operations"
    }

    static func createOperation(
        locationID: String, _ draft: CreateFieldOperation, idempotencyKey: String
    ) async throws -> Data {
        try await APIClient.shared.postReturningData(
            operationsPath(locationID),
            body: draft,
            idempotencyKey: idempotencyKey
        )
    }

    /// One parcel, for the inline crop edit.
    static func parcelPath(locationID: String, parcelID: String) -> String {
        "\(parcelsPath(locationID))/\(URLEscape.segment(parcelID))"
    }

    /// The farmer's own name for a parcel (#667). nil clears it, and the
    /// parcel is called by its number again. The server sanitises and trims;
    /// the field number the ДНЕВНИК prints is not touched.
    static func setDisplayName(
        locationID: String, parcelID: String, displayName: String?
    ) async throws {
        _ = try await APIClient.shared.patchReturningData(
            parcelPath(locationID: locationID, parcelID: parcelID),
            body: ["displayName": displayName]
        )
    }

    /// Inline crop edit from the parcel sheet.
    static func setCropType(
        locationID: String, parcelID: String, cropType: String?
    ) async throws -> Data {
        try await APIClient.shared.patchReturningData(
            parcelPath(locationID: locationID, parcelID: parcelID),
            body: ["cropType": cropType]
        )
    }
}
