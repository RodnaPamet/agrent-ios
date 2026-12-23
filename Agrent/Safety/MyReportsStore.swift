import Foundation
import Observation

/// The list behind «Моите сигнали» (agri-saas #3876).
@MainActor
@Observable
final class MyReportsStore {
    private(set) var reports: LoadState<[MyReport]> = .loading

    @ObservationIgnored private let read: @MainActor () async throws -> [MyReport]

    init(read: @escaping @MainActor () async throws -> [MyReport] = { try await SafetyAPI.reports() }) {
        self.read = read
    }

    func load() async {
        do {
            reports = .loaded(try await read(), .fresh)
        } catch {
            reports = .failed(UserMessage.text(for: error))
        }
    }
}
