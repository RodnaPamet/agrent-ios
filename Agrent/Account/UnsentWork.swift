import SwiftUI

/// Work this phone still holds and has not sent, said on «Изтриване на
/// профила» before the question (agri-saas #3796).
///
/// ── Why there ──
///
/// The request ends every session at once, so nothing queued here can be sent
/// after it. A farmer may not know that a spray recorded without signal is
/// still only on this phone.
///
/// ── A courtesy, never a gate ──
///
/// It says how many records, offers to send them first, and disables nothing:
/// the deletion stays one tap away whatever this shows.
///
/// ── One queue, one count ──
///
/// `OutboxStore.pending`, the banner's own list, for every farm this person
/// works on. Another person's records, parked on the same phone, are not in it.
struct UnsentWork: Equatable {
    /// Everything of this person's still on the phone.
    let count: Int
    /// Of those, what sending again would not send: refused by the server,
    /// waiting for a choice in its task, or everything while the server
    /// refuses this build (426).
    let stuck: Int
    /// «Първо синхронизирай» would send something now: not during a pause, not
    /// from a build the server refuses, not with only stuck records left.
    let canSend: Bool

    @MainActor
    init(_ outbox: OutboxStore) {
        count = outbox.pending.count
        stuck = outbox.isClientTooOld ? count : count - outbox.sendable.count
        canSend = !outbox.sendable.isEmpty && OutboxBanner.caption(for: outbox) == nil
    }

    /// The web's `account.security.deletion.unsent.waiting` and
    /// `waitingSomeStuck`, but for «записи»: the web's queue also holds
    /// photographs («промени и снимки»), the phone's holds none.
    var sentence: String? {
        guard count > 0 else { return nil }
        let figures = stuck > 0
            ? "записи: \(count), от тях в момента не могат да се изпратят: \(stuck)"
            : "записи: \(count)"
        return "На това устройство има Ваша работа, която още не е изпратена (\(figures)), "
            + "и ако изтриете профила си, тя няма да бъде изпратена."
    }

    /// The web's `sync`, `notAllSent` and `allSent`, word for word.
    static let sendFirst = "Първо синхронизирай"
    static let sending = "Синхронизиране"
    static let notAllSent = "Не всичко беше изпратено. Можете да опитате отново или да продължите с изтриването."
    /// `notAllSent` without its second sentence, for when there is no button
    /// to try again with. The phone's own: the web keeps its button.
    static let notAllSentNoRetry = "Не всичко беше изпратено."
    static let allSent = "Вашата работа, която чакаше на това устройство, е изпратена."

    /// What is said under the count once «Първо синхронизирай» has run.
    /// «Е изпратена» only for a pass that emptied the queue, and only while
    /// it is still empty; `sentAll` is nil when nothing was asked, or when the
    /// answer is not known.
    static func outcome(sentAll: Bool?, count: Int, canSend: Bool) -> String? {
        switch sentAll {
        case true? where count == 0: allSent
        case false? where count > 0: canSend ? notAllSent : notAllSentNoRetry
        default: nil
        }
    }
}

struct UnsentWorkSection: View {
    let outbox: OutboxStore
    /// The deletion is being sent: a pass started now would lose its session.
    let deleting: Bool
    @State private var sending = false
    @State private var sentAll: Bool?

    var body: some View {
        let work = UnsentWork(outbox)
        let outcome = UnsentWork.outcome(sentAll: sentAll, count: work.count, canSend: work.canSend)
        if work.count > 0 || outcome != nil {
            Section {
                if let sentence = work.sentence {
                    Label {
                        Text(sentence).fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
                    }
                    .foregroundStyle(Palette.warning)
                }
                if let outcome, !sending {
                    Text(outcome)
                        .foregroundStyle(work.count == 0 ? Palette.success : Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // Why nothing is being sent, in place of the button, exactly
                // as on the banner: a pause, or a build the server refuses.
                if let caption = OutboxBanner.caption(for: outbox), !sending {
                    Text(caption)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                } else if sending || !outbox.sendable.isEmpty {
                    // Only with something a pass would send: a refused record
                    // or a conflict is skipped by every pass.
                    Button {
                        Task { await send() }
                    } label: {
                        if sending {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .accessibilityLabel(UnsentWork.sending)
                        } else {
                            Label(UnsentWork.sendFirst, systemImage: "tray.and.arrow.up")
                        }
                    }
                    .disabled(sending || deleting)
                    .accessibilityInputLabels(A11y.Spoken.sendUnsentFirst)
                }
            }
            .pageRow()
        }
    }

    /// The outbox's own pass, and what came of it said aloud: the button the
    /// person pressed may be gone by then.
    private func send() async {
        sending = true
        sentAll = await outbox.flushToTheEnd()
        sending = false
        let left = UnsentWork(outbox)
        let said = [UnsentWork.outcome(sentAll: sentAll, count: left.count, canSend: left.canSend),
                    OutboxBanner.caption(for: outbox)]
            .compactMap { $0 }
        guard !said.isEmpty else { return }
        var line = AttributedString(said.joined(separator: " "))
        line.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(line).post()
    }
}
