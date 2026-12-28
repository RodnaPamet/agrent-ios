import ImageIO
import UIKit
import UniformTypeIdentifiers

/// A photo chosen for a message, ready to send (agri-saas #3859).
///
/// Made on the phone before anything is sent: turned upright, at most
/// `maxSide` pixels long, drawn on white and encoded as JPEG from the pixels
/// alone. So a camera's 48-megapixel HEIC goes out in a field as a few
/// hundred kilobytes, and where and when it was taken stays on the phone
/// rather than relying on the server to strip it.
///
/// In memory only. Nothing of a conversation touches the disk.
struct ChatPhotoDraft: Identifiable, Equatable, Sendable {
    /// Under the server's own 2048, so it has nothing to shrink again.
    static let maxSide = 2000
    /// The server's `DM_PHOTO_MAX_BYTES`.
    static let maxBytes = 4 * 1024 * 1024
    /// Tried in turn until one fits `maxBytes`. The first nearly always does.
    static let qualities = [0.8, 0.6, 0.4]
    static let fileName = "photo.jpg"
    static let mimeType = "image/jpeg"

    let id = UUID()
    let jpeg: Data
    /// What the composer shows. Small: the full one is 16 MB decoded.
    let preview: UIImage

    /// A picked photo, in whatever format the library holds it. Nil for what
    /// is not a picture.
    ///
    /// `nonisolated async`, as `AccountPicture.jpeg` is and for its reason:
    /// it runs off the main actor, so a full camera frame does not stall the
    /// conversation.
    static func make(from data: Data) async -> ChatPhotoDraft? {
        guard let source = CGImageSourceCreateWithData(
                  data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0,
              width.multipliedReportingOverflow(by: height).overflow == false,
              width * height <= AccountPicture.maxSourcePixels
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
        ]
        guard let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let flat = onWhite(decoded),
              let jpeg = qualities.lazy.compactMap({ Self.encode(flat, quality: $0) }).first(where: { $0.count <= maxBytes }),
              let preview = AccountAvatarAPI.image(from: jpeg, longestSide: 400)
        else { return nil }
        return ChatPhotoDraft(jpeg: jpeg, preview: preview)
    }

    /// A photo just taken. The camera hands over a `UIImage`, whose rotation
    /// is a tag; through JPEG it goes the same way as a picked one.
    static func make(from image: UIImage) async -> ChatPhotoDraft? {
        guard let data = image.jpegData(compressionQuality: 0.95) else { return nil }
        return await make(from: data)
    }

    /// JPEG has no transparency, and a transparent PNG would turn black.
    private static func onWhite(_ image: CGImage) -> CGImage? {
        guard image.width > 0, image.height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        let frame = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(frame)
        context.draw(image, in: frame)
        return context.makeImage()
    }

    /// No properties but the quality, so no EXIF or GPS block is written.
    private static func encode(_ image: CGImage, quality: Double) -> Data? {
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return out as Data
    }
}

/// The pictures of one conversation, fetched as they come on screen and held
/// IN MEMORY ONLY, for as long as the screen lives.
///
/// Kept here rather than in each bubble: a lazy stack drops a bubble that
/// scrolls away, and its picture would be downloaded again on the way back.
/// `NSCache`, so the system can take the memory when it needs it.
@MainActor
final class ChatPhotos {
    typealias Fetch = @Sendable (_ messageID: String) async throws -> Data

    enum Failure: Error, Equatable {
        /// The server has no picture there for this person: the message was
        /// removed since, or the other person is blocked. Final.
        case gone
        /// The bytes are not a picture this phone can show. Final too.
        case unreadable
    }

    /// Enough pixels for the bubble's 240 points on a 3× screen.
    nonisolated static let bubblePixels = 800

    private let fetch: Fetch
    private let bubbles = NSCache<NSString, UIImage>()

    init(fetch: @escaping Fetch) {
        self.fetch = fetch
        bubbles.totalCostLimit = 48 * 1024 * 1024
    }

    /// The bubble's picture if it is already here.
    func ready(_ messageID: String) -> UIImage? { bubbles.object(forKey: messageID as NSString) }

    /// The bubble's picture.
    func bubble(_ messageID: String) async throws -> UIImage {
        if let ready = ready(messageID) { return ready }
        let image = try await load(messageID, longestSide: Self.bubblePixels)
        bubbles.setObject(image, forKey: messageID as NSString,
                          cost: Int(image.size.width * image.scale * image.size.height * image.scale) * 4)
        return image
    }

    /// The whole picture, for the viewer. Not kept: one is on screen at a time.
    func full(_ messageID: String) async throws -> UIImage {
        try await load(messageID, longestSide: ChatPhotoDraft.maxSide)
    }

    /// The conversation is no longer this person's to read.
    func forget() { bubbles.removeAllObjects() }

    private func load(_ messageID: String, longestSide: Int) async throws -> UIImage {
        let data: Data
        do {
            data = try await fetch(messageID)
        } catch APIClient.APIError.http(let status, _, _, _, _) where status == 404 {
            throw Failure.gone
        }
        guard let image = await Self.decode(data, longestSide: longestSide) else { throw Failure.unreadable }
        return image
    }

    /// Off the main actor, and never larger than asked for: the bytes come
    /// from another person (`AccountAvatarAPI.image`).
    private nonisolated static func decode(_ data: Data, longestSide: Int) async -> UIImage? {
        AccountAvatarAPI.image(from: data, longestSide: longestSide)
    }

    /// Why there is no picture, in words.
    nonisolated static func text(for error: Error) -> String {
        switch error as? Failure {
        case .gone: "Снимката вече не е достъпна."
        case .unreadable: "Снимката не може да бъде показана."
        case nil: "Снимката не можа да бъде заредена. \(UserMessage.text(for: error))"
        }
    }
}
