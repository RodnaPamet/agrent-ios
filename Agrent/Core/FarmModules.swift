import Foundation
import Observation

/// Which modules the open farm has switched on, as «Дом»'s read last said
/// (`enabledModules`, agri-saas `/dashboard/ag`).
///
/// ── Unknown is not off ──
///
/// `nil` until that read has answered for THIS farm: a screen is then shown
/// and the server refuses it in words («Този модул не е включен…»). Hidden on
/// a guess, «Склад» would be missing for a farm that has it whenever «Дом»
/// was not read first.
@MainActor
@Observable
final class FarmModules {
    static let shared = FarmModules()

    static let inventory = "INVENTORY"
    /// The costs, the prices and the calculator.
    static let grain = "GRAIN"

    /// The farm the list below is about. Another farm's answer says nothing
    /// about this one.
    private var farm: String?
    private var names: Set<String> = []

    init() {}

    func adopt(_ modules: [String], for slug: String?) {
        guard let slug else { return }
        farm = slug
        names = Set(modules.map { $0.uppercased() })
    }

    /// Whether the open farm has `module`, or nil when nobody has said.
    func has(_ module: String) -> Bool? {
        guard let farm, farm == FarmPath.openSlug else { return nil }
        return names.contains(module.uppercased())
    }

    /// Offered unless it is KNOWN to be off.
    func offers(_ module: String) -> Bool { has(module) ?? true }

    /// Asks, when nobody has: «Дом» reads the modules only while one of its
    /// farm blocks is on, and a form that offers «Разходи» to a farm without
    /// them is refused as a whole.
    func loadIfUnknown() async {
        guard let slug = FarmPath.openSlug, has(Self.inventory) == nil else { return }
        let read = await CachedResource.load(DashboardAPI.agPath) { try await DashboardAPI.decodeAg(from: $0) }
        if let modules = read.value?.enabledModules { adopt(modules, for: slug) }
    }

    func reset() {
        farm = nil
        names = []
    }
}
