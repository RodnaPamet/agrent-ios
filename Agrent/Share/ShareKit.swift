import Foundation
import UIKit

/// The share kit (P6.9; agri-saas #2774, its web half #2772): what a farm's
/// public page and an exchange listing are shared as, composed once.
///
/// ── One composition, the web's ──
///
/// The text, then ` — `, then the url LAST, because Viber and most chat
/// clients preview the final url in a message, and a preview of the farm's
/// page is the point of sharing it. With no url (a listing whose seller has
/// not published a page) the text goes alone. This is the web's
/// `shareKitForMessage`, so a forward from the phone and one from the browser
/// read the same.
///
/// ── No QR drawn here ──
///
/// The web draws a QR of the url beside its buttons. The phone keeps to the
/// server's A6 card for its farm's own page (`FarmBrandAPI.shareCard`): one
/// encoder for the one address, and a listing has no card because a printed
/// sheet outlives the listing it describes.
struct ShareKit: Equatable, Sendable {
    /// The words alone: the farm's name, or the listing's line.
    let text: String
    /// The public page, or nil when there is none to link.
    let url: URL?
    /// The text and the link, what Viber, WhatsApp and «Копирай текста» carry.
    let message: String

    init(text: String, url: URL?) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        self.text = text
        self.url = url
        if let url {
            message = text.isEmpty ? url.absoluteString : "\(text) — \(url.absoluteString)"
        } else {
            message = text
        }
    }

    /// What «Копирай» puts on the clipboard: the link when there is one, as
    /// the web's copy does, else the message.
    var copyValue: String { url?.absoluteString ?? message }

    /// `viber://forward?text=`: Viber's contact picker with the text filled
    /// in. Nothing is sent on the tap; the farmer chooses who receives it.
    var viberURL: URL? { URL(string: "viber://forward?text=" + Self.encodeComponent(message)) }

    /// `https://wa.me/?text=`: WhatsApp's chat picker, the same way. An https
    /// link, so it opens WhatsApp when installed and its web page otherwise —
    /// which is why it is never hidden, unlike Viber.
    var whatsappURL: URL? { URL(string: "https://wa.me/?text=" + Self.encodeComponent(message)) }

    /// JavaScript's `encodeURIComponent`, which the web's links are built
    /// with: everything but `A–Z a–z 0–9 - _ . ! ~ * ' ( )` is escaped. A
    /// Cyrillic name that came out mis-encoded would not fail; it would
    /// forward mojibake, and the farmer would see it only after sending.
    static func encodeComponent(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: componentAllowed) ?? ""
    }

    private static let componentAllowed: CharacterSet = {
        var set = CharacterSet()
        set.insert(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")
        return set
    }()
}

/// The ways a share leaves the phone, each counted under the server's own
/// name (`SHARE_EVENT_NAMES`). Never the handle, the listing or who it went
/// to: the name says that a share happened and how, nothing more.
enum ShareChannel: Sendable {
    case native, viber, whatsapp, copied, card
}

/// What is being shared: the event names differ, and only a farm's own page
/// has a printable card.
enum ShareSubject: Sendable {
    case profile, listing

    func event(_ channel: ShareChannel) -> UsageEvents.Name? {
        switch (self, channel) {
        case (.profile, .native): .profileShareNative
        case (.profile, .viber): .profileShareViber
        case (.profile, .whatsapp): .profileShareWhatsApp
        case (.profile, .copied): .profileShareCopied
        case (.profile, .card): .profileCardDownloaded
        case (.listing, .native): .listingShareNative
        case (.listing, .viber): .listingShareViber
        case (.listing, .whatsapp): .listingShareWhatsApp
        case (.listing, .copied): .listingShareCopied
        // A listing has no card; nothing to count.
        case (.listing, .card): nil
        }
    }
}

/// Whether Viber is on this phone, asked the documented way:
/// `canOpenURL` on its scheme, which answers only for schemes the app
/// declares in `LSApplicationQueriesSchemes` (`project.yml`). The button is
/// hidden when it is not installed rather than offered and failing.
@MainActor
enum Viber {
    nonisolated static let probe = URL(string: "viber://")!

    static var isInstalled: Bool { UIApplication.shared.canOpenURL(probe) }
}
