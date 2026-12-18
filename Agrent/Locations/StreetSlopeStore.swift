import Foundation
import Observation

/// The street search and the chosen street's slope (agri-saas #3597).
@MainActor
@Observable
final class StreetSlopeStore {
    enum Search: Equatable {
        case idle
        case searching
        case found([StreetSearch.Street])
        case failed(String)
    }

    enum Slope: Equatable {
        case none
        case reading
        case read(StreetSlope)
        case failed(String)
    }

    private(set) var search: Search = .idle
    private(set) var slope: Slope = .none

    private let searchStreets: @Sendable (String) async throws -> StreetSearch
    private let readSlope: @Sendable (String) async throws -> StreetSlope

    init(
        searchStreets: @escaping @Sendable (String) async throws -> StreetSearch = { try await StreetSlopeAPI.search($0) },
        readSlope: @escaping @Sendable (String) async throws -> StreetSlope = { try await StreetSlopeAPI.slope($0) }
    ) {
        self.searchStreets = searchStreets
        self.readSlope = readSlope
    }

    /// The server takes 3–200 characters.
    static func canSearch(_ query: String) -> Bool {
        let n = query.trimmingCharacters(in: .whitespacesAndNewlines).count
        return n >= 3 && n <= 200
    }

    func find(_ query: String) async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.canSearch(q) else { return }
        search = .searching
        slope = .none
        do {
            search = .found(try await searchStreets(q).streets)
        } catch {
            search = .failed(Self.message(for: error))
        }
    }

    func choose(_ street: StreetSearch.Street) async {
        slope = .reading
        do {
            slope = .read(try await readSlope(street.osmId))
        } catch {
            slope = .failed(Self.message(for: error))
        }
    }

    /// Back to the list of streets.
    func clearChoice() { slope = .none }

    /// The busy answer is its own sentence: it tells the user to wait, not
    /// that something broke.
    static func message(for error: Error) -> String {
        if case APIClient.APIError.http(_, let code, _, _, _) = error, code == StreetSlopeAPI.busyCode {
            return StreetSlopeWords.busy
        }
        return UserMessage.text(for: error)
    }
}
