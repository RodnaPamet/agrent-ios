import Foundation
import Observation

/// How this person is told about each of their farms (#926; agri-saas #3923):
/// at once, once a day, or not at all. The server's, for every device; the
/// switch above it in Профил is this phone's own permission.
enum FarmNotificationsAPI {
    static let path = "/api/account/notification-preferences"

    /// What this build cannot name stays what it is until another is chosen.
    enum Delivery: String, CaseIterable, Codable, Sendable {
        case immediate = "IMMEDIATE"
        case daily = "DAILY_DIGEST"
        case off = "DISABLED"

        var title: String {
            switch self {
            case .immediate: "Веднага"
            case .daily: "Веднъж дневно"
            case .off: "Изключени"
            }
        }

        /// The web's own sentences (`account.notificationPreferences`).
        var help: String {
            switch self {
            case .immediate: "Щом получите задача, предупреждение за полето, лично съобщение, съобщение в „Борса“, "
                + "интерес към Ваша обява, споменаване или отговор в канал, и когато скоро изтича договор за наем "
                + "или срок за доставка на зърно. От 22:00 до 06:00 не Ви безпокоим. Полученото през нощта идва "
                + "в 06:00, събрано: по едно за всяко стопанство и едно за съобщенията и каналите."
            case .daily: "Без отделни известия. В 07:15 получавате едно със споменаванията и отговорите в каналите. "
                + "Задачите, предупрежденията, изтичащите договори за наем и срокове за доставка, личните съобщения "
                + "и известията от „Борса“ не са в него, затова ги проверявайте в Agrent."
            case .off: "Никакви известия. Всичко Ви чака в Agrent."
            }
        }
    }

    struct Farm: Decodable, Equatable, Identifiable, Sendable {
        let farmId: String
        let farmName: String
        let delivery: String

        var id: String { farmId }
        var choice: Delivery? { Delivery(rawValue: delivery) }
    }

    private struct Answer: Decodable { let farms: [Farm] }

    struct Choice: Encodable, Equatable, Sendable {
        let farmId: String
        let delivery: Delivery
    }

    static func read() async throws -> [Farm] {
        try await APIClient.shared.get(path, as: Answer.self).farms
    }

    /// A write, by the person's tap only. Nothing in tests or A11yShots sends it.
    static func set(_ choice: Choice) async throws -> Farm {
        try await APIClient.shared.put(path, body: choice, as: Farm.self)
    }
}

/// The page's state: shown at once, put back with the reason if refused.
@MainActor
@Observable
final class FarmNotificationsStore {
    private(set) var farms: LoadState<[FarmNotificationsAPI.Farm]> = .loading
    /// The farm whose choice is on its way; the others stay usable.
    private(set) var saving: Set<String> = []
    private(set) var failure: String?

    @ObservationIgnored private let read: @MainActor () async throws -> [FarmNotificationsAPI.Farm]
    @ObservationIgnored private let send: @MainActor (FarmNotificationsAPI.Choice) async throws -> FarmNotificationsAPI.Farm

    init(read: @escaping @MainActor () async throws -> [FarmNotificationsAPI.Farm] = { try await FarmNotificationsAPI.read() },
         send: @escaping @MainActor (FarmNotificationsAPI.Choice) async throws -> FarmNotificationsAPI.Farm = {
             try await FarmNotificationsAPI.set($0)
         }) {
        self.read = read
        self.send = send
    }

    func load() async {
        do {
            farms = .loaded(try await read(), .fresh)
        } catch {
            guard !Task.isCancelled else { return }
            farms = .failed(UserMessage.text(for: error))
        }
    }

    func choose(_ delivery: FarmNotificationsAPI.Delivery, for farm: FarmNotificationsAPI.Farm) async {
        guard delivery != farm.choice, !saving.contains(farm.id) else { return }
        saving.insert(farm.id)
        failure = nil
        put(.init(farmId: farm.farmId, farmName: farm.farmName, delivery: delivery.rawValue))
        defer { saving.remove(farm.id) }
        do {
            put(try await send(.init(farmId: farm.farmId, delivery: delivery)))
        } catch {
            put(farm)
            failure = UserMessage.text(for: error)
        }
    }

    private func put(_ farm: FarmNotificationsAPI.Farm) {
        guard let list = farms.value else { return }
        farms = .loaded(list.map { $0.id == farm.id ? farm : $0 }, .fresh)
    }
}
