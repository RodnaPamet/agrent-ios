import Foundation
import Observation

/// A cadastral parcel's owners (agri-saas #3474, owner 2026-12-09): the «i»
/// beside a parcel in «Парцели в блока».
///
/// What the server can lawfully give: companies, municipalities and the state
/// by name and ЕИК from КАИС open data; the PRIVATE owners as a count, because
/// КАИС masks their names at source; and the farm's own lessor from its own
/// lease records. A private owner's name is in the paid Имотен регистър, a
/// per-search service for the person searching — so the page copies the
/// number and opens the agency's portal rather than fetching anything.
enum ParcelOwnersAPI {
    static func path(_ cadastralId: String) -> String {
        "\(FarmPath.root)/cadastre/parcels/\(URLEscape.segment(cadastralId))/owners"
    }

    /// The Агенция по вписванията portal, where the farmer searches by
    /// property with their own account and fee.
    static let registerPortal = URL(string: "https://portal.registryagency.bg/")!

    struct Owners: Decodable, Equatable, Sendable {
        enum State: String, LenientDecodable, Sendable {
            case ready, pending, unavailable
            case unknown = "__unknown__"
            static var unknownCase: Self { .unknown }
        }

        struct Company: Decodable, Equatable, Sendable {
            let name: String
            let eik: String
            let rightType: String?
            let subjectKind: String?
        }

        struct Lease: Decodable, Equatable, Sendable {
            let lessorName: String?
            let lessorEik: String?
            let endDate: Date?
        }

        let cadastralId: String
        let state: State
        let companies: [Company]
        let privateOwners: Int
        let sourceDate: Date?
        let lease: Lease?
        let retryAfterSeconds: Int?
    }

    static func owners(_ cadastralId: String) async throws -> Owners {
        let data = try await APIClient.shared.data(for: path(cadastralId))
        return try await APIClient.shared.decode(data, as: Owners.self)
    }
}

/// The page's state: asks again while the settlement's register is fetched.
@MainActor
@Observable
final class ParcelOwnersStore {
    private(set) var owners: LoadState<ParcelOwnersAPI.Owners> = .loading

    @ObservationIgnored private let cadastralId: String
    @ObservationIgnored private let read: @MainActor (String) async throws -> ParcelOwnersAPI.Owners
    @ObservationIgnored private let pause: @Sendable (Int) async -> Void

    /// How many times a pending answer is asked again: a minute, at the
    /// server's suggested five seconds.
    static let retryBudget = 12

    init(
        cadastralId: String,
        read: @escaping @MainActor (String) async throws -> ParcelOwnersAPI.Owners = { try await ParcelOwnersAPI.owners($0) },
        pause: @escaping @Sendable (Int) async -> Void = { try? await Task.sleep(for: .seconds($0)) }
    ) {
        self.cadastralId = cadastralId
        self.read = read
        self.pause = pause
    }

    func load() async {
        owners = .loading
        for attempt in 0...Self.retryBudget {
            do {
                let answer = try await read(cadastralId)
                owners = .loaded(answer, .fresh)
                guard answer.state == .pending, attempt < Self.retryBudget, !Task.isCancelled else { return }
                await pause(max(answer.retryAfterSeconds ?? 5, 1))
            } catch {
                owners = .failed(UserMessage.text(for: error))
                return
            }
        }
    }
}

/// What the page says, in plain Bulgarian.
enum ParcelOwnersText {
    static let title = "Собственици"
    static let infoLabel = "Собственици на парцела"
    static let infoHint = "Отваря собствениците на този парцел"
    static let companies = "Собственици по КАИС"
    static let lease = "Вашият договор"
    static let register = "Частни собственици"
    static let loading = "Зареждане на собствениците…"
    static let pending = "Регистърът на собствеността за това населено място се изтегля от КАИС. Изчакайте малко."
    static let unavailable = "КАИС не отговаря в момента. Опитайте отново по-късно."
    static let none = "КАИС не посочва собственик за този парцел."
    static let privateNote = "КАИС не публикува имената на частните собственици. Може да ги проверите в Имотния регистър с Ваш профил и срещу такса."
    static let openRegister = "Провери в Имотния регистър"
    static let openRegisterHint = "Копира номера на парцела и отваря портала на Агенцията по вписванията"
    static let copied = "Номерът е копиран. Поставете го в търсенето по имот."
    static let close = "Готово"
    static let lessor = "Наемодател"

    static func privateOwners(_ n: Int) -> String {
        n == 1 ? "Частно лице" : "\(n) частни лица"
    }

    static func eik(_ eik: String) -> String { "ЕИК \(eik)" }

    static func until(_ date: Date) -> String { "до \(BgDate.full(date))" }

    static func source(_ date: Date) -> String { "Данни от КАИС към \(BgDate.full(date))" }
}

/// A parcel is its cadastral number: what the «i» sheet is keyed on.
extension CadastreParcel: Identifiable {
    var id: String { upi }
}
