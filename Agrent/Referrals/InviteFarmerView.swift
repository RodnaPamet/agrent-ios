import SwiftUI
import UIKit

/// «Покани земеделец» (P10.5): the web's `/invite-farmer`, on the phone.
///
/// An editable Bulgarian message with the person's own link appended, sent
/// three ways — Viber (the way farmers here talk), the system share sheet,
/// or copied. Viber opens with the text filled in and the FARMER chooses who
/// receives it; nothing is sent from here on anybody's behalf.
///
/// Below it, the opens as a count and the farms that registered, by their
/// PUBLISHED name only (`ReferralWords.countsPrivacy`).
///
/// A SECOND, visibly separate section — for someone who may manage the farm's
/// members — sends the personal МЕХАНИЗАТОР invitation (owner ruling
/// 2026-12-20): one e-mail, once, seven days, the only one that grants.
struct InviteFarmerView: View {
    var canInviteMechanisator = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var referral: LoadState<OwnReferral> = .loading
    @State private var text = ReferralMessage.defaultText
    @State private var copied = false
    @State private var viberMissing = false
    @State private var mechEmail = ""
    @State private var mechBusy = false
    @State private var mechFailed = false
    @State private var mechCreated: (email: String, link: URL, emailed: Bool)?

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
                .formPageRow()
                switch referral {
                case .loading:
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 80)
                        .formPageRow()
                case .failed(let message):
                    ErrorState(message: message) { await reload() }
                        .formPageRow()
                case .loaded(let own, _):
                    if let url = own.url {
                        loaded(own, url: url)
                    } else {
                        ErrorState(message: UserMessage.text(for: URLError(.badServerResponse))) { await reload() }
                            .formPageRow()
                    }
                }
                if canInviteMechanisator {
                    mechanisatorSection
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
            SectionFooter {
                if viberMissing { Text(ReferralWords.viberMissing) }
            }
        }
        Section {
            HStack(spacing: 6) {
                Text(ReferralWords.opened(own.opened))
                MetaSeparator()
                Text(ReferralWords.registered(own.registered))
            }
            .font(.footnote)
            .accessibilityElement(children: .combine)
            ForEach(Array(own.farms.enumerated()), id: \.offset) { _, farm in
                if let name = farm.name {
                    Text(name)
                } else {
                    Text(ReferralWords.unpublishedFarm).foregroundStyle(Palette.secondaryText)
                }
            }
        } footer: {
            SectionFooter(ReferralWords.countsPrivacy)
        }
    }

    // MARK: - The personal mechanisator invitation

    @ViewBuilder
    private var mechanisatorSection: some View {
        FormListSection(ReferralWords.mechTitle) {
            Text(ReferralWords.mechLead)
                .font(.footnote)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Label(ReferralWords.mechPersonal, systemImage: "person.badge.key")
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
            TextField(ReferralWords.mechEmail, text: $mechEmail, prompt: .fieldPrompt("name@example.com"))
                .keyboardType(.emailAddress)
                .textContentType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel(ReferralWords.mechEmail)
            Button {
                Task { await createMechanisatorInvite() }
            } label: {
                if mechBusy {
                    ProgressView().accessibilityLabel(ReferralWords.mechCreate)
                } else {
                    Label(ReferralWords.mechCreate, systemImage: "person.badge.plus")
                }
            }
            .disabled(mechBusy || !MechanisatorInviteAPI.isValidEmail(mechEmail))
            .accessibilityInputLabels(A11y.spokenNames(ReferralWords.mechCreate, "Покани механизатор"))
            if mechFailed {
                Text(ReferralWords.mechFailed)
                    .font(.footnote)
                    .foregroundStyle(Palette.destructive)
            }
            if let created = mechCreated {
                let message = ReferralMessage.compose(MechanisatorInviteAPI.message(email: created.email), url: created.link)
                Text(ReferralWords.mechCreated(created.email, emailed: created.emailed))
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    sendViaViber(message, counted: false)
                } label: {
                    Label(ReferralWords.viber, systemImage: "paperplane")
                }
                .accessibilityInputLabels(A11y.spokenNames(ReferralWords.viber, "Viber"))
                ShareLink(item: message) {
                    Label(ReferralWords.share, systemImage: "square.and.arrow.up")
                }
                .accessibilityInputLabels(A11y.spokenNames("Сподели", "Share"))
            }
        }
    }

    private func createMechanisatorInvite() async {
        let email = mechEmail.trimmingCharacters(in: .whitespaces).lowercased()
        guard MechanisatorInviteAPI.isValidEmail(email) else { return }
        mechBusy = true
        mechFailed = false
        defer { mechBusy = false }
        do {
            let created = try await MechanisatorInviteAPI.create(email: email)
            guard let link = MechanisatorInviteAPI.link(from: created, base: Config.baseURL) else {
                mechFailed = true
                return
            }
            mechCreated = (email, link, created.emailSent == true)
            mechEmail = ""
        } catch {
            mechFailed = true
        }
    }

    private func sendViaViber(_ message: String) {
        sendViaViber(message, counted: true)
    }

    private func sendViaViber(_ message: String, counted: Bool) {
        guard let viber = ReferralMessage.viberURL(for: message) else { return }
        openURL(viber) { accepted in
            viberMissing = !accepted
            // Only the farm-owner invitation is a referral share.
            if accepted, counted { UsageEvents.shared.record(.referralShareViber) }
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
