import SwiftUI
import UIKit

/// The share kit's rows, for a `Section` the caller owns: Viber when it is
/// installed, WhatsApp, the system share sheet, and copy. The web's
/// `ShareKitPanel`, as rows of a list.
///
/// Every channel opens something the farmer finishes: Viber's and WhatsApp's
/// pickers, or the share sheet. Nothing is sent from here on anybody's
/// behalf, so building this fires nothing outward.
///
/// Each use is counted under the subject's own name (`ShareSubject.event`):
/// Viber and WhatsApp once the system has opened them, copy on the copy, and
/// the share sheet on the tap, because `ShareLink` reports no completion.
struct ShareKitButtons: View {
    let kit: ShareKit
    /// Whose share this counts as; nil counts nothing (another farm's page).
    let subject: ShareSubject?
    @Environment(\.openURL) private var openURL
    @State private var copied = false

    var body: some View {
        // Asked on every draw, so a phone that has just installed Viber
        // offers it on the next look without the screen being reopened.
        if Viber.isInstalled, let viber = kit.viberURL {
            Button {
                open(viber, as: .viber)
            } label: {
                Label(ShareWords.viber, systemImage: "paperplane")
            }
            .accessibilityInputLabels(A11y.spokenNames(ShareWords.viber, "Viber"))
        }
        if let whatsapp = kit.whatsappURL {
            Button {
                open(whatsapp, as: .whatsapp)
            } label: {
                Label(ShareWords.whatsapp, systemImage: "bubble.left.and.bubble.right")
            }
            .accessibilityInputLabels(A11y.spokenNames(ShareWords.whatsapp, "WhatsApp"))
        }
        nativeShare
            // ShareLink reports no completion; the tap is what can be counted.
            .simultaneousGesture(TapGesture().onEnded { count(.native) })
            .accessibilityInputLabels(A11y.spokenNames(ShareWords.native, "Сподели", "Share"))
        Button {
            UIPasteboard.general.string = kit.copyValue
            copied = true
            count(.copied)
            AccessibilityNotification.Announcement(ShareWords.copied).post()
        } label: {
            Label(copied ? ShareWords.copied : copyTitle, systemImage: copied ? "checkmark" : "doc.on.doc")
        }
        .accessibilityInputLabels(A11y.spokenNames(copyTitle, "Копирай", "Copy"))
    }

    /// With a page, the sheet gets the link and the words beside it, so the
    /// receiving app can preview the page. Without one, the words alone.
    @ViewBuilder
    private var nativeShare: some View {
        if let url = kit.url {
            ShareLink(item: url, message: Text(kit.text)) {
                Label(ShareWords.native, systemImage: "square.and.arrow.up")
            }
        } else {
            ShareLink(item: kit.message) {
                Label(ShareWords.native, systemImage: "square.and.arrow.up")
            }
        }
    }

    private var copyTitle: String { kit.url == nil ? ShareWords.copyText : ShareWords.copyLink }

    private func open(_ url: URL, as channel: ShareChannel) {
        openURL(url) { accepted in
            if accepted { count(channel) }
        }
    }

    private func count(_ channel: ShareChannel) {
        if let name = subject?.event(channel) { UsageEvents.shared.record(name) }
    }
}

/// The share kit's words: the web's `shareKit` strings (`messages/bg/public.json`).
enum ShareWords {
    static let heading = "Споделете"
    static let native = "Сподели…"
    static let viber = "Изпрати във Viber"
    static let whatsapp = "Изпрати в WhatsApp"
    static let copyLink = "Копирай връзката"
    static let copyText = "Копирай текста"
    static let copied = "Копирано"
    static let shareListing = "Сподели обявата"
    static let listingPastDue = "Споделянето на обяви е спряно, докато плащането за абонамента не бъде уредено."
    static let listingUnavailable = "Тази обява вече не е активна и не може да бъде споделена."
    static let failed = "Не успяхме да подготвим споделянето. Опитайте отново."
    /// Under a listing's kit when its seller has no public page: why no link.
    /// Worded for both sides: a «Купува» listing's farm is the buyer's.
    static let listingNoPage = "Стопанството, публикувало обявата, няма публична страница, "
        + "затова се споделя само текстът на обявата."
    /// Under a listing's kit with a link: whose page it opens.
    static let listingFarmPage = "Връзката води към публичната страница на стопанството, публикувало обявата. "
        + "Самата обява се вижда само в Агрент."
}
