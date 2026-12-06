import Foundation
import MapKit
import Observation

// MARK: - The search (#711, owner 2026-12-03)
//
// A block's map searches by cadastral number: the farmer types one number or
// many, the map jumps to the first parcel found, and the target button then
// steps through the rest in the order typed. Clearing the search gives the
// button back to the block's parcels.
//
// Two sources, in this order:
//   1. the farm, every block: cache first, so it works with no signal;
//   2. for a full ЕКАТТЕ.масив.имот the farm does not have, the national
//      cadastre (`CadastreAPI`): online only, never for a MECHANISATOR.
// The farm's answer is shown as soon as it is in: the cadastre can take its
// full 15 seconds on a weak signal, and adds its parcels when it answers.

/// Every block's parcels, for the search: `FarmParcelsStore`'s fan-out, cache
/// first, but READY AS SOON AS EACH BLOCK HAS ANSWERED ONCE.
///
/// `FarmParcelsStore.load()` returns only when every read has also heard from
/// the network, and with a weak signal a read waits out its 15 seconds even
/// though its cached copy was published at once. A search with the answer
/// in the cache must not wait for that. So each block counts as answered on
/// its first publish, the cached copy where there is one, and the network
/// carries on behind it and updates what the next search reads.
@MainActor
@Observable
final class FarmParcelIndex {
    private(set) var blocks: [Location]?
    /// The list of blocks could not be read and was not cached: only the
    /// open block, which the screen has, can be searched.
    private(set) var blocksFailed = false
    /// Each block's parcels, by block id, as they arrive.
    private(set) var parcels: [String: [Parcel]] = [:]
    /// Blocks whose parcels could not be read and were not cached.
    private(set) var failed: Set<String> = []

    @ObservationIgnored private let loadBlocks: FarmParcelsStore.LoadBlocks
    @ObservationIgnored private let loadParcels: FarmParcelsStore.LoadParcels
    /// Every read, started once: the list, then each block it names. Kept
    /// so it runs once however many searches ask, and so a test can wait
    /// for the network's copies (`allRead`).
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var asked: Set<String> = []
    @ObservationIgnored private var waiting: [CheckedContinuation<Void, Never>] = []

    init(
        loadBlocks: @escaping FarmParcelsStore.LoadBlocks = { publish in
            await CachedResource.loadShowingCacheFirst(LocationsAPI.listPath) {
                try await LocationsAPI.decodeList(from: $0)
            } publish: { publish($0) }
        },
        loadParcels: @escaping FarmParcelsStore.LoadParcels = { id, publish in
            await CachedResource.loadShowingCacheFirst(LocationsAPI.parcelsPath(id)) {
                try await LocationsAPI.decodeParcels(from: $0)
            } publish: { publish($0) }
        }
    ) {
        self.loadBlocks = loadBlocks
        self.loadParcels = loadParcels
    }

    /// Every block has answered once, or the list of blocks could not be read.
    var answered: Bool {
        if blocksFailed { return true }
        guard let blocks else { return false }
        return blocks.allSatisfy { parcels[$0.id] != nil || failed.contains($0.id) }
    }

    /// Starts the reads on the first call, and returns once every block has
    /// answered once. Every read publishes at least once, a failure
    /// included (`CachedResource.loadShowingCacheFirst`), so this always
    /// returns, and resumes each waiter exactly once (`wake`). Not cut short
    /// by cancellation: a search that no longer matters is retired by the
    /// store, which never publishes it.
    func ready() async {
        if reading == nil { reading = Task { await self.readAll() } }
        guard !answered else { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    /// Every read has finished, the network's copies included.
    func allRead() async {
        await reading?.value
    }

    /// The farm's parcels to search: the open block's as the screen has
    /// them — a rename shows there first (#667) — then every other block's,
    /// in the blocks' order and by name within each, as `FarmParcelsStore`
    /// lists them.
    func candidates(open block: Location, parcels open: [Parcel]) -> [FarmCandidate] {
        var all = open.map { FarmCandidate(parcel: $0, blockID: block.id, blockName: block.name) }
        for other in blocks ?? [] where other.id != block.id {
            all += (parcels[other.id] ?? [])
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                .map { FarmCandidate(parcel: $0, blockID: other.id, blockName: other.name) }
        }
        return all
    }

    /// Whether some block other than the open one went unsearched.
    func isIncomplete(besides open: String) -> Bool {
        blocksFailed || failed.contains { $0 != open }
    }

    /// The list of blocks, and each block's parcels as soon as a list names
    /// it: the cached list's blocks without waiting for the network's list,
    /// and a block only the network's list adds after it. One group, so the
    /// reads are children of one task, as `FarmParcelsStore`'s are.
    private func readAll() async {
        let (lists, listed) = AsyncStream.makeStream(of: [Location].self)
        await withDiscardingTaskGroup { group in
            group.addTask { await self.readBlocks(into: listed) }
            for await list in lists {
                for block in list where asked.insert(block.id).inserted {
                    group.addTask { await self.readParcels(of: block.id) }
                }
            }
        }
    }

    /// Every list the read publishes, cached and fresh, handed on to
    /// `readAll`; the stream ends with the read, which always ends.
    private func readBlocks(into listed: AsyncStream<[Location]>.Continuation) async {
        await loadBlocks { [weak self] state in
            self?.adopt(state)
            if case .loaded(let list, _) = state { listed.yield(list) }
        }
        listed.finish()
    }

    private func readParcels(of blockID: String) async {
        await loadParcels(blockID) { [weak self] in self?.adopt($0, of: blockID) }
    }

    private func adopt(_ state: LoadState<[Location]>) {
        switch state {
        case .loading:
            return
        case .failed:
            if blocks == nil { blocksFailed = true }
        case .loaded(let list, _):
            blocks = list
            blocksFailed = false
        }
        wake()
    }

    private func adopt(_ state: LoadState<ParcelsResponse>, of blockID: String) {
        switch state {
        case .loading:
            return
        case .failed:
            if parcels[blockID] == nil { failed.insert(blockID) }
        case .loaded(let response, _):
            parcels[blockID] = response.parcels
            failed.remove(blockID)
        }
        wake()
    }

    private func wake() {
        guard answered, !waiting.isEmpty else { return }
        let ready = waiting
        waiting = []
        for continuation in ready { continuation.resume() }
    }
}

// MARK: - What a search found

/// One parcel a search found: the farm's own, in any block, or one from the
/// national cadastre the farm does not have.
struct CadastreResult: Identifiable, Equatable, Sendable {
    enum Source: Equatable, Sendable {
        case farm(FarmCandidate)
        case national(CadastreParcel)
    }

    let source: Source
    /// The typed number that found it.
    let typed: String

    /// Unique across both sources: a parcel's id and a cadastral number
    /// cannot collide.
    var id: String {
        switch source {
        case .farm(let found): "parcel:\(found.parcel.id)"
        case .national(let found): "upi:\(found.upi)"
        }
    }

    var geometry: ParcelGeometry? {
        switch source {
        case .farm(let found): found.parcel.geometry
        case .national(let found): found.geometry
        }
    }

    /// The farm's parcel, when it is one.
    var farmParcel: Parcel? {
        if case .farm(let found) = source { return found.parcel }
        return nil
    }

    var isDrawable: Bool { geometry?.hasDrawableRing == true }

    /// What the map writes on it: the cadastral number where there is one,
    /// else the parcel's own name.
    var label: String {
        switch source {
        // Dotted, as every number on the map is (#731).
        case .farm(let found): found.parcel.cadastralId?.recorded.map(CadastreQuery.dotted) ?? found.parcel.mapTitle
        case .national(let found): found.upi
        }
    }

    /// Under the label in the list: the parcel's name, when the label is a
    /// number, and its block; or that it came from the cadastre.
    ///
    /// «от кадастъра», never «извън стопанството»: the farm is matched by
    /// the numbers it has stored, and an import without the cadastral
    /// columns stores none. The farmer's own field, typed by its number,
    /// comes back from the cadastre too — and is the farm's all the same.
    var place: [String] {
        switch source {
        case .farm(let found):
            [found.parcel.mapTitle == label ? nil : found.parcel.title, found.blockName].compactMap { $0 }
        case .national:
            [CadastreSearchWords.fromCadastre]
        }
    }

    /// Said for it, in the list's order: its number, then what is under it.
    var parts: [String] { [label] + place }

    /// How the map draws it, or nil when it has no outline.
    var found: FoundOutline? {
        guard isDrawable, let geometry else { return nil }
        return .init(id: id, label: label, spoken: CadastreSearchWords.mapLabel(parts),
                     geometry: geometry, isFarms: farmParcel != nil)
    }

    /// Where the camera goes for it.
    var region: MKCoordinateRegion? {
        geometry.flatMap { MKCoordinateRegion(fittingOutlines: [$0]) }
    }
}

/// Why the national cadastre could not be asked, or did not answer.
enum CadastreProblem: Equatable, Sendable {
    /// No connection: the cadastre is searched online only.
    case offline
    /// The cadastre did not answer this time.
    case unavailable
    /// There is no cadastre to ask: none configured, or a server without the
    /// route yet (agri-saas #3307).
    case notOffered
    /// The cadastre of that settlement was still downloading when the store
    /// stopped asking (`CadastreSearchStore.retryBudget`).
    case stillLoading
    /// Anything else, in the words `UserMessage` has for it.
    case failed(String)

    /// The failure a lookup threw, as the screen tells it. A refusal of the
    /// route itself reads as «not available», never as a server fault: until
    /// agri-saas #3307 is live the route is a 404.
    static func from(_ error: any Error) -> CadastreProblem {
        if let url = error as? URLError,
           [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed,
            .internationalRoamingOff].contains(url.code) {
            return .offline
        }
        if case APIClient.APIError.http(let status, _, _, _, _) = error {
            switch status {
            case 403, 404, 405, 501: return .notOffered
            case 502, 503, 504: return .unavailable
            default: break
            }
        }
        return .failed(UserMessage.text(for: error))
    }
}

/// What the national cadastre said for the numbers it was asked about.
struct NationalAnswer: Equatable, Sendable {
    /// False for a MECHANISATOR, who is never sent to the cadastre.
    var asked: Bool
    /// Asked, and the answer is not in yet: its numbers are still checked.
    var pending = false
    /// Each parcel once, in the order the cadastre sent them.
    var parcels: [CadastreParcel] = []
    /// Numbers the cadastre answered for and does not have.
    var notFound: Set<String> = []
    var invalid: Set<String> = []
    /// Numbers the server is still reading the settlement for (`pending`):
    /// checked, not answered, so neither found nor not found yet.
    var waiting: Set<String> = []
    /// The longest `retryAfterSeconds` among the answers: when to ask again.
    var retryAfter: Int?
    /// Why some numbers were not answered for; nil when all were.
    var problem: CadastreProblem?

    /// Not asked: a MECHANISATOR, or nothing to ask.
    static let notAsked = NationalAnswer(asked: false)
    /// Asked, while the farm's answer is already on screen.
    static let asking = NationalAnswer(asked: true, pending: true)

    /// One call's answer, added to those before it. `notFound` counts only
    /// from a cadastre that was there to answer (`CadastreLookup.answered`):
    /// from any other, a number is unchecked, never not found.
    ///
    /// ONE PARCEL, HOWEVER MANY FEATURES. The contract (agri-saas #3307)
    /// sends every feature an id matches, and allows for «a parcel stored as
    /// several rows». Kept as several, each became a result with the same id,
    /// and all but the first were dropped as repeats: the other pieces were
    /// never drawn, and the camera framed one. So the pieces join into one
    /// MultiPolygon — the decoder already reads a Polygon as one — and the
    /// map draws and frames the parcel whole.
    mutating func add(_ lookup: CadastreLookup) {
        join(lookup.parcels)
        invalid.formUnion(lookup.invalid.map(CadastreQuery.compact))
        waiting.formUnion(lookup.pending.map(CadastreQuery.compact))
        if let seconds = lookup.retryAfterSeconds { retryAfter = max(retryAfter ?? 0, seconds) }
        // Since agri-saas #3310 `unavailable` is per SETTLEMENT: one answer
        // can say «not found» for a settlement that was read and nothing for
        // one that failed. The server names a number in `notFound` only after
        // reading its settlement, so from a configured cadastre it is taken
        // whatever the flag; a failed settlement's numbers are in no list and
        // stay unchecked. An older server sent `notFound` empty when it was
        // unavailable, so this reads it the same way.
        if lookup.configured {
            notFound.formUnion(lookup.notFound.map(CadastreQuery.compact))
        }
        if !lookup.answered, problem == nil {
            problem = lookup.configured ? .unavailable : .notOffered
        }
    }

    /// A later round for the numbers that were `waiting`: what it found
    /// joins what was found, and what it still leaves waiting replaces the
    /// waiting list.
    mutating func absorb(_ again: NationalAnswer) {
        join(again.parcels)
        notFound.formUnion(again.notFound)
        invalid.formUnion(again.invalid)
        waiting = again.waiting
        retryAfter = again.retryAfter
        if let problem = again.problem { self.problem = problem }
    }

    /// Each parcel once; pieces of one parcel join into one MultiPolygon.
    private mutating func join(_ pieces: [CadastreParcel]) {
        for piece in pieces {
            guard let at = parcels.firstIndex(where: { $0.upi == piece.upi }) else {
                parcels.append(piece)
                continue
            }
            let whole = parcels[at]
            parcels[at] = CadastreParcel(
                upi: whole.upi, ekatte: whole.ekatte ?? piece.ekatte, usage: whole.usage ?? piece.usage,
                geometry: ParcelGeometry(type: "MultiPolygon",
                                         coordinates: whole.geometry.coordinates + piece.geometry.coordinates))
        }
    }
}

/// Everything one search has to show: the parcels in the typed order, each
/// once, and the numbers that found none, sorted by why.
struct CadastreOutcome: Equatable, Sendable {
    var results: [CadastreResult] = []
    /// Shaped like a cadastral number and not one (`isMalformedNumber`), or
    /// refused as one by the cadastre.
    var invalid: [String] = []
    /// The cadastre answered and does not have them.
    var notFound: [String] = []
    /// Not on the farm, and not for the cadastre: a word, a «Поле №» or a
    /// plain number the farm does not have, or a MECHANISATOR's full number.
    var notInFarm: [String] = []
    /// Not on the farm, and the cadastre did not answer for them.
    var unchecked: [String] = []
    /// Not on the farm, and the cadastre is still being asked.
    var checking: [String] = []
    var problem: CadastreProblem?
    /// Some block other than the open one could not be read.
    var farmIncomplete = false

    /// The results the map can draw and the target button steps through.
    var drawable: [CadastreResult] { results.filter(\.isDrawable) }

    /// Found, but with no outline to draw.
    var withoutOutline: [String] { results.filter { !$0.isDrawable }.map(\.label) }

    /// The farm's answer is in, and the cadastre's is not yet.
    var isChecking: Bool { !checking.isEmpty }

    /// Assembled in the TYPED order. A number found on the farm is the
    /// farm's whatever the cadastre says. A parcel two numbers name counts
    /// once, at the first: the target button finds its place by id
    /// (`ParcelFocus`), and a repeat would trap it.
    init(typed: [String], farm: [String: [FarmCandidate]], national: NationalAnswer, farmIncomplete: Bool) {
        self.farmIncomplete = farmIncomplete
        var found: [CadastreResult] = []
        var claimed = Set<String>()
        for number in typed {
            let hits = farm[number] ?? []
            if !hits.isEmpty {
                found += hits.map { CadastreResult(source: .farm($0), typed: number) }
                continue
            }
            let key = CadastreQuery.compact(number)
            guard CadastreQuery.isCadastralNumber(number) else {
                // «Невалиден номер» and the format only for a number typed
                // wrong. Anything else the farm does not have — a field's
                // number, a name — is simply not on the farm, and a filler
                // word that found nothing is passed over in silence.
                if CadastreQuery.isMalformedNumber(number) {
                    invalid.append(number)
                } else if !CadastreQuery.isFillerWord(number) {
                    notInFarm.append(number)
                }
                continue
            }
            if let parcel = national.parcels.first(where: { $0.upi == key }) {
                claimed.insert(key)
                found.append(CadastreResult(source: .national(parcel), typed: number))
            } else if national.notFound.contains(key) {
                notFound.append(number)
            } else if national.invalid.contains(key) {
                invalid.append(number)
            } else if !national.asked {
                notInFarm.append(number)
            } else if national.pending || national.waiting.contains(key) {
                checking.append(number)
            } else {
                unchecked.append(number)
            }
        }
        // Parcels the cadastre sent under a number spelled otherwise than
        // asked: shown last rather than lost.
        found += national.parcels.filter { !claimed.contains($0.upi) }
            .map { CadastreResult(source: .national($0), typed: $0.upi) }
        results = ParcelFocus.unique(found)
        problem = unchecked.isEmpty ? nil : (national.problem ?? .unavailable)
    }
}

// MARK: - The store

/// One block map's search: what was found, and the reads behind it. Not a
/// singleton and not stored: it lives as long as the map, and the typed
/// numbers live in the map's `@State` — never `@AppStorage`, which outlives
/// a sign-out.
///
/// TWO PARTS, and the first never waits for the second. `search` answers
/// from the farm, cache first, and shows that at once; `checkCadastre` then
/// asks the national cadastre for the full numbers the farm does not have,
/// and adds what it says. A lookup can take the request's whole 15 seconds
/// where Wi-Fi has no internet behind it, and the farm's parcels, known at
/// once, waited out every one of them.
@MainActor
@Observable
final class CadastreSearchStore {
    enum Phase: Equatable { case idle, searching, done }

    private(set) var phase: Phase = .idle
    private(set) var outcome: CadastreOutcome?

    typealias Lookup = @Sendable ([String]) async throws -> CadastreLookup
    /// How long to wait before asking again, from the server's
    /// `retryAfterSeconds`. A parameter so a test does not wait.
    typealias RetryDelay = @Sendable (Int?) -> Duration

    @ObservationIgnored private let index: FarmParcelIndex
    @ObservationIgnored private let lookup: Lookup
    @ObservationIgnored private let retryDelay: RetryDelay
    /// How long one search keeps asking for numbers still `waiting`. A
    /// settlement's archive is a few megabytes; past this the screen says
    /// it is still loading rather than spin on.
    @ObservationIgnored private let retryBudget: Duration
    /// The search that may still publish: a later one, or a clear, retires
    /// any still in flight.
    @ObservationIgnored private var run = 0
    /// What the farm's part left for the cadastre, until the cadastre has
    /// answered for it.
    @ObservationIgnored private var pending: Pending?

    /// The farm's part of one search, kept to build the whole answer from
    /// once the cadastre has spoken.
    private struct Pending {
        let run: Int
        let typed: [String]
        let farm: [String: [FarmCandidate]]
        let farmIncomplete: Bool
        /// The full numbers the farm does not have, in the typed order.
        let ask: [String]
    }

    init(index: FarmParcelIndex = FarmParcelIndex(),
         lookup: @escaping Lookup = { try await CadastreAPI.lookup($0) },
         retryDelay: @escaping RetryDelay = CadastreSearchStore.serverDelay,
         retryBudget: Duration = .seconds(90)) {
        self.index = index
        self.lookup = lookup
        self.retryDelay = retryDelay
        self.retryBudget = retryBudget
    }

    /// The server's `retryAfterSeconds`, held between 2 and 30 seconds; 5
    /// when it gave none.
    @Sendable nonisolated static func serverDelay(_ seconds: Int?) -> Duration {
        .seconds(min(max(seconds ?? 5, 2), 30))
    }

    var results: [CadastreResult] { outcome?.results ?? [] }
    var drawable: [CadastreResult] { outcome?.drawable ?? [] }

    /// The search steers the target button: the farm has answered and found
    /// something the map can show — while the cadastre is still asked, too.
    var isActive: Bool { phase == .done && !drawable.isEmpty }

    /// The farm's answer is on screen, and the cadastre still has numbers to
    /// answer for (`checkCadastre`).
    var isChecking: Bool { phase == .done && outcome?.isChecking == true }

    /// The farm's part: every number in `text`, against every block, from
    /// the cache where there is one. Done, with the full numbers the farm
    /// does not have left `checking` for `checkCadastre` — unless `national`
    /// is false, as for a MECHANISATOR, who is never sent to the cadastre.
    func search(_ text: String, in block: Location, parcels: [Parcel], national: Bool) async {
        run += 1
        let mine = run
        pending = nil
        let typed = CadastreQuery.numbers(in: text)
        guard !typed.isEmpty else {
            clear()
            return
        }
        phase = .searching
        outcome = nil
        await index.ready()
        guard mine == run, !Task.isCancelled else { return }

        let farm = await Self.farmHits(for: typed, in: index.candidates(open: block, parcels: parcels))
        guard mine == run, !Task.isCancelled else { return }

        let ask = national
            ? typed.filter { farm[$0]?.isEmpty != false && CadastreQuery.isCadastralNumber($0) }
            : []
        let incomplete = index.isIncomplete(besides: block.id)
        if !ask.isEmpty {
            pending = Pending(run: mine, typed: typed, farm: farm, farmIncomplete: incomplete, ask: ask)
        }
        outcome = CadastreOutcome(typed: typed, farm: farm, national: ask.isEmpty ? .notAsked : .asking,
                                  farmIncomplete: incomplete)
        phase = .done
    }

    /// The cadastre's part: asks it for the numbers the last search left
    /// `checking`, and puts its parcels in among the farm's, in the typed
    /// order. Does nothing when there is nothing to ask.
    ///
    /// CANCELLED, it publishes nothing and the numbers stay `checking`: the
    /// map left the screen — a parcel's history, another tab — and asks
    /// again when it comes back. Its «error» is then the cancellation, which
    /// must never be said as the cadastre's.
    ///
    /// STILL LOADING (agri-saas #3310): numbers the server answers `pending`
    /// are shown as still checked, with what is already known, and asked
    /// for again — those numbers only — after the server's delay, until they
    /// are answered or `retryBudget` is spent. Then they are unchecked, and
    /// the screen says the settlement is still loading. A cancelled wait
    /// publishes nothing, like a cancelled lookup.
    func checkCadastre() async {
        guard let pending, pending.run == run else { return }
        var answer = await lookUp(pending.ask)
        var waited = Duration.zero
        while !answer.waiting.isEmpty, answer.problem == nil {
            guard pending.run == run, !Task.isCancelled else { return }
            outcome = CadastreOutcome(typed: pending.typed, farm: pending.farm, national: answer,
                                      farmIncomplete: pending.farmIncomplete)
            let delay = retryDelay(answer.retryAfter)
            guard waited + delay <= retryBudget else { break }
            do { try await Task.sleep(for: delay) } catch { return }
            waited += delay
            guard pending.run == run, !Task.isCancelled else { return }
            let again = pending.ask.filter { answer.waiting.contains(CadastreQuery.compact($0)) }
            answer.absorb(await lookUp(again))
        }
        guard pending.run == run, !Task.isCancelled else { return }
        if !answer.waiting.isEmpty {
            // Asked long enough: the rest are unchecked, and say why.
            answer.waiting = []
            if answer.problem == nil { answer.problem = .stillLoading }
        }
        self.pending = nil
        outcome = CadastreOutcome(typed: pending.typed, farm: pending.farm, national: answer,
                                  farmIncomplete: pending.farmIncomplete)
    }

    func clear() {
        run += 1
        pending = nil
        phase = .idle
        outcome = nil
    }

    /// The farm's hits, matched OFF THE MAIN ACTOR: a pasted list against a
    /// farm of thousands of parcels is real work, and the map keeps moving
    /// meanwhile. `@concurrent` says so outright — a plain nonisolated async
    /// function runs on its caller's actor under Swift 6.2's default — and
    /// keeps the call structured, cancelled and prioritised with the search.
    @concurrent
    private nonisolated static func farmHits(for typed: [String],
                                             in candidates: [FarmCandidate]) async -> [String: [FarmCandidate]] {
        CadastreQuery.farmHits(for: typed, in: candidates)
    }

    /// The cadastre, `CadastreAPI.maxNumbers` at a time, one call after
    /// another. A failed call leaves its numbers and the rest unchecked, and
    /// says why; the answers before it stand.
    private func lookUp(_ numbers: [String]) async -> NationalAnswer {
        var answer = NationalAnswer(asked: true)
        var start = numbers.startIndex
        while start < numbers.endIndex {
            let end = min(start + CadastreAPI.maxNumbers, numbers.endIndex)
            do {
                answer.add(try await lookup(Array(numbers[start..<end])))
            } catch {
                answer.problem = CadastreProblem.from(error)
                return answer
            }
            start = end
        }
        return answer
    }
}

// MARK: - The words

/// What the search says, in plain Bulgarian: short sentences, the farmer's
/// own words (owner, 2026-11-13).
enum CadastreSearchWords {
    static let open = "Търсене по номер"
    static let openHint = "Търси парцели по кадастрален номер, номер на поле или име"
    static let close = "Затвори"
    static let closeSpoken = "Затвори търсенето"
    static let field = "Номер на парцел"
    /// Short enough for one line beside «Затвори» (owner, 2026-12-06, #731):
    /// «Кадастрален № или № на поле» wrapped, made the bar two lines tall
    /// and left its text off-centre. The open button's hint still names
    /// everything a search takes.
    static let prompt = "№ на парцел"
    static let header = "Търсене"
    static let searching = "Търсене…"
    static let fromCadastre = "от кадастъра"
    static let noOutline = "без очертание"
    static let showOnMap = "Показва го на картата"
    /// The hint after an invalid number.
    static let format = "Кадастралният номер има вида ЕКАТТЕ.масив.имот."

    /// What VoiceOver says for a result's label on the map.
    static func mapLabel(_ parts: [String]) -> String {
        A11y.sentence(["Намерен: " + (parts.first ?? "")] + parts.dropFirst().map(Optional.some))
    }

    /// The first line: how many were found, and how to step through them.
    /// None while nothing is found yet and the cadastre is still asked:
    /// «Няма намерени» would be said too soon.
    static func summary(_ outcome: CadastreOutcome) -> String? {
        let count = outcome.results.count
        guard count > 0 else { return outcome.isChecking ? nil : "Няма намерени парцели." }
        let found = count == 1 ? "Намерен е 1 парцел." : "Намерени са \(count) парцела."
        return outcome.drawable.count > 1 ? found + " Бутонът долу вдясно ги показва един по един." : found
    }

    /// While the cadastre is asked: the numbers that wait for it.
    static func checking(_ numbers: [String]) -> String {
        listed(numbers, one: "Търси се в кадастъра", many: "Търсят се в кадастъра")
    }

    /// Every number that found nothing, by why; then what limits the answer.
    static func notes(_ outcome: CadastreOutcome) -> [String] {
        var notes: [String] = []
        if !outcome.invalid.isEmpty {
            notes.append(listed(outcome.invalid, one: "Невалиден номер", many: "Невалидни номера") + " " + format)
        }
        if !outcome.notFound.isEmpty {
            notes.append(listed(outcome.notFound, one: "Не е намерен", many: "Не са намерени"))
        }
        if !outcome.notInFarm.isEmpty {
            notes.append(listed(outcome.notInFarm, one: "Не е намерен в стопанството",
                                many: "Не са намерени в стопанството"))
        }
        if !outcome.unchecked.isEmpty {
            notes.append(reason(outcome.problem ?? .unavailable) + " "
                         + listed(outcome.unchecked, one: "Не е проверен", many: "Не са проверени"))
        }
        if !outcome.withoutOutline.isEmpty {
            notes.append("Без очертание на картата: \(outcome.withoutOutline.joined(separator: ", ")).")
        }
        if outcome.farmIncomplete {
            notes.append("Някои блокове не се заредиха, затова търсенето в стопанството може да е непълно.")
        }
        return notes
    }

    /// Why the cadastre was not heard on. Never «не е намерен»: the parcel
    /// may well exist.
    static func reason(_ problem: CadastreProblem) -> String {
        switch problem {
        case .offline: "Няма интернет връзка, а кадастърът се търси само онлайн."
        case .unavailable: "Кадастърът не отговаря в момента. Опитайте пак по-късно."
        case .notOffered: "Търсенето в кадастъра не е достъпно в момента."
        case .stillLoading: "Кадастърът на това населено място още се изтегля. Опитайте пак след минута."
        case .failed(let said): said
        }
    }

    private static func listed(_ numbers: [String], one: String, many: String) -> String {
        "\(numbers.count == 1 ? one : many): \(numbers.joined(separator: ", "))."
    }
}
