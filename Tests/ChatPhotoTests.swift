import ImageIO
import UIKit
import XCTest
@testable import Agrent

/// A conversation of invented messages whose answers a test decides. Nothing
/// is sent anywhere.
struct FakeChatPage: ChatPage {
    var messages: [DirectMessage]
    var olderCursor: String?
}

final class FakeChatTransport: ChatTransport, @unchecked Sendable {
    struct Send: Equatable { let text: String; let replyTo: String?; let key: MessageSendKey }

    var page = FakeChatPage(messages: [])
    var sendErrors: [Error] = []
    var newestError: Error?
    /// What happens on the screen before the answer comes.
    var whileSending: (@MainActor () async -> Void)?
    private(set) var reads = 0
    /// The newest message shown at each mark-read.
    /// Locked: a test waits for one while the engine's loop makes it.
    var marks: [Date?] { lock.withLock { made } }
    private var made: [Date?] = []
    private let lock = NSLock()
    private(set) var sends: [Send] = []

    func newest() async throws -> FakeChatPage {
        reads += 1
        if let newestError { throw newestError }
        return page
    }
    func older(before cursor: String) async throws -> FakeChatPage { page }
    func send(text: String, replyTo: String?, idempotencyKey: MessageSendKey) async throws -> String {
        sends.append(Send(text: text, replyTo: replyTo, key: idempotencyKey))
        await whileSending?()
        if !sendErrors.isEmpty { throw sendErrors.removeFirst() }
        return "m-sent"
    }
    func retract(messageID: String) async throws {}
    func markRead(newestShown: Date?) async throws -> Date {
        lock.withLock { made.append(newestShown) }
        return newestShown ?? Date(timeIntervalSince1970: 0)
    }
    func isUnavailable(_ error: Error) -> Bool { ConversationAvailability.isUnavailable(error) }
}

@MainActor
final class ChatPhotoTests: XCTestCase {

    private func picture(_ size: CGSize, alpha: CGFloat = 1) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 0, green: 0.5, blue: 0, alpha: alpha).setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    private func properties(_ jpeg: Data) throws -> [CFString: Any] {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(jpeg as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, "public.jpeg")
        return try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }

    // MARK: - Made on the phone

    func testAChosenPhotoIsAJPEGWithinTheServersLimits() async throws {
        let png = try XCTUnwrap(picture(CGSize(width: 3000, height: 1500)).pngData())
        let made = await ChatPhotoDraft.make(from: png)
        let draft = try XCTUnwrap(made)
        let facts = try properties(draft.jpeg)
        XCTAssertEqual(facts[kCGImagePropertyPixelWidth] as? Int, 2000)
        XCTAssertEqual(facts[kCGImagePropertyPixelHeight] as? Int, 1000)
        XCTAssertLessThanOrEqual(draft.jpeg.count, 4 * 1024 * 1024)
        XCTAssertLessThanOrEqual(max(draft.preview.size.width, draft.preview.size.height), 400)
    }

    /// Where a photo was taken is not the other person's to know.
    func testNoPlaceLeavesThePhone() async throws {
        let plain = try XCTUnwrap(picture(CGSize(width: 40, height: 30)).cgImage)
        let out = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil))
        let place: [CFString: Any] = [kCGImagePropertyGPSLatitude: 1.0, kCGImagePropertyGPSLatitudeRef: "N",
                                      kCGImagePropertyGPSLongitude: 1.0, kCGImagePropertyGPSLongitudeRef: "E"]
        let facts: [CFString: Any] = [kCGImagePropertyGPSDictionary: place]
        CGImageDestinationAddImage(destination, plain, facts as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        XCTAssertNotNil(try properties(out as Data)[kCGImagePropertyGPSDictionary], "positive control: it had a place")

        let made = await ChatPhotoDraft.make(from: out as Data)
        XCTAssertNil(try properties(XCTUnwrap(made).jpeg)[kCGImagePropertyGPSDictionary])
    }

    func testWhatIsNotAPictureIsRefused() async {
        let made = await ChatPhotoDraft.make(from: Data("не е снимка".utf8))
        XCTAssertNil(made)
    }

    // MARK: - Shown

    func testAPictureIsFetchedOnceAndForgotten() async throws {
        final class Count: @unchecked Sendable { var n = 0 }
        let count = Count()
        let jpeg = try XCTUnwrap(picture(CGSize(width: 1200, height: 900)).jpegData(compressionQuality: 0.8))
        let photos = ChatPhotos { _ in count.n += 1; return jpeg }
        XCTAssertNil(photos.ready("m1"))
        let shown = try await photos.bubble("m1")
        XCTAssertEqual(shown.size.width, 800, "no larger than the bubble needs")
        _ = try await photos.bubble("m1")
        XCTAssertEqual(count.n, 1, "a bubble scrolled away and back is not downloaded again")
        photos.forget()
        XCTAssertNil(photos.ready("m1"))
    }

    func testAMissingPictureIsSaidAsMissing() async {
        let gone = ChatPhotos { _ in throw APIClient.APIError.http(status: 404, code: "MESSAGE_NOT_FOUND", message: nil) }
        do {
            _ = try await gone.bubble("m1")
            XCTFail("a 404 is not a picture")
        } catch {
            XCTAssertEqual(error as? ChatPhotos.Failure, .gone)
            XCTAssertEqual(ChatPhotos.text(for: error), "Снимката вече не е достъпна.")
        }
        let broken = ChatPhotos { _ in Data("не е снимка".utf8) }
        do {
            _ = try await broken.bubble("m1")
            XCTFail("not a picture")
        } catch {
            XCTAssertEqual(error as? ChatPhotos.Failure, .unreadable)
        }
    }

    /// Nothing of a conversation is written to disk, its pictures included.
    func testPicturesNeverTouchTheDisk() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        func code(_ path: String) throws -> String {
            SignOutHygieneTests.code(try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8))
        }
        let writes = ["write(to:", "PreviewFile", "FileManager", "ResponseCache", "QLPreview"]
        for path in ["Agrent/ChatKit/ChatPhoto.swift", "Agrent/ChatKit/ChatPhotoViews.swift",
                     "Agrent/DirectMessages/DirectMessagesAPI.swift",
                     "Agrent/DirectMessages/DirectConversationStore.swift"] {
            let text = try code(path)
            for write in writes { XCTAssertFalse(text.contains(write), "\(path): \(write)") }
        }
        XCTAssertTrue(try code("Agrent/Documents/DocumentCapture.swift").contains("write(to:"), "positive control")
    }

    // MARK: - Sent

    func testThePhotosFields() {
        XCTAssertEqual(DirectMessagesAPI.photoFields(caption: "нивата", farmSlug: "my-farm"),
                       ["body": "нивата", "tenantSlug": "my-farm"])
        XCTAssertEqual(DirectMessagesAPI.photoFields(caption: nil, farmSlug: nil), [:], "left out, not empty")
        XCTAssertEqual(DirectMessagesAPI.photoFields(caption: "", farmSlug: ""), [:])
    }

    func testAPhotoTakesTheFieldAsItsCaption() async {
        let engine = ChatEngine(threadID: "c1", transport: FakeChatTransport())
        engine.draft = "  нивата днес \n"
        var captions: [String?] = []
        await engine.sendPhoto { captions.append($0) }
        XCTAssertEqual(captions, ["нивата днес"])
        XCTAssertEqual(engine.draft, "")
        XCTAssertEqual(engine.sendFeedback.feedback, .success)

        await engine.sendPhoto { captions.append($0) }
        XCTAssertEqual(captions, ["нивата днес", nil], "a photo needs no words")
    }

    /// No key on the photo route: a lost answer may be a stored photo, so the
    /// line must not call a second send safe, and the conversation is read
    /// again for the person to look at.
    func testALostAnswerIsNeverCalledSafeToRepeat() async {
        let transport = FakeChatTransport()
        let engine = ChatEngine(threadID: "c1", transport: transport)
        engine.draft = "нивата"
        await engine.sendPhoto { _ in throw URLError(.timedOut) }
        XCTAssertEqual(transport.reads, 1)
        XCTAssertEqual(engine.sendFailure?.contains("Не е ясно"), true)
        XCTAssertEqual(engine.sendFailure?.contains("няма да бъде получено два пъти"), false)
        XCTAssertEqual(engine.draft, "нивата", "the caption is kept")

        XCTAssertTrue(ChatPolicy.mayHaveArrived(URLError(.secureConnectionFailed)),
                      "a code nobody has looked at stays unknown")
        XCTAssertFalse(ChatPolicy.mayHaveArrived(URLError(.notConnectedToInternet)))
        XCTAssertTrue(ChatPolicy.photoFailure(for: URLError(.notConnectedToInternet))
            .hasPrefix("Снимката не е изпратена."))
    }

    /// Photos have a budget of their own: their 429 does not stop messages.
    func testTooManyPhotosDoNotPauseMessages() async {
        RateLimitPause.messages.reset()
        let engine = ChatEngine(threadID: "c1", transport: FakeChatTransport())
        await engine.sendPhoto { _ in
            throw APIClient.APIError.http(status: 429, code: nil, message: nil, params: nil, retryAfterSeconds: 60)
        }
        XCTAssertEqual(engine.sendFailure, "Изпратихте много снимки за кратко време. Опитайте отново по-късно.")
        XCTAssertFalse(RateLimitPause.messages.isPaused)
    }
}
