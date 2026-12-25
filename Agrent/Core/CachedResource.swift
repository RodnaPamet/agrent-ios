import Foundation

/// Network first, cache as the fallback — the one loading policy every read
/// screen in the app uses.
///
/// The ORDER is the design. Cache-first would render instantly and then flicker
/// when the network answered, and worse, it would show stale data even when
/// fresh data was one round trip away. Network-first costs a spinner on a good
/// connection and pays for it on a bad one, which is the trade a phone in a
/// field wants.
///
/// The decode step is a closure rather than a generic `Decodable` bound
/// because at least one endpoint answers in two shapes — see
/// `JournalAPI.decodeList(from:)`. Handing the closure both the fresh and the
/// cached bytes means cached data goes through exactly the same defensive
/// decode as fresh data, instead of a simpler one that happens to work today.
enum CachedResource {
    /// Cached copy first, network behind it.
    ///
    /// ── Why this reverses the policy above ──
    ///
    /// The header argues network-first is "the trade a phone in a field
    /// wants". A real phone in airplane mode disproved it. Airplane mode
    /// on iOS commonly leaves Wi-Fi ON, so the device holds a link to a
    /// router and believes it has connectivity — there is no fast failure
    /// to fall back from, and every screen waited out the request timeout
    /// before consulting a cache that was populated and correct the whole
    /// time.
    ///
    /// Shortening the timeout only shortens the wait. The wait itself is
    /// the defect: an app that already has the answer should not make
    /// somebody watch a spinner to be told it.
    ///
    /// So: publish the cache the instant it is read, then publish the
    /// network result when it arrives. On a good connection the second
    /// publish lands in well under a second and the first is invisible. On
    /// no connection the first is the whole answer.
    ///
    /// The first publish is marked `.stale` with the time it was fetched.
    /// No screen shows that age any more: the band went on the owner's
    /// instruction (`StateViews.swift`). The state still says it.
    ///
    /// The network result is published even when it FAILS, so a genuine
    /// error still reaches the screen — but only after the cached data has
    /// already been shown, so the failure never costs the reader the
    /// content.
    /// - Parameter showCachedFirst: pass `false` for an EXPLICIT refresh — a
    ///   pull-to-refresh already has content on screen, and re-publishing
    ///   the cached copy under the reader's finger re-renders the list
    ///   mid-gesture for no gain. They asked for fresh; give them fresh or
    ///   an error.
    /// - Parameter keeping: what of the body may be written to disk, for an
    ///   answer that carries more than that — see `load`.
    static func loadShowingCacheFirst<T: Equatable & Sendable>(
        _ pathAndQuery: String,
        showCachedFirst: Bool = true,
        decode: @Sendable (Data) async throws -> T,
        publish: @MainActor @Sendable (LoadState<T>) -> Void,
        keeping: (@Sendable (Data) -> Data?)? = nil
    ) async {
        // No known user, no cache — see `CacheScope`. The network answer is
        // still published, so the screen works; it is just not remembered.
        guard let scope = CacheScope.current(for: pathAndQuery) else {
            await publish(await load(pathAndQuery, decode: decode, keeping: keeping))
            return
        }
        let key = ResponseCache.key(scope: scope, pathAndQuery: pathAndQuery)
        let hit = await ResponseCache.shared.read(key)
        if let hit, showCachedFirst {
            if let value = try? await decode(hit.data) {
                await publish(.loaded(value, .stale(since: hit.fetchedAt)))
            } else {
            }
        }
        let fresh = await load(pathAndQuery, decode: decode, keeping: keeping)
        // A network failure must not replace content already on screen
        // with an error. The cache already answered; the failure is only
        // news if there was nothing to show.
        if case .failed = fresh {
            if await ResponseCache.shared.read(key) == nil { await publish(fresh) }
        } else {
            await publish(fresh)
        }
    }

    /// The copy on the phone alone, or nil. For a list read in pages, which
    /// shows all the pages it kept before asking for the first one again
    /// (`InventoryStore`).
    static func kept<T: Sendable>(
        _ pathAndQuery: String, decode: @Sendable (Data) async throws -> T
    ) async -> (value: T, fetchedAt: Date)? {
        guard let scope = CacheScope.current(for: pathAndQuery),
              let hit = await ResponseCache.shared.read(ResponseCache.key(scope: scope, pathAndQuery: pathAndQuery)),
              let value = try? await decode(hit.data) else { return nil }
        return (value, hit.fetchedAt)
    }

    /// - Parameter conditional: revalidate with the entry's ETag. Off only
    ///   for the second ask after a 304 the entry couldn't answer.
    /// - Parameter keeping: the part of the body that may be written to disk;
    ///   nil from it writes nothing. The entry then holds LESS than the server
    ///   sent, so it carries no ETag and the request sends none: a 304 would
    ///   hand the shortened copy back as if it were the current answer.
    static func load<T: Equatable & Sendable>(
        _ pathAndQuery: String,
        conditional: Bool = true,
        decode: @Sendable (Data) async throws -> T,
        keeping: (@Sendable (Data) -> Data?)? = nil
    ) async -> LoadState<T> {
        // Captured ONCE, before the request. Whoever this request is for is
        // whose cache it reads and writes — not whoever is signed in by the
        // time the response arrives.
        let scope = CacheScope.current(for: pathAndQuery)
        let key = scope.map { ResponseCache.key(scope: $0, pathAndQuery: pathAndQuery) }

        // ── An unchanged list costs a 304, not the list (agrent-ios#329) ──
        //
        // The server answers every list it lets the web keep with an ETag,
        // and a 304 to `If-None-Match` when nothing changed. Before this the
        // phone never asked, so every online open was the whole body again:
        // up to 5000 parcel geometries for one crop in «Нов запис», on the
        // weak connection this cache exists for.
        var tag: String?
        if conditional, keeping == nil, let key { tag = await ResponseCache.shared.etag(key) }

        do {
            let (data, etag) = try await APIClient.shared.conditionalData(for: pathAndQuery, ifNoneMatch: tag)
            // Decode BEFORE writing. A payload we cannot read must never
            // become the thing we later fall back to.
            let value = try await decode(data)
            // ── NOT WRITTEN IF THE SESSION CHANGED UNDER IT ──
            //
            // A request in flight at Изход — `OfflinePrefetch` is detached and
            // outlives every screen — would otherwise land A's bytes AFTER the
            // sign-out purge. They would be under A's key, so B could never
            // read them, but they would be A's data at rest on a phone A has
            // signed out of, which is what the purge is for.
            if let key, CacheScope.current(for: pathAndQuery) == scope {
                if let keeping {
                    if let kept = keeping(data) {
                        await ResponseCache.shared.write(key, kept, scope: scope)
                    } else {
                        await ResponseCache.shared.remove(key)
                    }
                } else {
                    await ResponseCache.shared.write(key, data, etag: etag, scope: scope)
                }
            }
            return .loaded(value, .fresh)
        } catch APIClient.APIError.notModified {
            // Not a failure — the server just told us the cached copy is
            // current. So the cache is served as .fresh, NOT .stale: the age
            // shown to an operator should reflect how current the DATA is,
            // and the server has this second confirmed it is. Its age on disk
            // restarts too, under the same rule as a write.
            if let key, let hit = await ResponseCache.shared.read(key),
               let value = try? await decode(hit.data) {
                if CacheScope.current(for: pathAndQuery) == scope { await ResponseCache.shared.confirm(key) }
                return .loaded(value, .fresh)
            }
            // The tag outlived what it vouched for: the entry is gone, or was
            // written by an older build in a shape this one can't decode.
            // Asked again with the same tag, the server would 304 every time
            // until the list changed, and the screen would show nothing. So
            // the entry goes, and the list is asked for once more, outright.
            if tag != nil {
                if let key { await ResponseCache.shared.remove(key) }
                return await load(pathAndQuery, conditional: false, decode: decode, keeping: keeping)
            }
            // A 304 nobody asked for: a proxy's. Nothing to show.
            return .failed(UserMessage.text(for: APIClient.APIError.notModified))
        } catch {
            guard let key else { return .failed(UserMessage.text(for: error)) }
            // ── A REFUSAL IS NOT "OFFLINE" (#684) ──
            //
            // Every failure used to fall back to the cache, labelled merely
            // stale. That is right for a dead connection and wrong for an
            // answer: a 403 says this person may no longer see it (removed
            // from the farm, a restricted capability), a 404/410 says it no
            // longer exists. Serving the last copy then shows a removed member
            // the farm they lost and a deleted record as if it were current.
            // So the entry goes and the failure is shown. Removing it here is
            // also what lets `loadShowingCacheFirst` replace content it had
            // already published from that entry: it publishes a failure
            // exactly when the cache is empty afterwards.
            if Self.refusesTheCachedCopy(error) {
                await ResponseCache.shared.remove(key)
                return .failed(UserMessage.text(for: error))
            }
            return await fallback(key: key, error: error, decode: decode)
        }
    }

    /// Whether a failed fetch is the SERVER refusing the resource rather than
    /// the network failing to reach it (#684). Only these discard the cached
    /// copy; a transport error, a timeout, a 5xx or a 429 keep serving it,
    /// which is what the cache is for.
    static func refusesTheCachedCopy(_ error: Error) -> Bool {
        guard case APIClient.APIError.http(let status, _, _, _, _) = error else { return false }
        return status == 403 || status == 404 || status == 410
    }

    private static func fallback<T: Equatable & Sendable>(
        key: String,
        error: Error,
        decode: @Sendable (Data) async throws -> T
    ) async -> LoadState<T> {
        guard let hit = await ResponseCache.shared.read(key) else {
            return .failed(UserMessage.text(for: error))
        }
        do {
            let value = try await decode(hit.data)
            return .loaded(value, .stale(since: hit.fetchedAt))
        } catch {
            // Corrupt bytes, a truncated write, or a payload written by an
            // older build whose shape no longer decodes. Discard the entry
            // rather than letting one bad file wedge the screen forever —
            // the next successful fetch repopulates it.
            Log.cache.error("cached payload did not decode, evicting")
            await ResponseCache.shared.remove(key)
            return .failed(UserMessage.text(for: error))
        }
    }
}
