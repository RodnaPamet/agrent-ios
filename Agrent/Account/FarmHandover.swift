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
        let candidates: [Candidate]

        var id: String { tenantSlug }

        init(tenantSlug: String, farmName: String, otherActiveMembers: Int, candidates: [Candidate]) {
            self.tenantSlug = tenantSlug
            self.farmName = farmName
            self.otherActiveMembers = otherActiveMembers
            self.candidates = candidates
        }

        private enum CodingKeys: String, CodingKey { case tenantSlug, farmName, otherActiveMembers, candidates }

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
        }
    }

    struct Candidate: Decodable, Equatable, Identifiable, Sendable {
        let userId: String
        let name: String?
        let role: String

        var id: String { userId }

        /// A machine operator can't own a farm: the server refuses it
        /// (`HANDOVER_CANDIDATE_INELIGIBLE`), so it isn't offered.
        var canOwn: Bool { role != "MECHANISATOR" }

        /// The name, or what they are when they published none.
        var label: String {
            guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
                return FarmHandoverText.person
            }
            return name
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
    private(set) var sending: String?
    private(set) var failure: [String: String] = [:]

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

    /// Farms that will be left with nobody to run them, and have people in
    /// them: the confirmation names these.
    var unhandedShared: [FarmHandoverAPI.Farm] {
        (farms ?? []).filter { $0.otherActiveMembers > 0 && handedOver[$0.tenantSlug] == nil }
    }

    /// «Предай собствеността». True when the server made the change.
    @discardableResult
    func handOver(_ farm: FarmHandoverAPI.Farm) async -> Bool {
        guard sending == nil, let userId = chosen[farm.tenantSlug],
              let person = farm.candidates.first(where: { $0.userId == userId }), person.canOwn else { return false }
        sending = farm.tenantSlug
        failure[farm.tenantSlug] = nil
        defer { sending = nil }
        let epoch = SessionEpoch.current
        do {
            _ = try await send(farm.tenantSlug, userId)
            guard SessionEpoch.isCurrent(epoch) else { return false }
            handedOver[farm.tenantSlug] = person.label
            return true
        } catch {
            guard SessionEpoch.isCurrent(epoch) else { return false }
            failure[farm.tenantSlug] = UserMessage.text(for: error)
            return false
        }
    }
}

/// The words. DRAFT: the web PR's strings replace them when they land.
enum FarmHandoverText {
    static let title = "Стопанства, които ще останат без собственик"
    static let why = "След изтриването никой няма да може да управлява стопанството: да кани хора, да променя роли или да го изтрие."
    static let newOwner = "Нов собственик"
    static let choose = "Изберете"
    static let handOver = "Предай собствеността"
    static let continueWithout = "Продължи без предаване"
    static let mechanisatorCant = "Механизатор не може да стане собственик. Първо му дайте друга роля от „Членове“."
    static func alone(_ farm: String) -> String {
        "Само Вие сте в „\(farm)“. То ще остане без собственик, но в него няма други хора."
    }
    static func warning(_ farm: String) -> String {
        "Ако продължите, никой няма да може да управлява „\(farm)“."
    }
    static func handedOver(name: String, farm: String) -> String {
        "\(name) вече е собственик на „\(farm)“. Вие сте администратор до изтриването на профила."
    }
    /// A member with no published name, as a channel post names one.
    static let person = "Потребител"
    /// On the recovery screen, to open the step.
    static let open = "Предай стопанствата си"
}

/// The step itself: one section per farm. Drawn only when there is a farm to
/// name, so a failed read shows nothing and the flow goes on as before.
struct FarmHandoverSections: View {
    @Bindable var store: FarmHandoverStore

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
            } else if farm.otherActiveMembers == 0 || farm.candidates.isEmpty {
                Text(FarmHandoverText.alone(farm.farmName)).fixedSize(horizontal: false, vertical: true)
            } else {
                Picker(FarmHandoverText.newOwner, selection: Binding(
                    get: { store.chosen[farm.tenantSlug] ?? "" },
                    set: { store.chosen[farm.tenantSlug] = $0.isEmpty ? nil : $0 })) {
                    Text(FarmHandoverText.choose).tag("")
                    ForEach(farm.candidates.filter(\.canOwn)) { person in
                        Text(person.label).tag(person.userId)
                    }
                }
                .accessibilityInputLabels(A11y.Spoken.newOwner)
                Button {
                    Task { await store.handOver(farm) }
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
            }
        } header: {
            SectionHeader(farm.farmName)
        } footer: {
            SectionFooter {
                VStack(alignment: .leading, spacing: 4) {
                    if store.handedOver[farm.tenantSlug] == nil, farm.otherActiveMembers > 0 {
                        Text(FarmHandoverText.warning(farm.farmName))
                    }
                    if store.handedOver[farm.tenantSlug] == nil, farm.candidates.contains(where: { !$0.canOwn }) {
                        Text(FarmHandoverText.mechanisatorCant)
                    }
                    if let failure = store.failure[farm.tenantSlug] {
                        Text(failure).foregroundStyle(Palette.error)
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
                FarmHandoverSections(store: store)
            }
            .pageBackground()
            .inlineTitle(FarmHandoverText.open)
            .floatingClose { dismiss() }
        }
        .interactiveDismissDisabled(store.sending != nil)
        // A sheet with «Затвори», as every one is, that a route may close.
        .closesForRoutes()
    }
}
