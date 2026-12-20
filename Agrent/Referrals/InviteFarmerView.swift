import SwiftUI
import UIKit

/// «Покани земеделец» (P10.5): the web's `/invite-farmer`, on the phone.
///
/// An editable Bulgarian message with the person's own link appended, sent
/// three ways — Viber (the way farmers here talk), the system share sheet,
/// or copied. Viber opens with the text filled in and the FARMER chooses who
/// receives it; nothing is sent from here on anybody's behalf.
///
/// Below it, two counts and nothing else: the server knows who opened a link
/// or registered and says only how many (`ReferralWords.countsPrivacy`).
struct InviteFarmerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var referral: LoadState<OwnReferral> = .loading
    @State private var text = ReferralMessage.defaultText
    @State private var copied = false
    @State private var viberMissing = false

    var body: some View {
        RoutedStack {
            List {
                Section {
                    Text(ReferralWords.lead)
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(ReferralWords.ownFarm)
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .pageRow()
                switch referral {
                case .loading:
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 80)
                        .pageRow()
                case .failed(let message):
                    ErrorState(message: message) { await reload() }
                        .pageRow()
                case .loaded(let own, _):
                    if let url = own.url {
                        loaded(own, url: url)
                    } else {
                        ErrorState(message: UserMessage.text(for: URLError(.badServerResponse))) { await reload() }
                            .pageRow()
                    }
                }
            }
            .formList()
            .pageBackground()
            .inlineTitle(ReferralWords.title)
            .task { await load() }
            .floatingClose { dismiss() }
        }
    }

    @ViewBuilder
    private func loaded(_ own: OwnReferral, url: URL) -> some View {
        let message = ReferralMessage.compose(text, url: url)
        FormListSection(ReferralWords.message) {
            TextEditor(text: $text)
                .frame(minHeight: 110)
                .onChange(of: text) { _, new in
                    if new.count > ReferralMessage.maxLength {
                        text = String(new.prefix(ReferralMessage.maxLength))
                    }
                }
                .accessibilityLabel(ReferralWords.message)
            Text(ReferralWords.messageHint)
                .font(.footnote)
                .foregroundStyle(Palette.secondaryText)
        }
        Section {
            Button {
                sendViaViber(message)
            } label: {
                Label(ReferralWords.viber, systemImage: "paperplane")
            }
            .accessibilityInputLabels(A11y.spokenNames(ReferralWords.viber, "Viber"))
            ShareLink(item: message) {
                Label(ReferralWords.share, systemImage: "square.and.arrow.up")
            }
            // ShareLink reports no completion; the tap is what can be counted.
            .simultaneousGesture(TapGesture().onEnded { UsageEvents.shared.record(.referralShareNative) })
            .accessibilityInputLabels(A11y.spokenNames("Сподели", "Share"))
            Button {
                UIPasteboard.general.string = url.absoluteString
                copied = true
                UsageEvents.shared.record(.referralShareCopied)
            } label: {
                Label(copied ? ReferralWords.copied : ReferralWords.copy, systemImage: "doc.on.doc")
            }
            .accessibilityInputLabels(A11y.spokenNames(ReferralWords.copy, "Копирай", "Copy link"))
        } footer: {
            if viberMissing { SectionFooter(ReferralWords.viberMissing) }
        }
        Section {
            HStack(spacing: 6) {
                Text(ReferralWords.opened(own.opened))
                MetaSeparator()
                Text(ReferralWords.registered(own.registered))
            }
            .font(.footnote)
            .accessibilityElement(children: .combine)
        } footer: {
            SectionFooter(ReferralWords.countsPrivacy)
        }
    }

    private func sendViaViber(_ message: String) {
        guard let viber = ReferralMessage.viberURL(for: message) else { return }
        openURL(viber) { accepted in
            viberMissing = !accepted
            if accepted { UsageEvents.shared.record(.referralShareViber) }
        }
    }

    private func load() async {
        guard referral.value == nil else { return }
        do {
            referral = .loaded(try await ReferralsAPI.load(), .fresh)
        } catch {
            referral = .failed(UserMessage.text(for: error))
        }
    }

    private func reload() async {
        referral = .loading
        await load()
    }
}
