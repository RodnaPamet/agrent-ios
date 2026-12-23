import Foundation
import Observation

@Observable
@MainActor
final class ExchangeListingsStore {
    private(set) var state: LoadState<ExchangeListingPage> = .loading
    private(set) var rows: [ExchangeListing] = []
    private(set) var nextCursor: String?
    private(set) var loadingMore = false
    private(set) var loadMoreError: String?

    /// The filter the board is currently showing.
    var query = ExchangeQuery()

    var hasMore: Bool { nextCursor != nil }

    /// The query the board last asked the server, so the farm section can
    /// ask the directory the same question (`BoardFarmSearch`) — on a
    /// search, a map tap or a clear, not on every keystroke in the field.
    private(set) var lastAsked: ExchangeQuery?

    /// The first-page query that produced the rows ON SCREEN and their
    /// `nextCursor` (#673). Not `query`: that is bound live to the search
    /// field and only asked on submit, so it can hold a term nobody has
    /// searched for yet. Paging must continue the question that was answered.
    private(set) var shownQuery: ExchangeQuery?
    /// How many pages the rows on screen came from.
    @ObservationIgnored private var pagesShown = 1

    /// Борса's live signal, and when it may be acted on (#900).
    @ObservationIgnored let live = LiveRefresh()

    init() {
        live.refresh = { [weak self] in await self?.refreshQuietly() ?? true }
    }

    func load() async {
        if state.value == nil { state = .loading }
        loadMoreError = nil
        let first = query.firstPage
        lastAsked = first

        // ONLY THE UNFILTERED FIRST PAGE IS CACHED, and the reason is the
        // offline case rather than tidiness. `CachedResource` keys on the
        // path, so every search term would mint its own cache entry —
        // meaning an operator offline in a field could open the board and
        // be shown whatever they last searched for, presented as the
        // board. The unfiltered page is the one worth having with no
        // signal; a filtered one is a question that needs an answer.
        if first.isFiltered {
            await loadFiltered(first)
        } else {
            await CachedResource.loadShowingCacheFirst(ExchangeAPI.listingsPath(first)) { data in
                try await ExchangeAPI.decodeListings(from: data)
            } publish: { [weak self] in self?.apply($0, for: first) }
        }
    }

    private func loadFiltered(_ query: ExchangeQuery) async {
        do {
            let data = try await APIClient.shared.data(for: ExchangeAPI.listingsPath(query))
            let page = try await ExchangeAPI.decodeListings(from: data)
            apply(.loaded(page, .fresh), for: query)
        } catch {
            apply(.failed(UserMessage.text(for: error)), for: query)
        }
    }

    private func apply(_ loaded: LoadState<ExchangeListingPage>, for asked: ExchangeQuery) {
        // An answer to a question that is no longer the latest one asked is
        // dropped (#673): change a filter twice quickly and the slower first
        // answer would otherwise land after the second and replace it.
        guard Self.isCurrent(asked: asked, latest: lastAsked) else { return }
        state = loaded
        switch loaded {
        case .loaded(let page, _):
            rows = page.rows
            nextCursor = page.nextCursor
            pagesShown = 1
            shownQuery = asked
        case .failed, .loading:
            rows = []
            nextCursor = nil
            shownQuery = nil
        }
    }

    /// Whether an answer still belongs on screen: it answers the latest
    /// first-page question asked.
    nonisolated static func isCurrent(asked: ExchangeQuery, latest: ExchangeQuery?) -> Bool {
        asked == latest
    }

    /// The request for the page after the one on screen: the question that
    /// produced it, with its cursor — never the live, possibly unsubmitted,
    /// `query` (#673). Nil when there is nothing to continue.
    nonisolated static func nextPage(shown: ExchangeQuery?, cursor: String?) -> ExchangeQuery? {
        guard var next = shown, let cursor else { return nil }
        next.cursor = cursor
        return next
    }

    /// PARITY GAP 2. Never cached — see `load`. A later page is a
    /// continuation of a question, not an answer worth keeping.
    func loadMore() async {
        guard !loadingMore, let shown = shownQuery,
              let next = Self.nextPage(shown: shown, cursor: nextCursor) else { return }
        loadingMore = true
        loadMoreError = nil
        defer { loadingMore = false }

        do {
            let data = try await APIClient.shared.data(for: ExchangeAPI.listingsPath(next))
            let page = try await ExchangeAPI.decodeListings(from: data)
            // A new search replaced the list while this page was in flight:
            // its rows belong to a list that is no longer on screen.
            guard shownQuery == shown, nextCursor == next.cursor else { return }

            // De-duplicated by id: a cursor is positional, and a listing
            // posted between two fetches shifts the window so a row can
            // repeat. Two identical offers on a trading board is not
            // cosmetic — it reads as two sellers.
            var seen = Set(rows.map(\.id))
            rows += page.rows.filter { seen.insert($0.id).inserted }
            nextCursor = page.nextCursor
            pagesShown += 1
        } catch {
            guard shownQuery == shown else { return }
            loadMoreError = UserMessage.text(for: error)
        }
    }

    // MARK: - The live signal (#900)

    /// The list as the server has it now, over the pages on screen.
    struct Reread: Equatable {
        let first: ExchangeListingPage
        let rows: [ExchangeListing]
        let nextCursor: String?
        let pages: Int
    }

    /// Read again everything on screen, for the question that is on screen.
    ///
    /// Every page, not the first alone: a withdrawn offer can be on any of
    /// them, and «Покажи още» pressed twice must not be undone by somebody
    /// else's new listing. It stops at the row the list ended on, or one page
    /// past what was shown, since new offers push the last ones down. A board
    /// showing one page stays one page, whatever was pushed off it.
    ///
    /// Nil when any page fails: half a list is not an answer.
    static func reread(shown: ExchangeQuery, lastRow: String?, pagesShown: Int,
                       fetch: @MainActor (ExchangeQuery) async -> ExchangeListingPage?) async -> Reread? {
        guard let first = await fetch(shown) else { return nil }
        var seen = Set<String>()
        var rows = first.rows.filter { seen.insert($0.id).inserted }
        var cursor = first.nextCursor
        var pages = 1
        while pagesShown > 1, pages <= pagesShown, let next = nextPage(shown: shown, cursor: cursor),
              lastRow.map({ !seen.contains($0) }) ?? false {
            guard let page = await fetch(next) else { return nil }
            rows += page.rows.filter { seen.insert($0.id).inserted }
            cursor = page.nextCursor
            pages += 1
        }
        return Reread(first: first, rows: rows, nextCursor: cursor, pages: pages)
    }

    /// Swap in what changed, with no spinner and no error: a read nobody
    /// asked for says nothing when it fails. False when it was not shown.
    private func refreshQuietly() async -> Bool {
        // Nothing on screen, or a new question is out: its answer is fresh.
        guard let shown = shownQuery, lastAsked == shown else { return true }
        guard !loadingMore else { return false }
        let cursor = nextCursor
        guard let fresh = await Self.reread(shown: shown, lastRow: rows.last?.id, pagesShown: pagesShown,
                                            fetch: Self.freshPage) else { return false }
        // Only over the list it was read for, and only while the reader is
        // still at the top of it.
        guard live.ready, lastAsked == shown, shownQuery == shown,
              nextCursor == cursor, !loadingMore else { return false }
        state = .loaded(fresh.first, .fresh)
        rows = fresh.rows
        nextCursor = fresh.nextCursor
        pagesShown = fresh.pages
        return true
    }

    /// One page from the network, or nil. The unfiltered first page goes
    /// through the cache as `load`'s does, so an unchanged board is a 304.
    private static func freshPage(_ query: ExchangeQuery) async -> ExchangeListingPage? {
        let path = ExchangeAPI.listingsPath(query)
        guard query.cursor == nil, !query.isFiltered else {
            guard let data = try? await APIClient.shared.data(for: path) else { return nil }
            return try? await ExchangeAPI.decodeListings(from: data)
        }
        let answer = await CachedResource.load(path, decode: { try await ExchangeAPI.decodeListings(from: $0) })
        guard case .loaded(let page, .fresh) = answer else { return nil }
        return page
    }

    func clearFilters() async {
        query = ExchangeQuery()
        await load()
    }

    /// An oblast tapped on the map (#417): on if it was off, off if it was on.
    func toggleRegion(_ code: String) async {
        query = query.togglingRegion(code)
        await load()
    }

    /// «Изчисти» on the region summary: the other filters stay.
    func clearRegions() async {
        guard !query.regions.isEmpty else { return }
        query.regions = []
        query.cursor = nil
        await load()
    }
}

/// The seller's own listings, cached WITHOUT the inquiries on them: withdrawing
/// and checking a listing works from a field, other people's messages are read
/// live.
@Observable
@MainActor
final class MyListingsStore {
    private(set) var state: LoadState<[OwnExchangeListing]> = .loading

    /// Борса's live signal, and when it may be acted on (#900).
    @ObservationIgnored let live = LiveRefresh()

    init() {
        live.refresh = { [weak self] in await self?.refreshQuietly() ?? true }
    }

    /// As the board's: no spinner, no error, and never the copy on disk,
    /// which is kept without the inquiries this list shows.
    private func refreshQuietly() async -> Bool {
        guard state.value != nil else { return true }
        let answer = await CachedResource.load(ExchangeAPI.myListingsPath, decode: { data in
            try await ExchangeAPI.decodeMyListings(from: data)
        }, keeping: { data in
            ExchangeAPI.withoutInquiries(data)
        })
        guard case .loaded(_, .fresh) = answer, live.ready else { return false }
        state = answer
        return true
    }

    func load() async {
        if state.value == nil { state = .loading }
        await CachedResource.loadShowingCacheFirst(ExchangeAPI.myListingsPath) { data in
            try await ExchangeAPI.decodeMyListings(from: data)
        } publish: { [weak self] in
            self?.state = $0
        } keeping: { data in
            ExchangeAPI.withoutInquiries(data)
        }
    }
}

/// Read live, like the inbox: an inquiry is a message between two farms, and
/// messaging never touches disk.
@Observable
@MainActor
final class MyInquiriesStore {
    private(set) var state: LoadState<[ExchangeInquiry]> = .loading

    func load() async {
        if state.value == nil { state = .loading }
        let path = ExchangeAPI.inquiriesPath
        // Earlier versions kept this answer; the copy goes on the first read.
        if let scope = CacheScope.current(for: path) {
            await ResponseCache.shared.remove(ResponseCache.key(scope: scope, pathAndQuery: path))
        }
        do {
            let data = try await APIClient.shared.data(for: path)
            state = .loaded(try await ExchangeAPI.decodeInquiries(from: data), .fresh)
        } catch {
            // What is on screen outlives a lost connection, not a refusal.
            guard state.value == nil || CachedResource.refusesTheCachedCopy(error) else { return }
            state = .failed(UserMessage.text(for: error))
        }
    }
}
