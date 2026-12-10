import Foundation

/// Pull the data a field needs BEFORE the field.
///
/// ── The gap this closes, found on a real phone ──
///
/// The parcel sheet of the time (retired, #616) fetched products and rate units in its own
/// `.task`, when the sheet opened. `CachedResource` writes the cache only
/// after a successful fetch. So the catalogue a farmer needs to record a
/// spray was fetched at the exact moment they are least likely to have
/// signal — standing in a field with the sheet already open.
///
/// The offline outbox is worthless without this. A queued spray needs a
/// product chosen, and the picker was empty offline on a phone that had
/// never opened the sheet while online. Recording the work was impossible
/// before queueing it ever came up.
///
/// ── Why locations and parcels are here too ──
///
/// The first version warmed only products and units, on the argument that
/// "locations and parcels are already cached by ordinary navigation — you
/// cannot reach the sheet without passing through the screens that fetch
/// them."
///
/// That assumed a usage pattern rather than covering a case. It is true of
/// somebody who has used the app online for a while. It is false of a
/// fresh install, where signing in and going straight into a field means
/// nothing has ever been fetched — which is exactly what happened on the
/// owner's phone: Локации itself showed nothing, not just the products
/// inside it.
///
/// A farmer's first day is the worst day to discover the app only works
/// once you have already used it.
///
/// ── What is still NOT warmed, and why ──
///
/// Journal, tasks, exchange and prices are READ surfaces. Arriving at one
/// with no signal and no cache shows an empty state, which is
/// disappointing and honest. Arriving at the spray sheet that way makes a
/// record of regulated work impossible to take, which is not — so the
/// write path and everything it depends on is warmed, and the rest is
/// left to pay for itself on first use.
enum OfflinePrefetch {
    /// Fire and forget, on launch and on return to the foreground — the
    /// moments a phone most recently had signal.
    ///
    /// Failures are silent by design. This is opportunistic warming, not a
    /// screen: a farmer who is already offline when it runs gets nothing
    /// from it and must not be told about it.
    ///
    /// Sequential rather than concurrent. On a weak connection six
    /// parallel requests compete for the same scrap of bandwidth and all
    /// of them time out; one at a time, the early ones land.
    static func warm() async {
        // Who is signed in — WAITED FOR, never asked.
        //
        // This was a `/me` of its own, past `CurrentUserStore`, so the cache
        // a cold launch in a field reads its identity from was written even
        // if the launch task's call failed. But it ran at exactly the moments
        // the store asks anyway (launch `load()`, foreground `refresh()`), so
        // it doubled every one of them, and the store's own request writes
        // the same cache entry on a 200. See `CurrentUserStore.settled`.
        //
        // Awaited FIRST, still, for a reason the old call never served: the
        // writes below are keyed on the identity (`CacheScope`), which only
        // the store adopts. Waiting for its answer means a fresh install's
        // catalogue lands under the user it belongs to rather than nowhere.
        let me = await CurrentUserStore.shared.settled()
        let locations = await CachedResource.load(LocationsAPI.listPath) {
            try await LocationsAPI.decodeList(from: $0)
        }
        // Parcels are per-location and the map cannot draw without them.
        for location in locations.value ?? [] {
            _ = await CachedResource.load(LocationsAPI.parcelsPath(location.id)) {
                try await LocationsAPI.decodeParcels(from: $0)
            }
        }
        _ = await CachedResource.load(LocationsAPI.itemsPath) {
            try await LocationsAPI.decodeItems(from: $0)
        }
        _ = await CachedResource.load(LocationsAPI.rateUnitsPath) {
            try await LocationsAPI.decodeUnits(from: $0)
        }
        await warmLibrary()
        await warmTreatmentParcels(for: me)
        await warmOperatorTasks(for: me)
    }

    /// How many of an operator's open tasks are warmed: the ones a day in
    /// the field reaches, not a farm's history.
    static let operatorTaskLimit = 20

    /// An operator's own open tasks, each with what its screen reads (#758,
    /// raised by the Android plan): the task, and its parcels — or, for a
    /// field operation, the job with its lines. A task opened once with
    /// signal was already cached; one never opened showed nothing in a field,
    /// which is where a mechanisator opens it.
    ///
    /// Operators only. Everyone else's tasks are a read surface (see the
    /// docblock above), and an operator's are the work itself.
    private static func warmOperatorTasks(for me: CurrentUser?) async {
        guard me?.isOperator == true else { return }
        let queue = await CachedResource.load(FarmTasksAPI.queuePath) {
            try await FarmTasksAPI.decodeQueue(from: $0)
        }
        for task in Self.tasksToWarm(queue.value ?? []) {
            _ = await CachedResource.load(WorkItemAPI.detailPath(task.id)) {
                try await WorkItemAPI.decodeDetail(from: $0)
            }
            if task.type == .fieldOperation {
                _ = await CachedResource.load(FieldOperationAPI.detailPath(task.id)) {
                    try await FieldOperationAPI.decodeDetail(from: $0)
                }
            } else {
                _ = await CachedResource.load(WorkItemAPI.parcelsPath(task.id)) {
                    try await WorkItemAPI.decodeParcels(from: $0)
                }
            }
        }
    }

    /// The open ones, in the server's order (soonest due first), bounded.
    nonisolated static func tasksToWarm(_ queue: [WorkItemSummary]) -> [WorkItemSummary] {
        Array(queue.filter { !$0.status.isArchived }.prefix(operatorTaskLimit))
    }

    /// «Ново мероприятие»'s step two: the farm's crops and every crop's
    /// parcels (#384).
    ///
    /// Found by the owner offline on 2026-10-21: only a crop opened earlier
    /// with signal had parcels, and every other crop said there was no
    /// connection. `TreatmentPlaceStore` reads each crop's parcels when that
    /// crop is chosen, and the cache is written only by a read that
    /// succeeded. Each is asked for here, one at a time, for the reasons
    /// above. Since #329 an unchanged crop answers 304, so a warm on every
    /// return to the foreground costs a request per crop, not the geometry.
    ///
    /// Not for an operator: `/parcels/by-crop` is outside the MECHANISATOR's
    /// path lockdown (`CurrentUser.isOperator`), so every read would be a
    /// 403. Nor for someone who may not write (`mayWrite`, failing open),
    /// since the form records a treatment.
    /// «Вдъхновение» (#580): the shelf and every book, so a book reads in a
    /// field with no signal (owner: a copy on every phone). Only while the
    /// server has the library on; an ETag makes an unchanged book a 304.
    private static func warmLibrary() async {
        guard await FeatureFlags.shared.isOn(LibraryAPI.flag) else { return }
        guard let books = await CachedResource.load(LibraryAPI.listPath, decode: { try await LibraryAPI.decodeList($0) }).value
        else { return }
        for book in books {
            _ = await CachedResource.load(LibraryAPI.bookPath(book.slug)) { try await LibraryAPI.decodeBook($0) }
        }
    }

    private static func warmTreatmentParcels(for me: CurrentUser?) async {
        guard !(me?.isOperator ?? false), me?.mayWrite ?? true else { return }
        await ParcelsByCropAPI.warm()
    }
}
