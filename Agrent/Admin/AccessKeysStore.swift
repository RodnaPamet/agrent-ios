import Foundation

/// «Ключове за достъп»'s state (agri-saas #3463).
@MainActor
@Observable
final class AccessKeysStore {
    private(set) var keys: LoadState<[AccessKeysAdminAPI.Key]> = .loading
    private(set) var creating = false
    var failure: String?

    @ObservationIgnored private let fetch: @MainActor () async throws -> [AccessKeysAdminAPI.Key]
    @ObservationIgnored private let make: @MainActor (Int, String?) async throws -> [AccessKeysAdminAPI.Key]
    @ObservationIgnored private let cancel: @MainActor (String) async throws -> Void

    init(
        fetch: @escaping @MainActor () async throws -> [AccessKeysAdminAPI.Key] = { try await AccessKeysAdminAPI.list() },
        make: @escaping @MainActor (Int, String?) async throws -> [AccessKeysAdminAPI.Key] = {
            try await AccessKeysAdminAPI.generate(count: $0, note: $1)
        },
        cancel: @escaping @MainActor (String) async throws -> Void = { try await AccessKeysAdminAPI.revoke($0) }
    ) {
        self.fetch = fetch
        self.make = make
        self.cancel = cancel
    }

    func load() async {
        if keys.value == nil { keys = .loading }
        do {
            keys = .loaded(try await fetch(), .fresh)
        } catch {
            if keys.value == nil { keys = .failed(UserMessage.text(for: error)) }
            else { failure = UserMessage.text(for: error) }
        }
    }

    /// Make `count` keys with one note. Returns whether they were made; the
    /// list is read again either way, so it shows what the server holds.
    @discardableResult
    func create(count: Int, note: String) async -> Bool {
        guard !creating else { return false }
        creating = true
        defer { creating = false }
        do {
            _ = try await make(AccessKeysRules.clampedCount(count), AccessKeysRules.note(note))
            failure = nil
            await load()
            return true
        } catch {
            failure = UserMessage.text(for: error)
            return false
        }
    }

    func revoke(_ key: AccessKeysAdminAPI.Key) async {
        do {
            try await cancel(key.id)
            failure = nil
        } catch {
            failure = UserMessage.text(for: error)
        }
        await load()
    }
}
