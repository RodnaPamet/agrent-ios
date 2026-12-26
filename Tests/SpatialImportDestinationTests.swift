import XCTest
@testable import Agrent

/// «Импорт на граници» from «Карта» (owner, 2026-12-03, #712): which block
/// the window starts on, the new block's name, and who is offered the button.
///
/// On the main actor for `SignOutHygieneTests.code`, the comment-stripper
/// the source checks share.
@MainActor
final class SpatialImportDestinationTests: XCTestCase {

    /// Synthetic blocks, `loc_0`, `loc_1`, … in the order named.
    private func blocks(_ names: String...) throws -> [Location] {
        let rows = names.enumerated().map { index, name in
            #"{"id":"loc_\#(index)","name":"\#(name)","status":"ACTIVE","_count":{"parcels":\#(index + 2)}}"#
        }
        return try JSONDecoder().decode([Location].self, from: Data("[\(rows.joined(separator: ","))]".utf8))
    }

    // MARK: - Which block

    /// One block is chosen for the farmer; none means «Нов блок», which is how
    /// a farm with no blocks gets its first; several wait for the farmer,
    /// because a file imported into the wrong block duplicates its fields.
    func testTheOnlyBlockIsChosenNoneMeansANewBlockAndSeveralWait() throws {
        XCTAssertEqual(SpatialImportDestination.initial(blocks: try blocks("Синтетичен север")), .block("loc_0"))
        XCTAssertEqual(SpatialImportDestination.initial(blocks: []), .newBlock)
        XCTAssertNil(SpatialImportDestination.initial(blocks: try blocks("Синтетичен север", "Синтетичен юг")))
    }

    /// A pick holds while its block is on the list; a block that left the
    /// list (deleted on the web) is not kept as a choice the server would
    /// refuse, and the window falls back to what it would start on.
    func testAPickHoldsOnlyWhileItsBlockIsListed() throws {
        let two = try blocks("Синтетичен север", "Синтетичен юг")
        let one = try blocks("Синтетичен север")
        XCTAssertEqual(SpatialImportDestination.resolved(picked: .block("loc_1"), blocks: two), .block("loc_1"))
        XCTAssertEqual(SpatialImportDestination.resolved(picked: .newBlock, blocks: two), .newBlock)
        XCTAssertEqual(SpatialImportDestination.resolved(picked: .newBlock, blocks: []), .newBlock)
        XCTAssertNil(SpatialImportDestination.resolved(picked: .block("loc_gone"), blocks: two),
                     "a vanished pick among several is no choice at all")
        XCTAssertEqual(SpatialImportDestination.resolved(picked: .block("loc_gone"), blocks: one), .block("loc_0"))
        // Nothing picked: the list decides, and follows it when it changes.
        XCTAssertEqual(SpatialImportDestination.resolved(picked: nil, blocks: one), .block("loc_0"))
        XCTAssertNil(SpatialImportDestination.resolved(picked: nil, blocks: two))
        XCTAssertEqual(SpatialImportDestination.resolved(picked: nil, blocks: []), .newBlock)
    }

    // MARK: - The new block's name

    func testTheNewBlocksNameComesFromTheFile() {
        let name = SpatialImportDestination.blockName(fromFile:)
        XCTAssertEqual(name("Долен блок.zip"), "Долен блок")
        XCTAssertEqual(name("Синтетичен блок.kml"), "Синтетичен блок")
        XCTAssertEqual(name("Синтетичен блок.GeoJSON"), "Синтетичен блок")
        // A zipped shapefile often keeps its part's extension in the name.
        XCTAssertEqual(name("polya.shp.zip"), "polya")
        XCTAssertEqual(name("POLYA.SHP.ZIP"), "POLYA")
        // Only the LAST extension otherwise: a dot can be part of a name.
        XCTAssertEqual(name("Блок 2.1.json"), "Блок 2.1")
        // A computer's name for a file is not a farmer's for a block.
        XCTAssertEqual(name("Sever_2026.kml"), "Sever 2026")
        XCTAssertEqual(name("  Синтетичен   _север .geojson"), "Синтетичен север")
        // Nothing left: the field stays empty and shows its prompt.
        XCTAssertEqual(name("_.zip"), "")
        // Never more than the server takes, so the suggestion is never refused.
        let long = name(String(repeating: "я", count: 300) + ".kml")
        XCTAssertEqual(long.count, SpatialImportDestination.maxNameLength)
        XCTAssertEqual(SpatialImportDestination.maxNameLength, 255, "CreateLocationSchema's max")
    }

    /// Sent on one line, and only when there is a name that fits. The field
    /// wraps, so Return or a paste can put a line break in it; a block's
    /// name is one line, here and on the web.
    func testOnlyANameThatFitsIsSentAndOnOneLine() {
        let sendable = SpatialImportDestination.sendableName
        XCTAssertEqual(sendable("  Синтетичен север \n"), "Синтетичен север")
        XCTAssertEqual(sendable("Синтетичен\nсевер"), "Синтетичен север")
        XCTAssertEqual(sendable("Синтетичен \r\n север\n"), "Синтетичен север")
        XCTAssertEqual(sendable("Синтетичен   север"), "Синтетичен север")
        XCTAssertNil(sendable(""))
        XCTAssertNil(sendable("   "))
        XCTAssertNil(sendable("\n\n"))
        XCTAssertNotNil(sendable(String(repeating: "я", count: 255)))
        XCTAssertNil(sendable(String(repeating: "я", count: 256)))
        // Measured as sent: the spaces that go do not count against the bound.
        XCTAssertEqual(sendable(String(repeating: "я", count: 250) + "\n\n  " + "яяяя")?.count, 255)
    }

    /// The name follows the file the farmer picks until they write their own.
    func testAPickedFileNamesTheNewBlockUnlessTheFarmerDid() throws {
        let pick = SpatialImportDestination.name(afterPicking:current:lastFilled:)

        // The first file fills the empty field.
        let first = pick("Sever_2026.kml", "", nil)
        XCTAssertEqual(first.name, "Sever 2026")
        XCTAssertEqual(first.filled, "Sever 2026")

        // A second file replaces a name the app filled in and nobody touched.
        let second = pick("Долен блок.zip", "Sever 2026", "Sever 2026")
        XCTAssertEqual(second.name, "Долен блок")
        XCTAssertEqual(second.filled, "Долен блок")

        // A name the farmer typed survives the next file, whether they typed
        // it over a filled-in name or before any file was picked.
        let edited = pick("Долен блок.zip", "Синтетичен север", "Sever 2026")
        XCTAssertEqual(edited.name, "Синтетичен север")
        XCTAssertEqual(edited.filled, "Sever 2026")
        let typedFirst = pick("Долен блок.zip", "Синтетичен север", nil)
        XCTAssertEqual(typedFirst.name, "Синтетичен север")
        XCTAssertNil(typedFirst.filled)

        // A field the farmer cleared, or left only blanks in, is filled again.
        XCTAssertEqual(pick("Долен блок.zip", "", "Sever 2026").name, "Долен блок")
        XCTAssertEqual(pick("Долен блок.zip", "  \n", "Sever 2026").name, "Долен блок")

        // And the window picks files through this rule, not one of its own.
        let window = try source("Agrent/Locations/SpatialImportView.swift")
        XCTAssertTrue(window.contains("SpatialImportDestination.name(afterPicking: name, current: newName"),
                      "a picked file no longer names «Нов блок» through the tested rule")
        XCTAssertTrue(window.contains("chosen = SpatialImportFile("), "positive control: the window's file pick")
    }

    /// A file for a block the farm already has belongs in that block. Case
    /// does not make a different block; «й» is not «и».
    func testABlockOfTheSameNameIsPointedOut() throws {
        let farm = try blocks("Синтетичен север", "Синтетичен край")
        XCTAssertEqual(SpatialImportDestination.existingBlock(named: " синтетичен СЕВЕР ", in: farm)?.id, "loc_0")
        // Compared as it would be sent: a line break or a doubled space is
        // not a different block.
        XCTAssertEqual(SpatialImportDestination.existingBlock(named: "Синтетичен\nсевер", in: farm)?.id, "loc_0")
        XCTAssertEqual(SpatialImportDestination.existingBlock(named: "Синтетичен  край", in: farm)?.id, "loc_1")
        XCTAssertNil(SpatialImportDestination.existingBlock(named: "Синтетичен юг", in: farm))
        XCTAssertNil(SpatialImportDestination.existingBlock(named: "Синтетичен краи", in: farm))
        XCTAssertNil(SpatialImportDestination.existingBlock(named: "  ", in: farm))
    }

    // MARK: - Who is offered it

    private func person(_ role: String?, canWrite: Bool?) -> CurrentUser {
        CurrentUser(id: "usr_synthetic", name: nil, email: nil, role: role,
                    permissions: canWrite.map { CurrentUser.Permissions(canWrite: $0) })
    }

    /// A writer, or anybody while the farm has not said (fails open, as
    /// every create action does); never a person the farm says may not
    /// write, and never a mechanisator, whatever their tier says or doesn't.
    func testTheImportIsOfferedToWritersAndNeverToAMechanisator() {
        XCTAssertTrue(SpatialImportAccess.offered(to: nil), "before /me answers")
        XCTAssertTrue(SpatialImportAccess.offered(to: person("OWNER", canWrite: true)))
        XCTAssertTrue(SpatialImportAccess.offered(to: person("EDITOR", canWrite: nil)), "tier not told")
        XCTAssertFalse(SpatialImportAccess.offered(to: person("READER", canWrite: false)))
        XCTAssertFalse(SpatialImportAccess.offered(to: person("AUDITOR", canWrite: false)))
        XCTAssertFalse(SpatialImportAccess.offered(to: person("MECHANISATOR", canWrite: nil)),
                       "a mechanisator whose tier is not known yet")
        XCTAssertFalse(SpatialImportAccess.offered(to: person("mechanisator", canWrite: true)),
                       "a mechanisator, even with a tier that says write")
    }

    // MARK: - Where the button is

    private func source(_ path: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(path)
        return SignOutHygieneTests.code(try String(contentsOf: url, encoding: .utf8))
    }

    /// «Карта» offers the import among its bar's actions, behind the access rule,
    /// and a block map's ☰ row is behind the same rule. Read from the source:
    /// the bar is drawn by the system, and A11yShots
    /// `testImportWindowFromTheMap` checks it on screen.
    func testBothWaysInAreBehindTheSameRule() throws {
        let map = try source("Agrent/Locations/LocationsView.swift")
        // In the bar's ⋯ with the farm's files since #846 (`BarActions`).
        XCTAssertTrue(map.contains(#"BarAction("Импорт на граници""#), "«Карта» has no import action")
        XCTAssertTrue(map.contains("SpatialImportAccess.offered(to: people.user)"),
                      "«Карта»'s import is not behind SpatialImportAccess")
        XCTAssertTrue(map.contains("offersImport && store.state.value != nil"), "the action is drawn whoever is looking")
        XCTAssertTrue(map.contains("SpatialImportView(blocks:"), "«Карта» does not open the choosing window")

        let block = try source("Agrent/Locations/ParcelMapView.swift")
        let gate = try XCTUnwrap(block.range(of: "if SpatialImportAccess.offered(to: people.user)"),
                                 "a block map's ☰ import is not behind SpatialImportAccess")
        let row = try XCTUnwrap(block.range(of: #"Label("Импорт на граници""#), "positive control: the ☰ row")
        XCTAssertLessThan(gate.lowerBound, row.lowerBound, "the gate is not around the ☰ row")

        // Positive control: the house pattern this follows.
        XCTAssertTrue(try source("Agrent/Tasks/TasksListView.swift").contains(#"ScreenAction(title: "Нова задача""#))
    }

    /// «Карта» re-reads its blocks when the window says they moved, and
    /// again as the window closes: the second read is a lost reply's second
    /// chance to show a block that was made (`SpatialImportRun`'s header).
    /// Read from the source: the sheet's dismissal is the system's.
    func testCartaReReadsItsBlocksAsTheWindowCloses() throws {
        let map = try source("Agrent/Locations/LocationsView.swift")
        XCTAssertTrue(map.contains(".sheet(isPresented: $importing, onDismiss: refreshBlocks)"),
                      "closing the window re-reads nothing")
        XCTAssertTrue(map.contains("SpatialImportView(blocks: store.state.value ?? [], onFinished: refreshBlocks)"),
                      "what the window says moved is not re-read")
        XCTAssertTrue(map.contains("Task { await store.refresh() }"), "positive control: the re-read itself")
    }
}

/// The import's writes, in order, against closures that record them.
///
/// NOTHING HERE REACHES THE NETWORK: every `SpatialImportRun` in this file is
/// built with all four closures replaced, and a block or a file that "went"
/// is a string appended to `Wire.log`.
@MainActor
final class SpatialImportRunTests: XCTestCase {

    private final class Wire {
        /// Every call, in order: `create:<name>`, `upload:<block>`, `poll:<block>`.
        var log: [String] = []
        var made: Result<Location, Error> = .failure(URLError(.notConnectedToInternet))
        var uploadFails: Error?
        /// The poll's answers in order; the last one repeats.
        var states: [String] = [#"{"jobId":"job_1","state":"completed","failedReason":null,"result":null}"#]
        var changes = 0
        var blockKeys: [String] = []
        /// Whether each upload asked before parcels are marked as missing.
        var asks: [Bool] = []
    }

    private let file = SpatialImportFile(name: "Синтетичен север.kml", bytes: Data("<kml/>".utf8), format: .kml)

    private func run(_ wire: Wire) -> SpatialImportRun {
        SpatialImportRun(
            createBlock: { name, key in
                wire.log.append("create:\(name)")
                wire.blockKeys.append(key)
                return try wire.made.get()
            },
            upload: { block, _, _, asks in
                wire.log.append("upload:\(block)")
                wire.asks.append(asks)
                if let error = wire.uploadFails { throw error }
                return SpatialImportAccepted(jobId: "job_1", fileRecordId: "file_1", format: "kml", status: "queued")
            },
            job: { block, _ in
                wire.log.append("poll:\(block)")
                let json = wire.states.count > 1 ? wire.states.removeFirst() : wire.states[0]
                return try JSONDecoder().decode(ImportJobStatus.self, from: Data(json.utf8))
            },
            pause: {})
    }

    private func start(_ run: SpatialImportRun, _ target: SpatialImportRun.Target, _ wire: Wire) async {
        await run.start(target, file: file, cropType: nil) { wire.changes += 1 }
    }

    private func newBlock(_ id: String = "loc_new") throws -> Location {
        try JSONDecoder().decode(Location.self, from: Data(
            #"{"id":"\#(id)","tenantId":"t","name":"Синтетичен север","status":"ACTIVE","kind":"FIELD"}"#.utf8))
    }

    private func refused(_ code: String, _ params: [String: String]? = nil, status: Int = 403) -> Error {
        APIClient.APIError.http(status: status, code: code, message: "English the farmer never sees.", params: params)
    }

    // MARK: - The order of the writes

    /// An existing block: no block is made, and the file and the poll both
    /// name that block. The screen behind re-reads once, when the job is
    /// done — never on the 202.
    func testAnExistingBlockIsImportedIntoAndNoBlockIsMade() async {
        let wire = Wire()
        wire.states = [#"{"jobId":"job_1","state":"waiting","failedReason":null,"result":null}"#,
                       #"{"jobId":"job_1","state":"active","failedReason":null,"result":null}"#,
                       #"{"jobId":"job_1","state":"completed","failedReason":null,"result":null}"#]
        let run = run(wire)
        await start(run, .block(id: "loc_0"), wire)
        XCTAssertEqual(wire.log, ["upload:loc_0", "poll:loc_0", "poll:loc_0", "poll:loc_0"])
        XCTAssertEqual(run.phase, .done(nil))
        XCTAssertNil(run.createdBlock)
        XCTAssertEqual(wire.changes, 1)
    }

    /// «Нов блок»: the block first, once, then the upload and the poll INTO
    /// it — the job route answers 404 for any other block. The list behind
    /// re-reads as soon as the block exists, and again when the job is done.
    func testANewBlockIsMadeOnceAndTheFileGoesIntoIt() async throws {
        let wire = Wire()
        wire.made = .success(try newBlock())
        let run = run(wire)
        await start(run, .newBlock(name: "Синтетичен север"), wire)
        XCTAssertEqual(wire.log, ["create:Синтетичен север", "upload:loc_new", "poll:loc_new"])
        XCTAssertEqual(run.createdBlock?.id, "loc_new")
        XCTAssertEqual(run.phase, .done(nil))
        XCTAssertEqual(wire.changes, 2)
    }

    /// A refused block stops everything after it: nothing is uploaded into
    /// a block that does not exist, and nothing behind changed. It made
    /// nothing, so the window is the farmer's again with the file still
    /// chosen, and the same run imports it into an existing block.
    func testARefusedBlockGivesTheWindowBackWithTheFile() async {
        let wire = Wire()
        wire.made = .failure(refused("PLAN_LIMIT_EXCEEDED",
                                     ["plan": "FREE", "resource": "location", "limit": "5", "current": "5"]))
        let run = run(wire)
        await start(run, .newBlock(name: "Синтетичен север"), wire)
        XCTAssertEqual(wire.log, ["create:Синтетичен север"])
        XCTAssertEqual(run.phase, .choosing)
        XCTAssertEqual(run.notMade, .planLimit)
        XCTAssertNil(run.createdBlock)
        XCTAssertNil(run.unconfirmedBlock, "a refusal is an answer: nothing to look for")
        XCTAssertEqual(wire.changes, 0)

        await start(run, .block(id: "loc_0"), wire)
        XCTAssertEqual(wire.log, ["create:Синтетичен север", "upload:loc_0", "poll:loc_0"])
        XCTAssertNil(run.notMade, "the reason outlived the choice it was about")
        XCTAssertEqual(run.phase, .done(nil))
        XCTAssertEqual(wire.changes, 1)
    }

    /// No answer the app could read: the block may exist. The list behind
    /// re-reads at once, so the next window chooses it or points out its
    /// name, the window says so, and this run never sends a second create.
    /// A reply lost on the way, a 5xx (a 502 or 504 can come after the row
    /// was written, and nothing makes the retry the same request), and a
    /// 201 the app could not read.
    func testACreateWithNoAnswerReReadsTheListAndIsNotSentAgain() async {
        let unreadable = DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "synthetic 201"))
        let lost: [Error] = [URLError(.timedOut), URLError(.networkConnectionLost), URLError(.secureConnectionFailed),
                             refused("INTERNAL_ERROR", status: 500),
                             APIClient.APIError.http(status: 502, code: nil, message: nil), unreadable]
        for error in lost {
            let wire = Wire()
            wire.made = .failure(error)
            let run = run(wire)
            await start(run, .newBlock(name: "Синтетичен север"), wire)
            XCTAssertEqual(wire.log, ["create:Синтетичен север"], "\(error)")
            XCTAssertEqual(run.phase, .failed(UserMessage.text(for: error)), "\(error)")
            XCTAssertEqual(run.unconfirmedBlock, "Синтетичен север", "\(error)")
            XCTAssertNil(run.notMade, "\(error)")
            XCTAssertEqual(wire.changes, 1, "the list behind did not re-read after \(error)")

            await start(run, .newBlock(name: "Синтетичен север"), wire)
            XCTAssertEqual(wire.log, ["create:Синтетичен север"], "a second create after \(error)")
        }
    }

    /// A create that never left the phone (no signal, #265's
    /// `WriteOutcome.neverSent`) made nothing either: the window comes back
    /// with the file, says why, and «Импортирай» works once the signal does.
    func testACreateThatNeverLeftGivesTheWindowBack() async throws {
        let wire = Wire()
        wire.made = .failure(URLError(.notConnectedToInternet))
        let run = run(wire)
        await start(run, .newBlock(name: "Синтетичен север"), wire)
        XCTAssertEqual(run.phase, .choosing)
        XCTAssertEqual(run.notMade, .other("Няма интернет връзка."))
        XCTAssertNil(run.unconfirmedBlock)
        XCTAssertEqual(wire.changes, 0)

        wire.made = .success(try newBlock())
        await start(run, .newBlock(name: "Синтетичен север"), wire)
        XCTAssertEqual(wire.log, ["create:Синтетичен север", "create:Синтетичен север", "upload:loc_new", "poll:loc_new"])
        XCTAssertEqual(run.phase, .done(nil))
        XCTAssertNil(run.notMade)
        XCTAssertEqual(Set(wire.blockKeys).count, 1, "the second press must be the same create to the server")
    }

    /// The block was made and the upload failed: the block is kept and
    /// said, the list behind shows it, and the run never makes a second.
    func testAFailedUploadKeepsTheNewBlockAndMakesNoSecond() async throws {
        let wire = Wire()
        wire.made = .success(try newBlock())
        wire.uploadFails = URLError(.timedOut)
        let run = run(wire)
        await start(run, .newBlock(name: "Синтетичен север"), wire)
        XCTAssertEqual(run.phase, .failed("Сървърът не отговори навреме."))
        XCTAssertEqual(run.createdBlock?.id, "loc_new")
        XCTAssertEqual(wire.changes, 1, "the list behind must show the block that now exists")

        await start(run, .newBlock(name: "Синтетичен север"), wire)
        XCTAssertEqual(wire.log, ["create:Синтетичен север", "upload:loc_new"], "a failed run started again")
    }

    /// Two taps on «Импортирай» before the first one's phase moved make one
    /// block, not two.
    func testTwoTapsMakeOneBlock() async throws {
        let wire = Wire()
        wire.made = .success(try newBlock())
        let run = run(wire)
        let first = Task { await start(run, .newBlock(name: "Синтетичен север"), wire) }
        let second = Task { await start(run, .newBlock(name: "Синтетичен север"), wire) }
        await first.value
        await second.value
        XCTAssertEqual(wire.log.filter { $0.hasPrefix("create:") }.count, 1)
        XCTAssertEqual(wire.log.filter { $0.hasPrefix("upload:") }.count, 1)
    }

    // MARK: - What the farmer reads

    /// A job that fails says why from its code — here one of agri-saas
    /// #3309's file problems — and the screen behind does not re-read.
    func testAFailedJobIsSaidFromItsCode() async throws {
        let wire = Wire()
        wire.states = [#"{"jobId":"job_1","state":"failed","failedReason":"No polygon parcels found","failedCode":"SPATIAL_NO_POLYGONS","failedParams":null,"result":null}"#]
        let run = run(wire)
        await start(run, .block(id: "loc_0"), wire)
        let expected = try XCTUnwrap(SpatialJobFailure.fileProblem(code: "SPATIAL_NO_POLYGONS"))
        XCTAssertEqual(run.phase, .failed(expected))
        XCTAssertEqual(wire.changes, 0)
    }

    /// A file for another block holds none of this one's parcels: the farmer
    /// is asked, nothing behind re-reads, and only a yes sends it again
    /// (agri-saas #3973).
    func testAFileThatLeavesParcelsOutIsAskedAboutAndSentAgainOnAYes() async {
        let wire = Wire()
        wire.states = [
            #"{"jobId":"job_1","state":"failed","failedReason":"english","failedCode":"SPATIAL_IMPORT_LEAVES_OUT","failedParams":{"count":10,"total":12},"result":null}"#,
            #"{"jobId":"job_1","state":"completed","failedReason":null,"result":null}"#,
        ]
        let run = run(wire)
        await run.goOn {}
        XCTAssertEqual(wire.log, [], "nothing was asked yet")
        await start(run, .block(id: "loc_0"), wire)
        XCTAssertEqual(run.phase, .leavesOut("Във файла ги няма 10 от 12 парцела на този блок. "
                                             + "Проверете дали това е правилният блок. Нищо не е променено."))
        XCTAssertEqual(wire.changes, 0)
        await run.goOn { wire.changes += 1 }
        XCTAssertEqual(run.phase, .done(nil))
        XCTAssertEqual(wire.asks, [true, false])
        XCTAssertEqual(wire.log, ["upload:loc_0", "poll:loc_0", "upload:loc_0", "poll:loc_0"])
        XCTAssertEqual(wire.changes, 1)
    }

    /// A queue that never says finished holds the window for two minutes of
    /// polls, then lets go saying so — not "done", which would refresh the
    /// map over parcels still being written.
    func testAJobThatNeverFinishesStopsAfterSixtyPolls() async {
        let wire = Wire()
        wire.states = [#"{"jobId":"job_1","state":"active","failedReason":null,"result":null}"#]
        let run = run(wire)
        await start(run, .block(id: "loc_0"), wire)
        XCTAssertEqual(wire.log.filter { $0.hasPrefix("poll:") }.count, SpatialImportRun.maxPolls)
        XCTAssertEqual(SpatialImportRun.maxPolls, 60)
        XCTAssertEqual(run.phase, .failed(SpatialImportRun.stillRunning))
        XCTAssertEqual(wire.changes, 0)
    }

    /// Why the block was not made, said for the window: the plan's limit
    /// points at the existing blocks when there are some, and otherwise says
    /// what else the plan counts; it offers no upgrade and no retry. The
    /// role's names the role, in Bulgarian, and who can change it. Anything
    /// else is `UserMessage`'s, and a failure that may have made the block is
    /// not a `NotMade` at all.
    func testWhyTheBlockWasNotMadeIsSaidForTheWindow() throws {
        typealias NotMade = SpatialImportRun.NotMade
        XCTAssertEqual(NotMade(refused("PLAN_LIMIT_EXCEEDED", ["plan": "FREE", "resource": "location"])), .planLimit)
        XCTAssertEqual(NotMade(refused("PLAN_LIMIT_EXCEEDED")), .planLimit, "a limit with no params is still the block's")
        XCTAssertEqual(NotMade(refused("PLAN_LIMIT_EXCEEDED", ["resource": "user"])), .other(UserMessage.planLimitReached),
                       "another resource's limit is not called a block's")

        let plan = NotMade.planLimit.text(blocksToChoose: true)
        XCTAssertEqual(plan, "Абонаментният план на стопанството не позволява повече блокове. Изберете съществуващ блок.")
        // A farm whose «Карта» is empty can be at the limit: silos and
        // warehouses count, and there is no block to choose.
        let planNoBlocks = NotMade.planLimit.text(blocksToChoose: false)
        XCTAssertEqual(planNoBlocks,
                       "Абонаментният план на стопанството не позволява повече блокове. Силозите и складовете също се броят.")
        for text in [plan, planNoBlocks] {
            XCTAssertFalse(text.localizedCaseInsensitiveContains("опитайте"), "a retry that cannot work")
        }
        XCTAssertFalse(planNoBlocks.contains("Изберете"), "a block to choose where there is none")

        let reader = try XCTUnwrap(NotMade(refused("WRITE_FORBIDDEN_FOR_ROLE", ["role": "READER"])))
        XCTAssertEqual(reader, .role(.reader))
        XCTAssertEqual(reader.text(blocksToChoose: true),
                       "С роля «Читател» в това стопанство не можете да създавате блокове. "
                       + "Друга роля може да Ви даде администратор на стопанството.")
        let unnamed = try XCTUnwrap(NotMade(refused("WRITE_FORBIDDEN_FOR_ROLE", ["role": "SUPERVISOR"])))
        XCTAssertEqual(unnamed, .role(nil))
        XCTAssertEqual(unnamed.text(blocksToChoose: true),
                       "Ролята Ви в това стопанство не позволява да създавате блокове. "
                       + "Друга роля може да Ви даде администратор на стопанството.")
        XCTAssertFalse(unnamed.text(blocksToChoose: true).contains("SUPERVISOR"))

        XCTAssertEqual(NotMade(refused("OPERATOR_SCOPE")), .other("Това не е достъпно за механизатори."))
        XCTAssertEqual(NotMade(refused("RATE_LIMITED", status: 429))?.text(blocksToChoose: true),
                       UserMessage.text(for: refused("RATE_LIMITED", status: 429)))
        // Never sent: nothing made.
        XCTAssertEqual(NotMade(URLError(.notConnectedToInternet)), .other("Няма интернет връзка."))
        XCTAssertEqual(NotMade(URLError(.cannotFindHost)), .other("Няма връзка със сървъра."))
        XCTAssertEqual(NotMade(APIClient.APIError.notSignedIn), .other(UserMessage.text(for: APIClient.APIError.notSignedIn)))
        // May have made it: no answer, a 5xx, a reply not understood.
        XCTAssertNil(NotMade(URLError(.timedOut)))
        XCTAssertNil(NotMade(URLError(.networkConnectionLost)))
        XCTAssertNil(NotMade(refused("INTERNAL_ERROR", status: 500)))
        XCTAssertNil(NotMade(APIClient.APIError.http(status: 504, code: nil, message: nil)))
        XCTAssertNil(NotMade(CancellationError()))

        for text in [plan, planNoBlocks, reader.text(blocksToChoose: true), unnamed.text(blocksToChoose: true)] {
            XCTAssertTrue(UserMessage.isBulgarianSentence(text), text)
            XCTAssertNil(text.range(of: #"[ыэё]|ь(?!о)"#, options: .regularExpression), text)
        }
    }

    /// The 201 is the list's row, bare: it reads as a block, on the path the
    /// list is read from, minus the list's query.
    func testANewBlockIsMadeOnTheListsPathAndReadsAsABlock() async throws {
        XCTAssertTrue(LocationsAPI.createPath.hasSuffix("/locations"), LocationsAPI.createPath)
        XCTAssertEqual(LocationsAPI.createPath + "?kind=FIELD", LocationsAPI.listPath)
        let made = try await APIClient.shared.decode(Data(#"""
        {"id":"loc_new","tenantId":"ten_synthetic","key":null,"name":"Синтетичен север","description":null,
         "status":"ACTIVE","kind":"FIELD","capacityTonnes":null,"ownerUserId":null,"spatialFileId":null,
         "spatialFormat":null,"boundsJson":null,"agroRegion":null,
         "createdAt":"2026-12-03T09:00:00.000Z","updatedAt":"2026-12-03T09:00:00.000Z"}
        """#.utf8), as: Location.self)
        XCTAssertEqual(made.id, "loc_new")
        XCTAssertEqual(made.name, "Синтетичен север")
        XCTAssertEqual(made.kind, "FIELD", "a block the FIELD-only list shows")
        XCTAssertNil(made.parcelCount)
    }
}
