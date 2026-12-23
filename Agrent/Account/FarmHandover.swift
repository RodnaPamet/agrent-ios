import Foundation
import Observation
import SwiftUI

/// A sole owner is warned before deleting their account, and can hand each
/// farm over first (owner, 2026-12-22).
///
/// ── Why ──
///
/// Once the account goes, a farm whose only owner it was has nobody who can
/// invite people, change roles or delete it. So the deletion flow names those
/// farms first, and offers to make one of the other members the owner.
///
/// ── Never in the way ──
///
/// Skipping never blocks the deletion, and neither does a read that failed or
/// a server that doesn't have it (an older one answers 404): the ordinary
/// confirmation follows, as before. App Review expects deletion to be easy to
/// finish, and the grace period still protects against a mistake. The same
/// step is offered from the recovery screen: during the grace period the
/// farm can still be handed over.
///
/// ── Never fired from here ──
///
/// A handover changes who owns a farm. It is sent only by the person's tap:
/// never from development, CI or the screenshot runs, where every write is a
/// 501 that never leaves the process.
enum FarmHandoverAPI {
    static let farmsPath = "/api/account/deletion/farms"
    static let handoverPath = "/api/account/deletion/handover"

    /// A farm the caller is the only active owner of.
    struct Farm: Decodable, Equatable, Identifiable, Sendable {
        let tenantSlug: String
        let farmName: String
        /// Other active members, owners or not. Zero: the farm is the
        /// person's alone, and only mentioned.
        let otherActiveMembers: Int
        /// Those who can become owner. Empty for two reasons the answer
        /// tells apart: nobody eligible, or the farm's code still owed
        /// (`needsSecondFactor`).
        let candidates: [Candidate]
        /// Machine operators the server left out of `candidates`: the note
        /// that one can't own a farm is shown only when there are some.
        let excludedMechanisators: Int
        /// The farm's second factor is owed in this session, so the server
        /// lists nobody yet. The code is asked first, then the list is read
        /// again. Never "nobody can".
        let needsSecondFactor: Bool

        var id: String { tenantSlug }

        init(tenantSlug: String, farmName: String, otherActiveMembers: Int, candidates: [Candidate],
             excludedMechanisators: Int = 0, needsSecondFactor: Bool = false) {
            self.tenantSlug = tenantSlug
            self.farmName = farmName
            self.otherActiveMembers = otherActiveMembers
            self.candidates = candidates
            self.excludedMechanisators = excludedMechanisators
            self.needsSecondFactor = needsSecondFactor
        }

        private enum CodingKeys: String, CodingKey {
            case tenantSlug, farmName, otherActiveMembers, candidates, excludedMechanisators, needsSecondFactor
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            tenantSlug = try c.decode(String.self, forKey: .tenantSlug)
            let name = (try? c.decodeIfPresent(String.self, forKey: .farmName)) ?? nil
            farmName = name.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
                ?? tenantSlug
            // An unreadable person costs that person, never the farm.
            let people = (try? c.decodeIfPresent([Lossy<Candidate>].self, forKey: .candidates)) ?? nil
            candidates = (people ?? []).compactMap(\.value)
            otherActiveMembers = (try? c.decodeIfPresent(Int.self, forKey: .otherActiveMembers)).flatMap { $0 }
                ?? candidates.count
            // Newer fields, read tolerantly: missing or odd is 0 and false.
            excludedMechanisators = max(0, (try? c.decodeIfPresent(Int.self, forKey: .excludedMechanisators))
                .flatMap { $0 } ?? 0)
            needsSecondFactor = (try? c.decodeIfPresent(Bool.self, forKey: .needsSecondFactor)).flatMap { $0 } ?? false
        }
    }

    struct Candidate: Decodable, Equatable, Identifiable, Sendable {
        let userId: String
        let name: String?
        let role: String
        /// Optional: said when the name is missing or two share it, so the
        /// person can tell whom they are choosing.
        var email: String? = nil

        var id: String { userId }

        /// The server leaves machine operators out already; kept as a second
        /// line, since one handed over is refused
        /// (`HANDOVER_CANDIDATE_INELIGIBLE`).
        var canOwn: Bool { role != "MECHANISATOR" }

        /// The published name, trimmed, or nil.
        var givenName: String? {
            guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
            return name
        }

        /// The name, or what they are when they published none.
        var label: String { givenName ?? FarmHandoverText.person }

        /// As the picker says it, among `all`: name and role, and the email
        /// when the name is missing or another candidate has the same one.
        func choice(among all: [Candidate]) -> String {
            let twin = givenName.map { mine in all.contains { $0.userId != userId && $0.givenName == mine } } ?? true
            let mail = twin ? email?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
            return [label, ProfileView.roleLabel(role)?.lowercased(), mail.flatMap { $0.isEmpty ? nil : $0 }]
                .compactMap { $0 }.joined(separator: ", ")
        }
    }

    /// One element of a list, read past when it can't be.
    struct Lossy<T: Decodable & Sendable>: Decodable, Sendable {
        let value: T?
        init(from decoder: any Decoder) throws { value = try? T(from: decoder) }
    }

    struct Handover: Decodable, Equatable, Sendable {
        let tenantSlug: String
        let newOwnerUserId: String
    }

    private struct Answer: Decodable { let farms: [Lossy<Farm>] }

    /// The farms, or nil when they can't be known — an older server, a
    /// refusal, no connection — which the flow treats as "nothing to warn
    /// about" and goes on to the ordinary confirmation.
    static func farms() async -> [Farm]? {
        guard let data = try? await APIClient.shared.data(for: farmsPath) else { return nil }
        return decodeFarms(data)
    }

    static func decodeFarms(_ data: Data) -> [Farm]? {
        (try? JSONDecoder().decode(Answer.self, from: data))?.farms.compactMap(\.value)
    }

    struct HandoverBody: Encodable, Equatable, Sendable {
        let tenantSlug: String
        let newOwnerUserId: String
    }

    /// CHANGES WHO OWNS A FARM, on the person's tap only. The caller stays a
    /// member as ADMIN until the account is erased.
    static func handOver(tenantSlug: String, to userId: String) async throws -> Handover {
        try await APIClient.shared.post(handoverPath, body: HandoverBody(tenantSlug: tenantSlug, newOwnerUserId: userId),
                                        as: Handover.self)
    }
}

/// The farms and the person's choices, for one screen.
@MainActor
@Observable
final class FarmHandoverStore {
    /// nil until read, and for good when the read failed: nothing to show.
    private(set) var farms: [FarmHandoverAPI.Farm]?
    /// The chosen new owner, per farm.
    var chosen: [String: String] = [:]
    /// Farms handed over on this screen, with the new owner's name.
    private(set) var handedOver: [String: String] = [:]
    /// Farms that left the list after a handover whose answer was lost.
    /// The list proves only that nothing is needed before the deletion any
    /// more: handed over, another owner's account usable again, or the farm
    /// deleted, in those same seconds. So no new owner is named.
    private(set) var settled: Set<String> = []
    /// Farms whose lost answer the list could not settle either: «Провери
    /// отново» reads it again.
    private(set) var unchecked: Set<String> = []

    /// Nothing left to do for this farm: handed over on this screen, or
    /// gone from the list after a lost answer.
    func isDone(_ slug: String) -> Bool { handedOver[slug] != nil || settled.contains(slug) }
    private(set) var sending: String?
    private(set) var failure: [String: String] = [:]
    /// The farm whose second factor the handover was refused for: its code
    /// is asked for right here, then the handover is sent again.
    private(set) var owesFactor: String?
    /// The handover to send again once ITS farm's code is accepted: the farm
    /// and the person confirmed for it, pinned when the question was answered,
    /// so a choice changed meanwhile is never sent unasked. Kept apart from
    /// `owesFactor`, which the prompt's closing clears. Dropped when the
    /// prompt closes without a code, or another farm's code is asked for.
    @ObservationIgnored private(set) var retrying: (slug: String, userId: String)?

    /// A handover waiting for its one question: the farm, and whom it goes to,
    /// read from the choice when «Предай собствеността» was tapped.
    struct Confirmation: Identifiable, Equatable {
        let farm: FarmHandoverAPI.Farm
        let userId: String
        var id: String { farm.tenantSlug }
        var person: FarmHandoverAPI.Candidate? { farm.candidates.first { $0.userId == userId } }
    }
    /// The question on screen, if any.
    var confirming: Confirmation?

    @ObservationIgnored private let read: @MainActor () async -> [FarmHandoverAPI.Farm]?
    @ObservationIgnored private let send: @MainActor (String, String) async throws -> FarmHandoverAPI.Handover

    init(read: @escaping @MainActor () async -> [FarmHandoverAPI.Farm]? = { await FarmHandoverAPI.farms() },
         send: @escaping @MainActor (String, String) async throws -> FarmHandoverAPI.Handover = {
             try await FarmHandoverAPI.handOver(tenantSlug: $0, to: $1)
         }) {
        self.read = read
        self.send = send
    }

    func load() async {
        guard farms == nil else { return }
        farms = await read()
    }

    /// Read again after a farm's code was accepted: its candidates come now.
    /// A failed read keeps the list on screen.
    func reload() async {
        let epoch = SessionEpoch.current
        guard let fresh = await read(), SessionEpoch.isCurrent(epoch) else { return }
        farms = keepingDone(fresh)
    }

    /// The list read again, with the farms finished on this screen kept in
    /// their places: the server stops listing a farm once it has another
    /// owner, and «… вече е собственик» would vanish with it.
    private func keepingDone(_ fresh: [FarmHandoverAPI.Farm]) -> [FarmHandoverAPI.Farm] {
        var kept = fresh
        for (index, farm) in (farms ?? []).enumerated()
        where isDone(farm.tenantSlug) && !kept.contains(where: { $0.tenantSlug == farm.tenantSlug }) {
            kept.insert(farm, at: min(index, kept.endIndex))
        }
        return kept
    }

    /// «Въведете кода» on a farm whose code is owed before anyone is listed.
    func askFactor(for farm: FarmHandoverAPI.Farm) {
        if retrying?.slug != farm.tenantSlug { retrying = nil }
        owesFactor = farm.tenantSlug
    }

    /// «Предай собствеността»: the question, with the person chosen now.
    func confirm(_ farm: FarmHandoverAPI.Farm) {
        guard let userId = chosen[farm.tenantSlug] else { return }
        confirming = Confirmation(farm: farm, userId: userId)
    }

    /// Farms that will be left with nobody to run them, and have people in
    /// them: the confirmation names these.
    var unhandedShared: [FarmHandoverAPI.Farm] {
        (farms ?? []).filter { $0.otherActiveMembers > 0 && !isDone($0.tenantSlug) }
    }

    /// «Предай собствеността». True when the server made the change.
    /// `userId` is the person the question named; the current choice only
    /// where no question was asked (tests, and nothing else).
    @discardableResult
    func handOver(_ farm: FarmHandoverAPI.Farm, to confirmed: String? = nil) async -> Bool {
        guard sending == nil, let userId = confirmed ?? chosen[farm.tenantSlug],
              let person = farm.candidates.first(where: { $0.userId == userId }), person.canOwn else { return false }
        sending = farm.tenantSlug
        failure[farm.tenantSlug] = nil
        unchecked.remove(farm.tenantSlug)
        defer { sending = nil }
        let epoch = SessionEpoch.current
        do {
            _ = try await send(farm.tenantSlug, userId)
            guard SessionEpoch.isCurrent(epoch) else { return false }
            handedOver[farm.tenantSlug] = person.label
            return true
        } catch {
            guard SessionEpoch.isCurrent(epoch) else { return false }
            // A farm that asks for a second factor asks it of this too: said
            // with the farm's name, as the generic sentence has none.
            if case APIClient.APIError.http(403, "MFA_REQUIRED"?, _, _, _) = error {
                failure[farm.tenantSlug] = FarmHandoverText.needsSecondFactor(farm.farmName)
                owesFactor = farm.tenantSlug
                retrying = (farm.tenantSlug, userId)
            } else if Self.answerLost(error) {
                // «Not handed over» would be a claim the app cannot support:
                // the change may have been made. It says so, and asks the
                // server: the farm is still listed only while this person
                // owns it.
                failure[farm.tenantSlug] = FarmHandoverText.handoverUnknown(farm.farmName)
                return await settle(farm, epoch: epoch)
            } else {
                failure[farm.tenantSlug] = UserMessage.text(for: error)
            }
            return false
        }
    }

    /// After a handover whose answer was lost: the list read again decides.
    /// The server lists a farm while this person is an active owner and no
    /// other owner has a usable account (`listFarmsLeftWithoutOwner`). Gone
    /// from it, the farm needs nothing before the deletion, and its row says
    /// so in place, naming nobody, since the list doesn't say why it went.
    /// Still in it, it was not handed over and can be sent again. A failed
    /// read leaves «unknown» on screen, which stays true.
    private func settle(_ farm: FarmHandoverAPI.Farm, epoch: Int) async -> Bool {
        let slug = farm.tenantSlug
        guard let fresh = await read() else {
            guard SessionEpoch.isCurrent(epoch) else { return false }
            failure[slug] = FarmHandoverText.handoverUnknownStill(farm.farmName)
            unchecked.insert(slug)
            return false
        }
        guard SessionEpoch.isCurrent(epoch) else { return false }
        unchecked.remove(slug)
        guard !fresh.contains(where: { $0.tenantSlug == slug }) else {
            farms = keepingDone(fresh)
            failure[slug] = FarmHandoverText.handoverFailed
            return false
        }
        // Kept in its place, so the row can say who owns it now.
        var kept = keepingDone(fresh)
        let at = farms?.firstIndex(where: { $0.tenantSlug == slug }) ?? kept.endIndex
        kept.insert(farm, at: min(at, kept.endIndex))
        farms = kept
        failure[slug] = nil
        settled.insert(slug)
        return true
    }

    /// The row says «unknown»: the list is being read, or couldn't be.
    func isUncertain(_ slug: String) -> Bool { unchecked.contains(slug) || (sending == slug && failure[slug] != nil) }

    /// «Провери отново»: the list read once more, nothing sent.
    @discardableResult
    func checkAgain(_ farm: FarmHandoverAPI.Farm) async -> Bool {
        guard sending == nil, unchecked.contains(farm.tenantSlug) else { return false }
        sending = farm.tenantSlug
        defer { sending = nil }
        failure[farm.tenantSlug] = FarmHandoverText.handoverUnknown(farm.farmName)
        return await settle(farm, epoch: SessionEpoch.current)
    }

    /// The web's rule (#3792): no answer at all, a 401, a 5xx, or
    /// `FARM_NOT_OWNED` — which another device's handover, made first or by
    /// this very request, also answers — leaves whether it happened unknown.
    /// A definite refusal (a 409's ineligible candidate) is not read again.
    nonisolated static func answerLost(_ error: any Error) -> Bool {
        if error is URLError { return true }
        if case APIClient.APIError.notSignedIn = error { return true }
        if case APIClient.APIError.http(let status, let code, _, _, _) = error {
            return status == 401 || status >= 500 || code == "FARM_NOT_OWNED"
        }
        return false
    }
}

extension FarmHandoverStore {
    /// The code was accepted. A handover it was refused for goes again,
    /// already confirmed; otherwise the list is read again, now with the
    /// farm's candidates. The server recomputes what the session owes on
    /// every request, so no new tokens are needed first.
    ///
    /// Only for the farm whose code was accepted: a handover refused for
    /// another farm is not sent on this one's code.
    func factorAccepted(for slug: String?) async {
        owesFactor = nil
        guard let pinned = retrying, pinned.slug == slug,
              let farm = farms?.first(where: { $0.tenantSlug == pinned.slug }) else {
            retrying = nil
            await reload()
            return
        }
        retrying = nil
        await handOver(farm, to: pinned.userId)
    }

    /// The code prompt was closed without a code: the sentence stays, and
    /// nothing is sent later on another code.
    func factorDismissed() {
        owesFactor = nil
        retrying = nil
    }
}

/// The words: agri-saas #3792's `account.security.deletion.farms.*` at
/// 4ce82cb0e (its merge), but for `noLongerNeeded`, `choose` and `open`, the phone's
/// own.
enum FarmHandoverText {
    static let title = "Стопанства, които ще останат без собственик"
    static let why = "След изтриването стопанството ще остане без собственик. Администраторите запазват правата си и могат да канят хора и да променят роли, но никой няма да може да назначи нов собственик. Стопанството и записите му остават, но публичната му страница ще бъде свалена."
    /// The handover's answer was lost; the list is being read again.
    static func handoverUnknown(_ farm: String) -> String {
        "Не знаем дали „\(farm)“ е предадено — проверяваме."
    }
    /// …and that read failed too.
    static func handoverUnknownStill(_ farm: String) -> String {
        "Не успяхме да проверим дали „\(farm)“ е предадено. Проверете отново, преди да опитате пак."
    }
    static let checkAgain = "Провери отново"
    /// Read again after a lost answer: gone from the list. Neutral, because
    /// the list doesn't say whether the handover or something else did it.
    static let noLongerNeeded = "Стопанството вече има друг собственик или не изисква действие."
    /// Read again after a lost answer: still this person's farm.
    static let handoverFailed = "Собствеността не беше предадена. Опитайте отново или изберете друг човек."
    static let newOwner = "Нов собственик"
    static let choose = "Изберете"
    static let handOver = "Предай собствеността"
    static let continueWithout = "Продължи без предаване"
    static let mechanisatorCant = "Механизатор не може да стане собственик. Първо му дайте друга роля от „Членове“."
    /// While the deletion is pending roles can't be changed, so «first give
    /// them another role» alone would send the person to a refusal.
    static let mechanisatorCantPending = "Механизатор не може да стане собственик, а докато профилът Ви чака "
        + "изтриване, ролите не могат да се променят. За да предадете стопанството на него, първо отменете "
        + "изтриването, дайте му друга роля от „Членове“ и заявете изтриването отново."
    static func nobodyCan(_ farm: String) -> String {
        "В „\(farm)“ има други хора, но никой от тях не може да стане собственик в момента."
    }
    static func confirmTitle(name: String, farm: String) -> String {
        "\(name) да стане ли собственик на „\(farm)“?"
    }
    static let enterCode = "Въведи кода"
    static let confirmMessage = "Промяната важи веднага и новият собственик ще получи имейл за нея. "
        + "Ако после откажете изтриването на профила, тя няма да бъде отменена."
    static func needsSecondFactor(_ farm: String) -> String {
        "„\(farm)“ изисква код от приложението Ви за кодове. Въведете го, за да предадете собствеността."
    }
    static func alone(_ farm: String) -> String {
        "Само Вие сте в „\(farm)“. То ще остане без собственик, но в него няма други хора."
    }
    static func warning(_ farm: String) -> String {
        "Ако продължите, „\(farm)“ ще остане без собственик и никой няма да може да назначи нов."
    }
    static func handedOver(name: String, farm: String) -> String {
        "\(name) вече е собственик на „\(farm)“. Вие сте администратор до изтриването на профила."
    }
    /// A member with no name: the web's `unnamedMember` (#3792).
    static let person = "Член без име"
    /// On the recovery screen, to open the step.
    static let open = "Предай стопанствата си"
}

/// The step itself: one section per farm. Drawn only when there is a farm to
/// name, so a failed read shows nothing and the flow goes on as before.
struct FarmHandoverSections: View {
    @Bindable var store: FarmHandoverStore
    /// Shown while the deletion is pending (the recovery screen's sheet),
    /// where a mechanisator's role can't be changed first.
    var pending = false
    var body: some View {
        if let farms = store.farms, !farms.isEmpty {
            Section {
                Text(FarmHandoverText.why).fixedSize(horizontal: false, vertical: true)
            } header: {
                SectionHeader(FarmHandoverText.title)
            }
            .pageRow()
            ForEach(farms) { farm in
                farmSection(farm)
            }
        }
    }

    @ViewBuilder
    private func farmSection(_ farm: FarmHandoverAPI.Farm) -> some View {
        Section {
            if let name = store.handedOver[farm.tenantSlug] {
                Label(FarmHandoverText.handedOver(name: name, farm: farm.farmName), systemImage: "checkmark.circle")
                    .foregroundStyle(Palette.success)
                    .fixedSize(horizontal: false, vertical: true)
            } else if store.settled.contains(farm.tenantSlug) {
                Label(FarmHandoverText.noLongerNeeded, systemImage: "checkmark.circle")
                    .fixedSize(horizontal: false, vertical: true)
            } else if farm.otherActiveMembers == 0 {
                Text(FarmHandoverText.alone(farm.farmName)).fixedSize(horizontal: false, vertical: true)
            } else if farm.needsSecondFactor {
                // Nobody is listed until the farm's code is given — which is
                // not "nobody can".
                Text(FarmHandoverText.needsSecondFactor(farm.farmName)).fixedSize(horizontal: false, vertical: true)
                Button {
                    store.askFactor(for: farm)
                } label: {
                    Label(FarmHandoverText.enterCode, systemImage: "lock.shield")
                }
                .disabled(store.sending != nil)
                .accessibilityInputLabels(A11y.Spoken.enterFarmCode)
            } else if farm.candidates.filter(\.canOwn).isEmpty {
                Text(FarmHandoverText.nobodyCan(farm.farmName)).fixedSize(horizontal: false, vertical: true)
            } else {
                // The house menu row: a bare Picker's UIKit-drawn value cuts
                // a long name with its role and email (#160).
                let people = farm.candidates.filter(\.canOwn)
                MenuPicker(FarmHandoverText.newOwner, english: "New owner", selection: Binding(
                    get: { store.chosen[farm.tenantSlug] ?? "" },
                    set: { store.chosen[farm.tenantSlug] = $0.isEmpty ? nil : $0 }),
                    value: people.first { $0.userId == store.chosen[farm.tenantSlug] }?
                        .choice(among: people) ?? FarmHandoverText.choose) {
                    Text(FarmHandoverText.choose).tag("")
                    ForEach(people) { person in
                        Text(person.choice(among: people)).tag(person.userId)
                    }
                }
                Button {
                    store.confirm(farm)
                } label: {
                    if store.sending == farm.tenantSlug {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel(FarmHandoverText.handOver)
                    } else {
                        Label(FarmHandoverText.handOver, systemImage: "person.badge.key")
                    }
                }
                .disabled(store.sending != nil || store.chosen[farm.tenantSlug] == nil)
                .accessibilityInputLabels(A11y.Spoken.handOver)
                // The lost answer the list couldn't settle: read it again
                // before sending again, as the sentence below asks.
                if store.unchecked.contains(farm.tenantSlug) {
                    Button {
                        Task { await store.checkAgain(farm) }
                    } label: {
                        Label(FarmHandoverText.checkAgain, systemImage: "arrow.clockwise")
                    }
                    .disabled(store.sending != nil)
                    .accessibilityInputLabels(A11y.Spoken.checkHandoverAgain)
                }
            }
        } header: {
            SectionHeader(farm.farmName)
        } footer: {
            SectionFooter {
                VStack(alignment: .leading, spacing: 4) {
                    if !store.isDone(farm.tenantSlug), farm.otherActiveMembers > 0 {
                        Text(FarmHandoverText.warning(farm.farmName))
                    }
                    if !store.isDone(farm.tenantSlug), farm.excludedMechanisators > 0 {
                        Text(pending ? FarmHandoverText.mechanisatorCantPending : FarmHandoverText.mechanisatorCant)
                    }
                    if let failure = store.failure[farm.tenantSlug] {
                        // Unknown is a warning, as on the web: nothing is
                        // known to have failed.
                        Text(failure).foregroundStyle(store.isUncertain(farm.tenantSlug) ? Palette.warning : Palette.error)
                    }
                }
            }
        }
        .pageRow()
        .onChange(of: store.failure[farm.tenantSlug]) { _, failure in
            if let failure { AccessibilityNotification.Announcement(failure).post() }
        }
        .onChange(of: store.handedOver[farm.tenantSlug]) { _, name in
            if let name {
                AccessibilityNotification.Announcement(FarmHandoverText.handedOver(name: name, farm: farm.farmName))
                    .post()
            }
        }
        .onChange(of: store.settled.contains(farm.tenantSlug)) { _, done in
            if done { AccessibilityNotification.Announcement(FarmHandoverText.noLongerNeeded).post() }
        }
    }
}

/// The handover's question and its farm's code sheet, ONCE per list.
///
/// On the `List` itself, never on `ForEach(farms)` or a section: modifiers on
/// a ForEach go to every farm's section, so two farms carried two dialogs and
/// two sheets on one binding, and an accepted code ran its re-send twice. A
/// section is lazy too: with a few farms at a large text size it scrolls out
/// of the list while a dialog or sheet is bound to it.
struct FarmHandoverPrompts: ViewModifier {
    @Bindable var store: FarmHandoverStore
    /// The code a farm asks for, asked here: from the recovery screen there
    /// is no open farm whose prompt could ask it.
    @State private var factor = FarmSecondFactor(listens: false)

    func body(content: Content) -> some View {
        content
            // Once, before the write: whom, which farm, and that it holds
            // whatever becomes of the deletion.
            .confirmationDialog(confirmTitle, isPresented: Binding(
                get: { store.confirming != nil }, set: { if !$0 { store.confirming = nil } }),
                titleVisibility: .visible, presenting: store.confirming) { asked in
                Button(FarmHandoverText.handOver, role: .destructive) {
                    // The person the question named, not the choice later.
                    Task { await store.handOver(asked.farm, to: asked.userId) }
                }
                .accessibilityInputLabels(A11y.Spoken.handOver)
                Button("Отказ", role: .cancel) {}
                    .accessibilityInputLabels(A11y.Spoken.cancel)
            } message: { _ in
                Text(FarmHandoverText.confirmMessage)
            }
            .onChange(of: store.owesFactor) { _, slug in
                if let slug { factor.ask(for: slug) }
            }
            .sheet(item: $factor.owed, onDismiss: {
                // Closed by «Не сега» drops the re-send; closed by an
                // accepted code, the release below sends it.
                if factor.released == nil { store.factorDismissed() }
            }) { _ in
                FarmSecondFactorView(prompt: factor)
            }
            .onChange(of: factor.releases) {
                Task { await store.factorAccepted(for: factor.released) }
            }
    }

    private var confirmTitle: String {
        guard let asked = store.confirming, let person = asked.person else { return FarmHandoverText.handOver }
        return FarmHandoverText.confirmTitle(name: person.label, farm: asked.farm.farmName)
    }
}

extension View {
    func farmHandoverPrompts(_ store: FarmHandoverStore) -> some View {
        modifier(FarmHandoverPrompts(store: store))
    }
}

/// The step on its own page, from the recovery screen: the handover stays
/// possible while the deletion is pending.
struct FarmHandoverSheet: View {
    @Bindable var store: FarmHandoverStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                // Only the recovery screen opens this sheet. Its sections
                // set their own page rows; said here too, where the list is.
                FarmHandoverSections(store: store, pending: true)
                    .pageRow()
            }
            .pageBackground()
            .farmHandoverPrompts(store)
            .inlineTitle(FarmHandoverText.open)
            .floatingClose { dismiss() }
        }
        .interactiveDismissDisabled(store.sending != nil)
        // A sheet with «Затвори», as every one is, that a route may close.
        .closesForRoutes()
    }
}
