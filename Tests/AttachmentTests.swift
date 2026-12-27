import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import Agrent

/// A file attached in the conversation (#911; owner, 2026-12-25): the AI says
/// which form it belongs to, and the person is asked when it is not sure.
@MainActor
final class AttachmentTests: XCTestCase {
    private let farmer = AttachedFile.Person(mayWrite: true, hasCosts: true, hasStock: true, hasPlantHints: true)

    private func image(_ side: CGFloat = 40) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            UIColor.green.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        }
    }

    private func photo() throws -> AttachedFile { try XCTUnwrap(AttachedFile.photo(image())) }

    private func file(_ name: String, _ bytes: Data = Data("x".utf8)) throws -> AttachedFile {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)-\(name)")
        try bytes.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try AttachedFile.file(at: url).get()
    }

    private func answering(_ json: String) -> AttachmentStore {
        AttachmentStore { _, _ in try JSONDecoder().decode(FileKindAPI.Answer.self, from: Data(json.utf8)) }
    }

    /// Recognising must not be asked for.
    private func neverAsking() -> AttachmentStore {
        AttachmentStore { _, _ in
            XCTFail("the file was sent to be recognised")
            throw URLError(.badURL)
        }
    }

    // MARK: - Recognised

    func testARecognisedFileOpensItsFormAndKeepsTheOthers() async throws {
        let store = answering(#"{"kind":"invoice","opens":["invoice","plant","document"]}"#)
        await store.take(try photo(), words: "", person: farmer)
        XCTAssertEqual(store.opened, .invoice)
        XCTAssertEqual(store.attached?.phase, .known(.invoice, [.invoice, .plant, .document]))
        // Put away without saving, the file stays for another form.
        store.opened = nil
        store.formClosed()
        XCTAssertNotNil(store.attached)
        // Saved, it goes, and only once its form has.
        store.markSaved()
        XCTAssertNotNil(store.attached)
        store.formClosed()
        XCTAssertNil(store.attached)
    }

    func testTheWordsGoWithTheFile() async throws {
        let sent = Sent()
        let store = AttachmentStore { _, words in
            await sent.set(words)
            return .init(form: .plant, opens: [.plant])
        }
        await store.take(try photo(), words: "какво му е на листото", person: farmer)
        let words = await sent.words
        XCTAssertEqual(words, "какво му е на листото")
    }

    private actor Sent {
        private(set) var words: String?
        func set(_ words: String) { self.words = words }
    }

    /// A laboratory's report (agri-saas #4012) opens the choice of its parcel.
    func testASoilReportIsKnown() async throws {
        let store = answering(#"{"kind":"soil","opens":["invoice","soil","document"]}"#)
        await store.take(try photo(), words: "", person: farmer)
        XCTAssertEqual(store.opened, .soil)
        XCTAssertEqual(store.attached?.phase, .known(.soil, [.invoice, .soil, .document]))
    }

    // MARK: - Asked

    func testADoubtIsAQuestion() async throws {
        // Not sure; a word from a newer server; one it does not itself offer.
        for (json, forms) in [
            (#"{"kind":"unsure","opens":["invoice","document"]}"#, [AttachedForm.invoice, .document]),
            (#"{"kind":"weather_map","opens":["weather_map","document"]}"#, [.document]),
            (#"{"kind":"plant","opens":["invoice","document"]}"#, [.invoice, .document]),
        ] {
            let store = answering(json)
            await store.take(try photo(), words: "", person: farmer)
            XCTAssertNil(store.opened, json)
            XCTAssertEqual(store.attached?.phase, .known(nil, forms), json)
        }
    }

    /// No signal, no allowance left, or a server from before the route: the
    /// person knows what they attached.
    func testAFailureIsAQuestionToo() async throws {
        let store = AttachmentStore { _, _ in throw URLError(.notConnectedToInternet) }
        await store.take(try photo(), words: "", person: farmer)
        XCTAssertEqual(store.attached?.phase, .known(nil, [.invoice, .delivery, .soil, .plant, .document]))
        XCTAssertNil(store.refusal)
    }

    /// A slow answer for a file already taken away opens nothing.
    func testALateAnswerForAnotherFileIsDropped() async throws {
        let gate = Gate()
        let store = AttachmentStore { _, _ in
            await gate.wait()
            return .init(form: .invoice, opens: [.invoice, .document])
        }
        let file = try photo()
        let taking = Task { await store.take(file, words: "", person: farmer) }
        while store.attached == nil { await Task.yield() }
        store.remove()
        await gate.open()
        await taking.value
        XCTAssertNil(store.attached)
        XCTAssertNil(store.opened)
    }

    private actor Gate {
        private var isOpen = false
        private var waiting: [CheckedContinuation<Void, Never>] = []
        func wait() async {
            guard !isOpen else { return }
            await withCheckedContinuation { waiting.append($0) }
        }
        func open() {
            isOpen = true
            waiting.forEach { $0.resume() }
            waiting = []
        }
    }

    // MARK: - Known by its type

    func testBoundariesOpenTheImportWithoutAsking() async throws {
        for name in ["poleta.kml", "poleta.KMZ", "poleta.geojson", "poleta.zip"] {
            let store = neverAsking()
            await store.take(try file(name), words: "", person: farmer)
            XCTAssertEqual(store.opened, .boundaries, name)
            XCTAssertNotNil(store.attached?.file.boundaries, name)
        }
    }

    /// Its name says what it is, so nobody recognises it; «Документи» stays
    /// one tap away (#934). An old .xls the server cannot read is kept.
    func testASpreadsheetIsATable() async throws {
        for name in ["sklad.xlsx", "razhodi.CSV"] {
            let store = neverAsking()
            await store.take(try file(name), words: "", person: farmer)
            XCTAssertEqual(store.opened, .table, name)
            XCTAssertEqual(store.attached?.phase, .known(.table, [.table, .document]), name)
        }
        let store = neverAsking()
        await store.take(try file("sklad.xls"), words: "", person: farmer)
        XCTAssertEqual(store.opened, .document)
    }

    /// Larger than the server looks at: asked, not sent.
    func testAHugePDFIsAskedAbout() async throws {
        let store = neverAsking()
        await store.take(try file("dogovor.pdf", Data(count: FileKindAPI.maxBytes + 1)), words: "", person: farmer)
        XCTAssertEqual(store.attached?.phase, .known(nil, [.invoice, .delivery, .soil, .document]))
        XCTAssertNil(store.opened)
    }

    // MARK: - From another app

    private func inbox(_ name: String, _ bytes: Data) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString)/Documents/Inbox", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try bytes.write(to: url)
        return url
    }

    /// Read once, and the copy iOS made is not left behind.
    func testAFileFromAnotherAppIsReadOnceAndItsCopyDeleted() throws {
        let url = try inbox("dogovor.pdf", Data("x".utf8))
        let incoming = IncomingFiles()
        incoming.receive(url)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(try incoming.take()?.get().name, "dogovor.pdf")
        XCTAssertNil(incoming.take())
    }

    /// The person's own file is never touched, and a link is not a file.
    func testOnlyTheCopyIsDeleted() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).pdf")
        try Data("x".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let incoming = IncomingFiles()
        incoming.receive(url)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        incoming.forget()
        incoming.receive(try XCTUnwrap(URL(string: "https://app.agrent.bg/f/test")))
        XCTAssertNil(incoming.waiting)
    }

    /// Left at the sign-in screen, it is not there for whoever comes later.
    func testAFileDoesNotWaitForLong() throws {
        nonisolated(unsafe) var clock = Date(timeIntervalSince1970: 0)
        let incoming = IncomingFiles(now: { clock })
        incoming.receive(try inbox("dogovor.pdf", Data("x".utf8)))
        clock += IncomingFiles.lasts + 1
        XCTAssertNil(incoming.take())
    }

    /// What the app says it opens is what the paperclip has a place for.
    func testEveryTypeTheAppOffersToOpenIsDeclared() throws {
        let types = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleDocumentTypes") as? [[String: Any]])
        let ids = types.flatMap { $0["LSItemContentTypes"] as? [String] ?? [] }
        XCTAssertTrue(ids.contains("com.adobe.pdf"))
        for ext in ["kml", "kmz", "geojson"] {
            let type = try XCTUnwrap(UTType(filenameExtension: ext))
            XCTAssertTrue(ids.contains(type.identifier), "\(ext): \(type.identifier)")
        }
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "LSSupportsOpeningDocumentsInPlace") as? Bool, false)
    }

    // MARK: - Who may do what

    func testSomebodyWhoMayOnlyLookIsOfferedNothingToSave() async throws {
        let reader = AttachedFile.Person(mayWrite: false, hasCosts: true, hasStock: true, hasPlantHints: true)
        XCTAssertEqual(try photo().possible(for: reader), [.plant])
        XCTAssertEqual(try file("poleta.kml").possible(for: reader), [])

        let store = neverAsking()
        await store.take(try file("dogovor.pdf"), words: "", person: reader)
        XCTAssertNil(store.attached)
        XCTAssertEqual(store.refusal, AttachmentText.nothingToDo)
    }

    func testAFarmWithoutTheCalculatorIsNotOfferedAnInvoice() throws {
        let person = AttachedFile.Person(mayWrite: true, hasCosts: false, hasStock: false, hasPlantHints: false)
        XCTAssertEqual(try photo().possible(for: person), [.soil, .document], "a soil report needs no module: it is of a parcel")
    }

    // MARK: - What leaves the phone

    /// A photo is drawn again, so its GPS stays here, and made smaller to be
    /// looked at.
    func testAPhotoLeavesWithoutItsPlaceAndSmaller() throws {
        let photo = try XCTUnwrap(AttachedFile.photo(image(3000)))
        let seen = try XCTUnwrap(UIImage(data: photo.seen))
        XCTAssertLessThanOrEqual(max(seen.size.width, seen.size.height), PhotoHintAPI.maxSide)
        for data in [photo.seen, photo.upload.data] {
            let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            XCTAssertNotNil(properties, "positive control")
            XCTAssertNil(properties?[kCGImagePropertyGPSDictionary])
        }
    }

    func testAPictureFromFilesIsAPhoto() throws {
        let png = try XCTUnwrap(image().pngData())
        let picture = try file("list.png", png)
        XCTAssertTrue(picture.isPhoto)
        XCTAssertEqual(picture.upload.mimeType, "image/jpeg")
    }

    func testTheWordsAreShownInBulgarian() {
        for form in AttachedForm.allCases { XCTAssertFalse(form.title.isEmpty) }
        for sentence in [AttachmentText.nothingToDo, AttachmentText.unreadablePhoto, AttachmentText.notStored,
                         AttachmentText.taken(for: .invoice)] {
            XCTAssertTrue(UserMessage.isBulgarianSentence(sentence), sentence)
        }
    }
}
