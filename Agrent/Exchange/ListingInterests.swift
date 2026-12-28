import Foundation
import Observation
import SwiftUI

/// The interests in your own listing, on the listing's screen, each answered
/// with «Приеми» or «Отхвърли» (#1002). The alert about a first interest
/// opens this screen, so the answer is here and not only on the web.
///
/// ── What the server allows (agri-saas `respondToInquiry`) ──
///
/// Only a waiting interest is answered, and only once. Accepting asks for an
/// ACTIVE listing, because it gives each side the other's contact; declining
/// works on any. The buttons are offered exactly where pressing them would
/// succeed.
enum InterestAnswer: String, Encodable, CaseIterable, Sendable {
    case accept = "ACCEPTED"
    case decline = "DECLINED"

    nonisolated static func offered(_ interest: ExchangeInquiryStatus, listing: ExchangeListingStatus,
                                    mayWrite: Bool) -> [InterestAnswer] {
        guard mayWrite, interest == .pending else { return [] }
        return listing == .active ? [.accept, .decline] : [.decline]
    }

    /// The interest's status once the server has taken the answer.
    var status: ExchangeInquiryStatus { self == .accept ? .accepted : .declined }

    var title: String { self == .accept ? "Приеми" : "Отхвърли" }

    /// Voice Control: the Bulgarian word first, as on every button.
    var spokenNames: [String] { A11y.spokenNames(title, self == .accept ? "Accept" : "Decline") }

    var confirmTitle: String {
        self == .accept ? "Да се приеме ли тази заявка?" : "Да се отхвърли ли тази заявка?"
    }

    /// The web's `acceptSharesContact` and `rejectDescription`, with the other
    /// side named by the listing's: on «Купува» the one who asked is a seller.
    func confirmMessage(side: ExchangeSide) -> String {
        let buys = side != .buy
        switch self {
        case .accept:
            return "С приемането споделяте контакта от тази обява с \(buys ? "купувача" : "продавача"), "
                + "а неговия — с Вас. Това не може да се отмени."
        case .decline:
            return "\(buys ? "Купувачът" : "Продавачът") ще бъде уведомен, че заявката му е отхвърлена. "
                + "Това не може да се отмени."
        }
    }

    /// Said once the server has taken it.
    var done: String { self == .accept ? "Заявката е приета." : "Заявката е отхвърлена." }
}

enum InterestText {
    static let title = "Интерес към обявата"
    static let empty = "Все още няма заявки."
    /// The farm's own list came back without this listing.
    static let unread = "Не успяхме да прочетем заявките по тази обява. Опитайте пак."
    /// No answer came, and the list could not be read after it either.
    static let unknown = "Не знаем дали отговорът Ви е записан. Отворете обявата отново, преди да опитате пак."
    /// The web's `contactHeading` and `contactMissing`.
    static func contactHeading(side: ExchangeSide) -> String {
        "Приета — свържете се с \(side == .buy ? "продавача" : "купувача")"
    }
    static func contactMissing(side: ExchangeSide) -> String {
        "\(side == .buy ? "Продавачът" : "Купувачът") не е посочил контакт. Той вижда Вашия."
    }
}

/// The interests, and the one answer in flight.
///
/// Read live from the farm's own list, the only answer that carries them, and
/// never kept on the phone: they are other people's messages and contacts.
@MainActor
@Observable
final class ListingInterests {
    struct Answering: Equatable {
        let interestID: String
        let answer: InterestAnswer
    }
    struct Failure: Equatable {
        let interestID: String
        let text: String
    }

    /// nil until read.
    private(set) var found: [ExchangeInquiry]?
    private(set) var readFailure: String?
    private(set) var sending: Answering?
    private(set) var failure: Failure?
    /// The sentence for VoiceOver after an answer the server took.
    private(set) var done: String?

    /// The newest read wins: one begun before an answer must not put its
    /// buttons back.
    @ObservationIgnored private var reads = 0
    @ObservationIgnored private let read: @MainActor () async throws -> [OwnExchangeListing]
    @ObservationIgnored private let send: @MainActor (String, InterestAnswer) async throws -> Void

    init(read: @escaping @MainActor () async throws -> [OwnExchangeListing] = {
             let data = try await APIClient.shared.data(for: ExchangeAPI.myListingsPath)
             return try await ExchangeAPI.decodeMyListings(from: data)
         },
         send: @escaping @MainActor (String, InterestAnswer) async throws -> Void = {
             try await ExchangeAPI.respondToInquiry($0, $1)
         }) {
        self.read = read
        self.send = send
    }

    /// True when the interests on screen are the server's of this moment. A
    /// failed read keeps the ones already shown.
    @discardableResult
    func load(listingID: String) async -> Bool {
        reads += 1
        let mine = reads
        let epoch = SessionEpoch.current
        do {
            let rows = try await read()
            guard mine == reads, SessionEpoch.isCurrent(epoch) else { return false }
            guard let own = rows.first(where: { $0.id == listingID }), own.inquiriesKnown else {
                readFailure = InterestText.unread
                return false
            }
            found = own.inquiries
            readFailure = nil
            // The list answers what «Не знаем» asked.
            if failure?.text == InterestText.unknown { failure = nil }
            return true
        } catch {
            // The screen left: not a failure to say.
            guard mine == reads, !Task.isCancelled, SessionEpoch.isCurrent(epoch) else { return false }
            readFailure = UserMessage.text(for: error)
            return false
        }
    }

    /// The confirmed answer, one at a time. The list is read again after it,
    /// whatever came back: an accepted interest brings the contact, and after
    /// a lost answer the list is what knows whether it was taken.
    func answer(_ answer: InterestAnswer, to interestID: String, listingID: String) async {
        guard sending == nil else { return }
        sending = Answering(interestID: interestID, answer: answer)
        failure = nil
        done = nil
        defer { sending = nil }
        let epoch = SessionEpoch.current
        do {
            try await send(interestID, answer)
            guard SessionEpoch.isCurrent(epoch) else { return }
            // Taken, even if the read after it fails.
            found = found?.map { $0.id == interestID ? $0.answered(answer.status) : $0 }
            await load(listingID: listingID)
            guard SessionEpoch.isCurrent(epoch) else { return }
            done = answer.done
        } catch {
            guard SessionEpoch.isCurrent(epoch) else { return }
            let known = await load(listingID: listingID)
            guard SessionEpoch.isCurrent(epoch) else { return }
            if known, found?.first(where: { $0.id == interestID })?.status == answer.status {
                done = answer.done
            } else {
                failure = Failure(interestID: interestID,
                                  text: !known && ChatPolicy.mayHaveArrived(error)
                                      ? InterestText.unknown : UserMessage.text(for: error))
            }
        }
    }
}

/// One section per interest, so each keeps its own two buttons beside its own
/// words.
struct ListingInterestsSections: View {
    let interests: ListingInterests
    let listingID: String
    let side: ExchangeSide
    let status: ExchangeListingStatus
    let mayWrite: Bool

    var body: some View {
        let found = interests.found ?? []
        ForEach(found) { interest in
            Section {
                rows(interest)
            } header: {
                SectionHeader { if interest.id == found.first?.id { Text(InterestText.title) } }
            }
        }
        // A failed read is said under the interests too: an accepted one has
        // no contact until the list is read, and «няма» would be a guess.
        if found.isEmpty || interests.readFailure != nil {
            Section {
                if let failure = interests.readFailure {
                    Text(failure)
                        .foregroundStyle(Palette.error)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Опитай пак") {
                        Task { await interests.load(listingID: listingID) }
                    }
                    .accessibilityInputLabels(A11y.Spoken.retry)
                } else if interests.found != nil {
                    Text(InterestText.empty).foregroundStyle(Palette.secondaryText)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("Зареждане")
                }
            } header: {
                SectionHeader { if found.isEmpty { Text(InterestText.title) } }
            }
        }
    }

    @ViewBuilder
    private func rows(_ interest: ExchangeInquiry) -> some View {
        InquiryRow(inquiry: interest, isWhole: true)
        if interest.contactShared {
            VStack(alignment: .leading, spacing: 4) {
                if let contact = interest.counterpartyContact?.recorded {
                    Text(InterestText.contactHeading(side: side)).font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                    Text(contact).textSelection(.enabled)
                } else {
                    Text(InterestText.contactMissing(side: side)).font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        ForEach(InterestAnswer.offered(interest.status, listing: status, mayWrite: mayWrite), id: \.self) { answer in
            InterestAnswerButton(answer: answer, interests: interests, interestID: interest.id,
                                 listingID: listingID, side: side)
        }
        if let failure = interests.failure, failure.interestID == interest.id {
            Text(failure.text)
                .font(.footnote)
                .foregroundStyle(Palette.error)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// «Приеми» or «Отхвърли» and its question, on the button that asks it, as
/// the listing's own «Оттегли» is.
private struct InterestAnswerButton: View {
    let answer: InterestAnswer
    let interests: ListingInterests
    let interestID: String
    let listingID: String
    let side: ExchangeSide
    @State private var asking = false

    var body: some View {
        Button(role: answer == .decline ? .destructive : nil) {
            asking = true
        } label: {
            HStack(spacing: 8) {
                Text(answer.title)
                    .foregroundStyle(answer == .decline ? AnyShapeStyle(Palette.destructive) : Palette.Gold.text)
                if interests.sending == ListingInterests.Answering(interestID: interestID, answer: answer) {
                    Spacer()
                    ProgressView()
                }
            }
        }
        .disabled(interests.sending != nil)
        .accessibilityInputLabels(answer.spokenNames)
        .confirmationDialog(answer.confirmTitle, isPresented: $asking, titleVisibility: .visible) {
            Button(answer.title, role: answer == .decline ? .destructive : nil) {
                Task {
                    await interests.answer(answer, to: interestID, listingID: listingID)
                    if let said = interests.done ?? interests.failure?.text {
                        AccessibilityNotification.Announcement(said).post()
                    }
                }
            }
            .accessibilityInputLabels(answer.spokenNames)
            Button("Отказ", role: .cancel) {}
                .accessibilityInputLabels(A11y.Spoken.cancel)
        } message: {
            Text(answer.confirmMessage(side: side))
        }
    }
}
