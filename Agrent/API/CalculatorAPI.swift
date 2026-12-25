import Foundation

enum CalculatorAPI {
    /// No query parameters. `getGrainNetWorth` takes `seasonId` optionally and
    /// both the API route and the web page pass none, so the native client
    /// passing one would diverge from the web for the same farm. It also keeps
    /// the request clear of the unified log: CFNetwork writes full request
    /// URLs, query included, and the app cannot suppress that.
    static var path: String { "\(FarmPath.root)/grain/calculator" }

    static func decode(from data: Data) async throws -> CalculatorPayload {
        try await APIClient.shared.decode(data, as: CalculatorPayload.self)
    }
}

enum CostsAPI {
    private static var base: String { "\(FarmPath.root)/grain/costs" }

    /// `{ rows, totalCount, truncated }` — a FIFTH envelope variant in this
    /// API, measured, and documented now with both counts required
    /// (agrent-ios#182). `PagedResponse` reads `rows` and would ignore
    /// `totalCount`, which is correct but lossy. The counts are still read as
    /// optional: a missing count costs the «Показани N от M» line, never the
    /// list itself.
    static var listPath: String { base }

    static func entryPath(_ id: String) -> String { "\(base)/\(URLEscape.segment(id))" }

    /// A «Разходи» row swiped away (#481): a soft delete for anyone who may
    /// write, answering `{ id }`. NOT EXERCISED from dev, CI or A11yShots:
    /// it moves every figure on the farm's calculator.
    static func delete(_ id: String) async throws {
        _ = try await APIClient.shared.deleteReturningData(entryPath(id))
        UsageEvents.note(.costDeleted)
    }

    static func entry(_ id: String) async throws -> CostEntry {
        try await APIClient.shared.decode(try await APIClient.shared.data(for: entryPath(id)), as: CostEntry.self)
    }

    /// Only what changed is sent, so the crop, the parcels and the invoice an
    /// expense is tied to stay as they are. The same change twice is the same
    /// expense, so no key. NOT EXERCISED from dev, CI or A11yShots.
    static func update(_ id: String, _ patch: CostEdit.Patch) async throws {
        _ = try await APIClient.shared.patchReturningData(entryPath(id), body: patch)
    }

    /// Already gone: deleted from the web or another phone.
    static func isGone(_ error: Error) -> Bool {
        if case APIClient.APIError.http(404, "COST_ENTRY_NOT_FOUND"?, _, _, _) = error { return true }
        return false
    }

    /// The farm's last overhead figures, for the «Общи» sheet's prefill
    /// (#245, agri-saas #1523). See `OverheadDefaults`.
    static var defaultsPath: String { "\(base)/defaults" }

    static func loadDefaults() async throws -> OverheadDefaults {
        let data = try await APIClient.shared.data(for: defaultsPath)
        return try await APIClient.shared.decode(data, as: OverheadDefaults.self)
    }

    /// One crop's last «Култура» sheet (#245, agri-saas #1611): the same
    /// route, with the crop named. A crop the server's vocabulary does not
    /// cover is a 400 `UNKNOWN_COMMODITY`, never an empty sheet.
    static func cropDefaultsPath(_ commodity: String) -> String {
        "\(defaultsPath)?commodity=\(URLEscape.queryValue(commodity))"
    }

    static func loadCropDefaults(_ commodity: String) async throws -> CropCostDefaults {
        let data = try await APIClient.shared.data(for: cropDefaultsPath(commodity))
        return try await APIClient.shared.decode(data, as: CropCostDefaults.self)
    }

    /// The machine register's straight-line depreciation (agri-saas
    /// `GET /costs/machinery`, documented in #1506) — the figure «Амортизация»
    /// is offered. Not under `/grain`: the register is the farm's, not the
    /// calculator's.
    static var machineryPath: String { "\(FarmPath.root)/costs/machinery" }

    static func loadMachinery() async throws -> MachineryDepreciation {
        let data = try await APIClient.shared.data(for: machineryPath)
        return try await APIClient.shared.decode(data, as: MachineryDepreciation.self)
    }

    static func decodeList(from data: Data) async throws -> CostPage {
        struct Envelope: Decodable {
            let rows: [CostEntry]
            let totalCount: Int?
            let truncated: Bool?
        }
        let e = try await APIClient.shared.decode(data, as: Envelope.self)
        return CostPage(
            items: e.rows, totalCount: e.totalCount, truncated: e.truncated ?? false
        )
    }

    /// ── THIS ROUTE HONOURS IDEMPOTENCY, AND THIS CLIENT NOW USES IT. ──
    ///
    /// The chain rather than the conclusion, traced in agri-saas source by
    /// the server session at my request, after the generated spec turned out
    /// to be SILENT on grain while emphatic about six other writes:
    ///
    ///     route reads `Idempotency-Key`
    ///       → passes it to `createCostEntry`
    ///       → usecase pre-checks `findByClientMutationId`
    ///       → plus a P2002 race backstop
    ///       → `clientMutationId` column, unique index
    ///
    /// `POST /grain/costs` and `POST /grain/yield-records` honour it today.
    /// `POST /grain/contracts` does NOT. Two yes, one no — not "grain" as a
    /// group, and generalising to the area is exactly how this comment came
    /// to be wrong before (#71, then again #73).
    ///
    /// Worth knowing how the wrong answer was produced, because it looked
    /// like evidence: a `grep -l "Idempotency-Key"` over the route files.
    /// That matches a file which merely MENTIONS the header — including one
    /// whose comment says it is ignored. A grep that cannot tell a use from a
    /// denial of use.
    ///
    /// ── So why is a key sent now? ──
    ///
    /// Because the caller can finally mint one that is safe to send. The
    /// hazard was never the header, it was reuse: send the SAME key after the
    /// operator corrects the amount and the server returns the ORIGINAL row,
    /// so the correction is silently dropped and the books keep the wrong
    /// figure. The owner decided on 2026-09-25 how to resolve that — a key
    /// per draft, RE-MINTED whenever the draft's content changes.
    ///
    /// `CostIdempotencyKey` is that key, and its header carries the full
    /// reasoning, including why the value is UUID-shaped. The rule for anyone
    /// calling this function: the key must be a function of the CONTENT being
    /// written. Never a fresh UUID per attempt (that defeats the dedupe
    /// entirely, which is what `ItemCatalogue.create` and
    /// `FarmRiskAPI.createLead` still do), and never a key held across a
    /// content change (that drops the change).
    ///
    /// Three consequences, all still deliberate:
    ///
    /// 1. **ONE path replays this automatically, and it is the one the key
    ///    actually protects.** `APIClient.send` retries the POST on a 401:
    ///    it refreshes the token and calls `perform` a second time with the
    ///    SAME body and the SAME `Idempotency-Key`. An access token expiring
    ///    between the tap and the write is ordinary, so this is not a corner
    ///    — it is the commonest way the same key reaches the server twice,
    ///    and before today it was the commonest way the books gained a
    ///    duplicate row.
    ///
    ///    This comment said "nothing retries this automatically — not the
    ///    caller, not a queue, not a pull-to-refresh" and was wrong for the
    ///    same reason three earlier versions of it were wrong: it described
    ///    the caller's intent instead of reading `send`. A reader who
    ///    believed it could move the 401 replay, or simplify the key away,
    ///    without knowing either touches the other.
    ///
    ///    Nothing ELSE retries: no queue, no pull-to-refresh, no button. The
    ///    key makes a retry safe; it does not make one exist, and the owner
    ///    chose the key without adding one. `setTaskStatus`'s design must NOT
    ///    be carried across — it is safe there because the server compares
    ///    STATE, and a create has no prior state to compare with.
    /// 2. **A transport failure is reported as UNKNOWN, not as "not
    ///    saved".** After a timeout the app genuinely does not know whether
    ///    the row exists, and telling an operator it failed invites them to
    ///    enter it again by hand — which, typed afresh into a NEW sheet, is a
    ///    new nonce and therefore a new key, and writes a second row.
    /// 3. **The key does not license an outbox here.** A replay would be
    ///    deduped correctly, but nothing has been built to decide what a
    ///    queued cost means once the operator has moved on, and the queue
    ///    carries field operations only.
    static func create(
        _ entry: CreateCostEntry, idempotencyKey: String
    ) async throws -> Data {
        let data = try await APIClient.shared.postReturningData(
            base, body: entry, idempotencyKey: idempotencyKey
        )
        UsageEvents.note(.costSaved)
        return data
    }

    // MARK: - A whole sheet

    /// `POST /grain/costs/batch` (agri-saas #1604): up to 25 lines, each the
    /// single-create body, in ONE transaction. Every line is checked before
    /// anything is written, so one bad line refuses the whole sheet — there
    /// is no half-saved sheet for the screen to explain (#260).
    static var batchPath: String { "\(base)/batch" }

    /// `POST /grain/costs/invoice-scan` (#482, agri-saas): an invoice read
    /// into proposed lines. It saves nothing.
    static var invoiceScanPath: String { "\(base)/invoice-scan" }

    /// The request body, and also what the sheet's key is minted from: every
    /// line, in order, so changing any of them is a new write.
    struct Sheet: Encodable, Sendable {
        let lines: [CreateCostEntry]
    }

    /// `idempotencyKey` is the SHEET's: `CostIdempotencyKey.mint` over
    /// `sheet`, under the sheet's nonce. The server derives a key per line
    /// from it and a replay returns the original rows; nothing here builds or
    /// reads those per-line keys. Everything said on `create` about the 401
    /// replay, an unknown answer and the absence of an outbox holds for the
    /// sheet as a whole.
    static func createSheet(
        _ sheet: Sheet, idempotencyKey: String
    ) async throws -> Data {
        let data = try await APIClient.shared.postReturningData(
            batchPath, body: sheet, idempotencyKey: idempotencyKey
        )
        UsageEvents.note(.costSaved)
        return data
    }
}

extension CostsAPI {
    /// «Нулирай» (#610, owner 2026-11-15): every cost of the farm, in one
    /// call (agri-saas #3071). OWNER or ADMIN, else 403
    /// `ADMIN_FORBIDDEN_FOR_ROLE`. A soft delete, atomic; invoice files stay.
    /// No body, no query.
    ///
    /// `deleted` is what THIS call removed. A repeat answers 0, so a retry is
    /// harmless, and a count lower than the question said means somebody
    /// else deleted some in between, which is not an error.
    ///
    /// NOT EXERCISED from dev, CI or A11yShots: it empties the farm's books.
    static func deleteAll() async throws -> Int {
        struct Answer: Decodable { let deleted: Int }
        let data = try await APIClient.shared.deleteReturningData(listPath)
        return try await APIClient.shared.decode(data, as: Answer.self).deleted
    }
}
