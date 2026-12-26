import Foundation
import Observation

/// A file chosen for a boundary import, read and checked before anything is
/// sent (`SpatialImportFormat.refusal`).
struct SpatialImportFile: Equatable, Sendable {
    let name: String
    let bytes: Data
    let format: SpatialImportFormat
}

/// One boundary import, from «Импортирай» to the job's last word: the block
/// first when it is new, then the upload, then the poll.
///
/// ── Out of the sheet, so the order of the writes can be held ──
///
/// «Нов блок» makes the import two writes, and their order is the point: the
/// block is made ONCE, before the upload, and a refusal of the block stops
/// everything after it. The network is three injected closures that default
/// to the real API, as `NewsStore`'s are, so the tests drive the whole run
/// with closures that record what would have been sent. NOTHING IN THE TESTS
/// SENDS A WRITE — there is no URLProtocol seam in `Tests/`, and none is
/// needed above the wire.
///
/// ── One window, one block at most ──
///
/// `start` does nothing unless the run is choosing, so a second tap on
/// «Импортирай» before the first one's phase moved cannot make a second
/// block. A block that was certainly NOT made — refused, or never sent —
/// leaves nothing to find, so the run goes back to choosing with the reason
/// (`notMade`), and the farmer picks again with the file still chosen. Every
/// other failure ends the run: the window offers «Отказ», and a new window
/// is a new run. The block a failed run made is kept (`createdBlock`) and
/// said, so the farmer chooses it next time rather than making another.
///
/// ── A create with no answer ──
///
/// The server allows two blocks of one name, and this run's `Idempotency-Key`
/// (agri-saas #3896) ends with the window. So a create whose reply was lost,
/// such as a timeout on a field connection, may have made a block the phone
/// never heard of. The
/// run says so (`unconfirmedBlock`) and calls `changed` all the same, so the
/// list behind re-reads, and «Карта» reads it again as the window closes. A
/// block that was made then appears, and the next window chooses it (a
/// farm's only block) or points out its name («Вече има блок «…»»). That is
/// as far as the phone can go: a second block can still be made if both
/// reads fail too.
@Observable
@MainActor
final class SpatialImportRun {
    enum Phase: Equatable {
        case choosing
        /// «Нов блок»: `POST /locations` is on the wire.
        case creatingBlock
        case uploading
        /// Polling. The 202 is not an import — nothing has changed on the
        /// server when it returns, so the map must not be refreshed on it.
        case working(jobId: String, stage: ImportJobStage)
        /// Carries what the reconciliation DID, when the envelope said.
        /// Optional rather than required: the counts are a summary, and a
        /// finished import with no summary is still a finished import.
        case done(SpatialImportDetails?)
        /// The file leaves out parcels this block has, as a file for another
        /// block does (agri-saas #3973). NOTHING was changed: the farmer is
        /// asked, and `goOn` sends the file again.
        case leavesOut(String)
        case failed(String)
    }

    /// Where the parcels go, as the run needs it.
    enum Target: Equatable, Sendable {
        case block(id: String)
        case newBlock(name: String)
    }

    private(set) var phase: Phase = .choosing

    /// The block this run made, once the server made it.
    private(set) var createdBlock: Location?

    /// Why the last «Нов блок» was certainly not made, while the run is back
    /// on `.choosing`. Cleared when the farmer starts again.
    private(set) var notMade: NotMade?

    /// The name of a block the server may have made: «Нов блок» got no
    /// answer the app could read (this type's header).
    private(set) var unconfirmedBlock: String?

    private let createBlock: (String, String) async throws -> Location
    private var blockKey = CreateKey<String>()
    private let upload: (String, SpatialImportFile, String?, _ asks: Bool) async throws -> SpatialImportAccepted
    /// The same upload again without the question, for `goOn`.
    private var sendAgain: (@MainActor (_ changed: @escaping () -> Void) async -> Void)?
    private let job: (String, String) async throws -> ImportJobStatus
    private let pause: () async -> Void

    init(
        createBlock: @escaping (String, String) async throws -> Location = LocationsAPI.create(name:idempotencyKey:),
        upload: @escaping (String, SpatialImportFile, String?, Bool) async throws -> SpatialImportAccepted = {
            try await SpatialImportAPI.upload(
                locationID: $0, file: $1.bytes, fileName: $1.name, format: $1.format, cropType: $2, asksAboutMissing: $3)
        },
        job: @escaping (String, String) async throws -> ImportJobStatus = SpatialImportAPI.job(locationID:jobID:),
        pause: @escaping () async -> Void = { try? await Task.sleep(for: .seconds(2)) }
    ) {
        self.createBlock = createBlock
        self.upload = upload
        self.job = job
        self.pause = pause
    }

    /// Run the import.
    ///
    /// `changed` is called whenever the server's blocks or parcels moved, or
    /// may have, so the screen behind re-reads: once a new block exists — the
    /// list must show it even if the import then fails — when a create got
    /// no answer the app could read, and when the job finishes. It is NEVER
    /// called on the 202, when the parse has not run, nor for a block that
    /// was certainly not made (`NotMade`).
    func start(_ target: Target, file: SpatialImportFile, cropType: String?,
               changed: @escaping () -> Void) async {
        guard phase == .choosing else { return }
        notMade = nil

        let locationID: String
        switch target {
        case .block(let id):
            locationID = id
        case .newBlock(let name):
            phase = .creatingBlock
            do {
                let block = try await createBlock(name, blockKey.key(for: name))
                blockKey.succeeded()
                createdBlock = block
                locationID = block.id
            } catch {
                blockKey.failed(error)
                if let reason = NotMade(error) {
                    notMade = reason
                    phase = .choosing
                } else {
                    unconfirmedBlock = name
                    phase = .failed(UserMessage.text(for: error))
                    changed()
                }
                return
            }
            changed()
        }

        sendAgain = { [weak self] in
            await self?.send(file, to: locationID, cropType: cropType, asks: false, changed: $0)
        }
        await send(file, to: locationID, cropType: cropType, asks: true, changed: changed)
    }

    /// «Импортирай въпреки това»: the same file, and the parcels it leaves out
    /// are kept and marked.
    func goOn(changed: @escaping () -> Void) async {
        guard case .leavesOut = phase, let sendAgain else { return }
        await sendAgain(changed)
    }

    private func send(_ file: SpatialImportFile, to locationID: String, cropType: String?, asks: Bool,
                      changed: () -> Void) async {
        phase = .uploading
        do {
            let accepted = try await upload(locationID, file, cropType, asks)
            phase = .working(jobId: accepted.jobId, stage: .waiting)
            // The poll names the block the file went to: the job route
            // answers 404 for any other (`IMPORT_JOB_NOT_FOUND`).
            await poll(locationID: locationID, jobId: accepted.jobId, changed: changed)
        } catch {
            phase = .failed(UserMessage.text(for: error))
        }
    }

    /// Poll until the job stops moving.
    ///
    /// A bounded number of attempts rather than `while true`: a queue that
    /// never reports terminal would otherwise hold the screen and the
    /// connection forever. Stopping says so instead of pretending it finished
    /// — the job may still complete, and the map picks it up next time.
    private func poll(locationID: String, jobId: String, changed: () -> Void) async {
        for _ in 0..<Self.maxPolls {
            await pause()
            guard !Task.isCancelled else { return }
            do {
                let status = try await job(locationID, jobId)
                phase = .working(jobId: jobId, stage: status.stage)

                switch status.stage {
                case .done:
                    // `result` is null until the job completes, so this is the
                    // first poll that can carry the counts.
                    phase = .done(status.result?.spatial)
                    changed()
                    return
                case .failed:
                    phase = status.failedCode == SpatialJobFailure.leavesOut
                        ? .leavesOut(status.failureText) : .failed(status.failureText)
                    return
                case .waiting, .running, .unknown:
                    continue
                }
            } catch {
                phase = .failed(UserMessage.text(for: error))
                return
            }
        }
        phase = .failed(Self.stillRunning)
    }

    /// Two minutes at two seconds a poll. Long enough for a parse of a file
    /// inside the byte caps, short enough that a farmer is not held by a queue
    /// that has stopped answering.
    static let maxPolls = 60

    static let stillRunning = "Обработката още продължава. Проверете блока по-късно."

    // MARK: - A block that was not made

    /// Why «Нов блок» was certainly NOT made.
    ///
    /// Two ways to know: the server ANSWERED with a refusal (a 4xx), or the
    /// request never left the phone (`WriteOutcome.neverSent`, #265, or an
    /// `APIError` raised before sending). Either way nothing exists to
    /// choose next time. So the window goes back to its choices with the file
    /// still chosen, and says this under «Блок», beside the way on: an
    /// existing block, or the same «Нов блок» once the signal is back.
    ///
    /// Everything else MAY have made the block, and is not a `NotMade`
    /// (`init?`): a lost reply (a timeout, a dropped connection, a failed
    /// TLS handshake), a 5xx, or a 201 the app could not read. A 5xx is on
    /// this side although `NewCostView` takes any answer as final: this run
    /// ends here and its key with it, so a 502 or 504 from in front of the
    /// server, which can come after the row was written, is not taken as a
    /// "no".
    ///
    /// The allow-list is #265's. Were iOS ever to report one of those codes
    /// after the body had left, a second «Импортирай» with the same name
    /// carries the same key, and the server answers with the first block.
    enum NotMade: Equatable, Sendable {
        /// `PLAN_LIMIT_EXCEEDED` for locations.
        case planLimit
        /// `WRITE_FORBIDDEN_FOR_ROLE`, with the role when the server named
        /// one this app has a name for.
        case role(MembershipRole?)
        /// Any other refusal, or a request that never left, in
        /// `UserMessage`'s words.
        case other(String)

        /// nil when the server may have made the block after all.
        ///
        /// Exhaustive over `APIError` on purpose: a case added there has to
        /// be sorted into "made nothing" or "may have made one" here.
        init?(_ error: Error) {
            if let url = error as? URLError {
                guard WriteOutcome.neverSent(url) else { return nil }
                self = .other(UserMessage.text(for: error))
                return
            }
            guard let api = error as? APIClient.APIError else { return nil }
            switch api {
            case .http(let status, let code, _, let params, _) where (400..<500).contains(status):
                switch code {
                case "PLAN_LIMIT_EXCEEDED"? where (params?["resource"] ?? "location") == "location":
                    self = .planLimit
                case "WRITE_FORBIDDEN_FOR_ROLE"?:
                    let role = params?["role"].flatMap(MembershipRole.init(rawValue:))
                    self = .role(role == .unknown ? nil : role)
                default:
                    self = .other(UserMessage.text(for: error))
                }
            case .conflict, .clientTooOld, .notSignedIn, .noFarmOpen:
                // A 409 and a 426 are answers; the other two are raised
                // before anything is sent.
                self = .other(UserMessage.text(for: error))
            case .http, .notModified:
                return nil
            }
        }

        /// Said for THIS window.
        ///
        /// `UserMessage` already has a sentence for both named refusals, and
        /// neither names a block or a way on: «Достигнат е лимитът на
        /// абонаментния план», «…не можете да променяте записи». Here the
        /// way on can be plain, because the farm's blocks are in the same
        /// window, beside this sentence. So the plan's limit points at them
        /// when the farm has some (`blocksToChoose`). When it has none, the
        /// limit is met by its silos and warehouses, which the plan counts as
        /// well and this app's «Карта» never lists, so the sentence says
        /// that instead. Still under App Store guideline 3.1.1, as
        /// `UserMessage.planLimitReached` is: no plan, no «upgrade», and
        /// nothing waiting would change. The role's sentence names what was
        /// refused.
        func text(blocksToChoose: Bool) -> String {
            switch self {
            case .planLimit:
                return "Абонаментният план на стопанството не позволява повече блокове. "
                     + (blocksToChoose ? "Изберете съществуващ блок." : "Силозите и складовете също се броят.")
            case .role(let role?):
                return "С роля «\(role.label)» в това стопанство не можете да създавате блокове. "
                     + Self.administrator
            case .role(nil):
                return "Ролята Ви в това стопанство не позволява да създавате блокове. " + Self.administrator
            case .other(let text):
                return text
            }
        }

        private static let administrator = "Друга роля може да Ви даде администратор на стопанството."
    }
}
