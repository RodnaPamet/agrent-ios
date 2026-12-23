import Foundation

enum AdminAPI {
    private static var base: String { "\(FarmPath.root)/admin" }

    /// A BARE ARRAY, measured — not an envelope, and not paged.
    static var membersPath: String { "\(base)/members" }

    /// The same route with a view parameter. Empty on this tenant, so the
    /// element shape is the members shape by assertion rather than by
    /// observation — noted because that is exactly the assumption that has
    /// cost this app a screen before.
    static var invitesPath: String { "\(base)/members?view=invites" }

    static var farmProfilePath: String { "\(base)/farm-profile" }
    static var farmEikPath: String { "\(base)/farm-profile/eik" }

    /// NOT under `/members`, which is the thing the roadmap got wrong and
    /// would have cost a 404 on the one action this screen exists for.
    static var invitePath: String { "\(base)/invites" }

    static func deactivatePath(_ membershipID: String) -> String {
        "\(base)/members/\(URLEscape.segment(membershipID))/deactivate"
    }

    static func reactivatePath(_ membershipID: String) -> String {
        "\(base)/members/\(URLEscape.segment(membershipID))/reactivate"
    }

    static func decodeMembers(from data: Data) async throws -> [Membership] {
        try await APIClient.shared.decode(data, as: [Membership].self)
    }

    /// The pending invitations (#365). A row that can't be read is left out
    /// rather than failing the list, as members aren't: an invitation is
    /// shown for information, and one bad row mustn't hide the rest.
    static func decodeInvites(from data: Data) async throws -> [PendingInvite] {
        struct Lossy: Decodable, Sendable {
            let invite: PendingInvite?
            init(from decoder: any Decoder) throws { invite = try? PendingInvite(from: decoder) }
        }
        return try await APIClient.shared.decode(data, as: [Lossy].self).compactMap(\.invite)
    }

    static func decodeFarmProfile(from data: Data) async throws -> FarmProfile {
        try await APIClient.shared.decode(data, as: FarmProfile.self)
    }

    /// Whether a refusal is "you are not allowed here" rather than a fault.
    ///
    /// These routes use `requirePermission('admin.members')`, so a READER
    /// gets a 403 — and that is a REAL STATE with real accounts behind it,
    /// not an error. An empty list would read as "this farm has no
    /// members", which is a false statement about the farm rather than a
    /// true one about the reader.
    static func isForbidden(_ error: Error) -> Bool {
        guard case APIClient.APIError.http(let status, _, _, _, _) = error else { return false }
        return status == 403
    }

    // MARK: - Writes

    /// Invite somebody. `{ email, role }` — nothing else.
    ///
    /// ── SAFE TO RETRY, and the reason is a natural key rather than a
    ///    header ──
    ///
    /// The route honours no `Idempotency-Key`, but there is a
    /// `@@unique([tenantId, email])` and the usecase writes THROUGH it:
    /// re-inviting an address with a pending invite UPSERTS rather than
    /// erroring or creating a second. So a replay produces one row and the
    /// only cost is a second email to a colleague.
    ///
    /// That is stronger than a header, because it holds against a client
    /// that never sends one — the same argument the inquiry route made from
    /// its own unique constraint (one inquiry per tenant per listing).
    ///
    /// An address that is ALREADY an active member is a 400 with English
    /// prose and the generic code, so it surfaces through the status
    /// sentence rather than as itself. Worth knowing when the message on
    /// screen is vaguer than the situation.
    static func invite(email: String, role: MembershipRole) async throws -> Data {
        try await APIClient.shared.postReturningData(
            invitePath,
            body: Invite(email: email, role: role.rawValue),
            idempotencyKey: nil
        )
    }

    private struct Invite: Encodable { let email: String; let role: String }

    /// Deactivate or reactivate. **NO BODY** — the membership id in the
    /// path is the whole request.
    ///
    /// ── DO NOT RETRY, and the reason is sharper than "it is a write" ──
    ///
    /// The lookup filters `status: 'ACTIVE'`. So once the first call
    /// succeeds the row no longer matches, and a replay returns **404
    /// "Membership not found or not active"** — a SUCCESSFUL WRITE WHOSE
    /// RETRY REPORTS FAILURE.
    ///
    /// MEASURED against production on 2026-09-22, on one account the owner
    /// named, as a full round trip:
    ///
    ///     deactivate  → 200, status becomes DEACTIVATED
    ///     replay      → 404 NOT_FOUND "Membership not found or not active."
    ///     reactivate  → 200, status back to ACTIVE
    ///
    /// So this is first-hand rather than relayed. The 404 also carries the
    /// generic `NOT_FOUND`, which the app would render as "Търсеното не
    /// беше намерено" — a confusing sentence for a write that worked, and
    /// one more reason nothing here retries.
    ///
    /// That is the already-applied problem wearing a 404 instead of a 400,
    /// and it is exactly the #921 shape: the operator is told their action
    /// did not land when it already has. `setTaskStatus` solved it
    /// server-side by comparing state; this route has not, and is
    /// documented rather than fixed.
    ///
    /// So a timeout here is never re-sent. The caller RE-READS the member
    /// list, which is the authority on whether it landed — the list can
    /// answer the question the retry cannot.
    static func setActive(_ membershipID: String, active: Bool) async throws -> Data {
        try await APIClient.shared.postReturningData(
            active ? reactivatePath(membershipID) : deactivatePath(membershipID),
            body: EmptyBody(),
            idempotencyKey: nil
        )
    }

    private struct EmptyBody: Encodable {}

    /// Save the farm profile. `PUT /admin/farm-profile`, `admin.manage`
    /// (OWNER and ADMIN), returning the stored profile AFTER normalisation —
    /// with the NEW `version`, so the next save needs no re-GET.
    ///
    /// MERGE SEMANTICS since agri-saas#1176/#1181: an absent key is left
    /// alone and an explicit null clears. `FarmProfileUpdate` encodes every
    /// writable key — twelve, correct either way, and it does not depend on
    /// which server build answers. NEVER `eik`: the route refuses any body
    /// that would change it with FARM_PROFILE_EIK_NOT_EDITABLE (agri-saas#1352), and
    /// absent leaves the stored ЕИК alone. Build it with
    /// `FarmProfileUpdate.build`.
    ///
    /// `If-Match: <body.expectedVersion>` (agri-saas#1184) — the version the
    /// draft was built from, carried ON the body so it cannot be mixed up
    /// with a newer version a refresh behind the sheet loaded. A stale one is
    /// a 409 STALE_DATA → `APIError.conflict`, never a save. nil (a server
    /// that reported no version) sends no header: unguarded, last-write-wins,
    /// which the route documents as supported.
    ///
    /// No idempotency key: a whole-object PUT is idempotent by construction
    /// (`APIClient.put`). A replay of a save that LANDED is a 409 now — the
    /// version moved — which is the honest answer: reload and look.
    ///
    /// The path carries the tenant and nothing else. ЕГН, ЕИК and УРН travel
    /// in the BODY only — never a query string, which a proxy log would keep.
    static func saveFarmProfile(_ body: FarmProfileUpdate) async throws -> FarmProfile {
        try await APIClient.shared.put(farmProfilePath, body: body,
                                       ifMatch: body.expectedVersion, as: FarmProfile.self)
    }

    /// The ЕИК of a farm that has none (agri-saas #3874), once: afterwards only
    /// staff change it. In the BODY only, as what is typed may be an ЕГН.
    /// NOT FIRED against production.
    static func submitFarmEik(_ eik: String) async throws {
        _ = try await APIClient.shared.postReturningData(farmEikPath, body: ["eik": eik], idempotencyKey: nil)
    }

    /// Re-read the profile. For the editor's reload after a 409.
    static func fetchFarmProfile() async throws -> FarmProfile {
        let data = try await APIClient.shared.data(for: farmProfilePath)
        return try await decodeFarmProfile(from: data)
    }
}
