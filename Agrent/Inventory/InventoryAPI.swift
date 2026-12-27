import Foundation

/// The warehouse (#905): the lots, one delivery, a count and a price.
enum InventoryAPI {
    private static var base: String { "\(FarmPath.root)/inventory" }

    /// The server's most per page. Always sent: without it the answer is an
    /// array cut at 200 with nothing to say it was cut.
    static let pageSize = 100

    static func lotsPath(cursor: String? = nil) -> String {
        let first = "\(base)/lots?limit=\(pageSize)"
        guard let cursor, !cursor.isEmpty else { return first }
        return "\(first)&cursor=\(URLEscape.queryValue(cursor))"
    }

    static func lotPath(_ id: String) -> String { "\(base)/lots/\(URLEscape.segment(id))" }
    static func adjustPath(_ id: String) -> String { "\(lotPath(id))/adjust" }
    static var receiptsPath: String { "\(base)/receipts" }
    /// What a treatment would take of a product, before it is saved.
    static func usePreviewPath(_ itemID: String) -> String { "\(productPath(itemID))/use-preview" }

    /// Every unit. `LocationsAPI.rateUnitsPath` is the four dose rates only.
    static var unitsPath: String { "\(FarmPath.root)/units" }

    static func decodeLots(from data: Data) async throws -> InventoryLotsPage {
        try await APIClient.shared.decode(data, as: InventoryLotsPage.self)
    }

    /// One lot as it stands now, never from the cache: a count is a
    /// difference, and a difference from yesterday's figure is wrong.
    static func productPath(_ id: String) -> String { "\(FarmPath.root)/items/\(URLEscape.segment(id))" }

    static func product(_ id: String) async throws -> ProductDetail {
        try await APIClient.shared.decode(
            try await APIClient.shared.data(for: productPath(id)), as: ProductDetail.self)
    }

    /// Only what changed is sent. The same change twice is the same product,
    /// so no key.
    static func update(product id: String, _ patch: ProductEdit.Patch) async throws {
        _ = try await APIClient.shared.patchReturningData(productPath(id), body: patch)
    }

    static func lot(_ id: String) async throws -> InventoryLot {
        try await APIClient.shared.decode(try await APIClient.shared.data(for: lotPath(id)), as: InventoryLot.self)
    }

    /// SAFE TO RETRY with the same key: the server repeats its first answer.
    /// The same key with another body is refused (`IDEMPOTENCY_KEY_REUSED`),
    /// so the key is minted from the body (`CostIdempotencyKey`).
    static func receive(_ delivery: StockReceiptBody, idempotencyKey: String) async throws -> StockReceiptAnswer? {
        let data = try await APIClient.shared.postReturningData(
            receiptsPath, body: delivery, idempotencyKey: idempotencyKey)
        // A 201 IS the delivery saved. An answer that cannot be read costs
        // the figures, never the fact.
        return try? await APIClient.shared.decode(data, as: StockReceiptAnswer.self)
    }

    struct Adjustment: Encodable, Equatable, Sendable {
        let delta: Decimal
        let reason: String
    }

    /// Adds `delta` to the lot, in the lot's unit. Keyed like a delivery.
    static func adjust(_ id: String, _ adjustment: Adjustment, idempotencyKey: String) async throws {
        _ = try await APIClient.shared.postReturningData(
            adjustPath(id), body: adjustment, idempotencyKey: idempotencyKey)
    }

    /// `null` is SENT when the price is taken away: left out, the server
    /// would read it as "nothing to change".
    struct PriceChange: Encodable, Equatable, Sendable {
        let unitCostAmount: Decimal?

        private enum CodingKeys: String, CodingKey { case unitCostAmount }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(unitCostAmount, forKey: .unitCostAmount)
        }
    }

    /// Sets a lot's price. The same value twice is the same lot, so no key.
    static func setPrice(_ id: String, _ price: Decimal?) async throws {
        _ = try await APIClient.shared.patchReturningData(lotPath(id), body: PriceChange(unitCostAmount: price))
    }
}
