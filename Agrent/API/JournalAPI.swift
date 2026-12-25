import Foundation

enum JournalAPI {
    private static var base: String { "\(FarmPath.root)/journal" }

    static var listPath: String { path(cursor: nil) }

    /// One manual entry, for its «Изтрий» (owner, 2026-11-02: "add a swipe
    /// to delete for manual entries after all"). The server ERASES it, with
    /// its quantities, places and files, and keeps no «Кошче» (owner,
    /// 2026-10-24), so the five seconds of «Отмени» are the only way back.
    /// Any writer, as the route's own rule. Never for a row that stands for
    /// a treatment: that is one parcel's entry, and the treatment goes whole
    /// (`TreatmentAPI.abandon`).
    static func entryPath(_ id: String) -> String { "\(base)/\(URLEscape.segment(id))" }

    /// The one diary row an entry folds into, by the id of any of its entries
    /// (#909). An entry that is gone is an empty page, not a 404. Asked for
    /// only by a server that knows `entry`: the one that names the record.
    static func recordPath(_ id: String) -> String { "\(base)?limit=1&entry=\(URLEscape.queryValue(id))" }

    static func deleteEntry(_ id: String) async throws {
        _ = try await APIClient.shared.deleteReturningData(entryPath(id))
    }

    /// The entry is already gone (from the web, or another phone): what was
    /// asked for.
    static func isGone(_ error: Error) -> Bool {
        if case APIClient.APIError.http(404, "JOURNAL_ENTRY_NOT_FOUND"?, _, _, _) = error { return true }
        return false
    }

    /// ── A CURSOR IN A QUERY STRING, and the rule it appears to break ──
    ///
    /// ROADMAP, Phase 0: "any future endpoint passing an id or anything
    /// personal must use a header or a body, never a query parameter",
    /// because CFNetwork writes the full request URL to the unified log
    /// from Apple's own subsystems and the app cannot suppress it.
    ///
    /// A cursor is a record id, so read literally that rule forbids this.
    /// The rule as written draws the wrong line, and this is the place to
    /// say so: **CFNetwork logs the whole URL, PATH INCLUDED.** The tenant
    /// slug is already in every path this app sends. A query parameter is
    /// not more exposed than a path segment; they are the same exposure.
    ///
    /// So the honest rule is "nothing personal in a URL AT ALL" rather than
    /// "nothing in the query". An opaque pagination cursor and a page size
    /// are not personal — they identify a row, not a person, and resolving
    /// one needs the bearer token anyway. A name, an email or an assignee
    /// filter would be, in either position, and those still must go in a
    /// header or a body.
    ///
    /// A filter's values (a type, a crop name, a block id and two instants)
    /// are farm records, not a person, so they go in the query as the web
    /// sends them (#252).
    static func path(cursor: String?) -> String {
        path(filter: JournalFilter(), cursor: cursor)
    }

    /// The unfiltered first page is `?limit=50` exactly, as it always was:
    /// that string is the cache key and the fixture key, and a filter that
    /// adds nothing must not change it.
    static func path(filter: JournalFilter, cursor: String?,
                     now: Date = Date(), calendar: Calendar = .current) -> String {
        var path = "\(base)?limit=50"
        let query = filter.query(now: now, calendar: calendar)
        if !query.isEmpty { path += "&" + query }
        // Percent-encoded by the caller, because `APIClient.url(for:)` takes
        // the query VERBATIM — its header says so, and a cursor is opaque
        // server output that may legitimately contain `+` or `=`.
        if let cursor, !cursor.isEmpty { path += "&cursor=\(URLEscape.queryValue(cursor))" }
        return path
    }

    /// The route returns a paginated envelope when `limit` is present and a
    /// bare array otherwise, so both have to be readable — `listPath` sends
    /// `limit` today, but the cache holds bytes written by whatever the app
    /// asked for at the time.
    ///
    /// Separated from the fetch so that CACHED bytes go through exactly this
    /// decode too. A cache that reads its contents with a simpler decoder than
    /// the network path is a cache that fails only when offline, which is the
    /// worst time to discover it.
    ///
    /// ── The shape is DECIDED, not discovered by failing ──
    ///
    /// This used to be `try envelope` / `catch is DecodingError` / `try bare
    /// array`, and that fallback was too wide in both directions.
    ///
    /// It would have swallowed the loud failure `PagedResponse` exists to
    /// raise: a body with neither `rows` nor `items` throws on purpose, and a
    /// blanket catch turns that back into a second attempt and a confusing
    /// error from the wrong decoder. And a MALFORMED ELEMENT — one entry with
    /// a bad date — was reported as "this is not an envelope", sending the
    /// next person to look at pagination instead of at the entry.
    ///
    /// JSON tells us which it is without guessing: an array starts with `[`.
    static func decodeList(from data: Data) async throws -> JournalSlice {
        let first = data.first { !$0.isJSONWhitespace }
        if first == UInt8(ascii: "[") {
            // The no-`limit` branch: a bare array, and therefore everything
            // there is. No cursor means no "load more", which is correct —
            // there is no more.
            let rows = try await APIClient.shared.decode(data, as: [LogEntry].self)
            return JournalSlice(entries: rows, nextCursor: nil)
        }
        let page = try await APIClient.shared.decode(
            data, as: PagedResponse<LogEntry>.self
        )
        return JournalSlice(entries: page.items, nextCursor: page.nextCursor)
    }
}

/// One page of the journal, plus the way to ask for the next.
///
/// PARITY GAP 6. The list was `?limit=50` with no cursor and no "load
/// more", so a tenant past fifty entries saw a truncated history and
/// NOTHING ON SCREEN SAID SO. That is the worst shape a limit can take:
/// a short list and a complete list look identical, so the operator has
/// no way to know the difference — on the register the ДНЕВНИК PDF is
/// generated from.
struct JournalSlice: Equatable, Sendable {
    let entries: [LogEntry]
    let nextCursor: String?

    var hasMore: Bool { nextCursor != nil }
}

private extension UInt8 {
    /// The four bytes JSON allows between tokens (RFC 8259 §2). Needed
    /// because a payload may be pretty-printed or start with a newline, and
    /// `data.first` would then see whitespace rather than the `[` or `{`
    /// that says which shape this is.
    var isJSONWhitespace: Bool {
        self == 0x20 || self == 0x09 || self == 0x0A || self == 0x0D
    }
}
