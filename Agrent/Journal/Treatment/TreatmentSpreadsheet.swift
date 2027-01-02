import SwiftUI

/// «Изтегли Excel» for a spraying, from its entry's screen (owner, 2027-01-02):
/// its rows of «Дневник (Excel)», through the share sheet. The read's state lives
/// here and not in the bar, as the PDF's does (`TreatmentDocument`).
@MainActor
@Observable
final class TreatmentSpreadsheet {
    private(set) var downloading = false
    private(set) var failure: String?
    /// The file while the share sheet shows it; nil closes the sheet.
    var shared: ExportsSheet.SharedFile?

    @ObservationIgnored private let read: @MainActor (String) async throws -> URL

    init(read: @escaping @MainActor (String) async throws -> URL = { try await SprayRecordsAPI.download(treatment: $0) }) {
        self.read = read
    }

    func download(_ handle: String) async {
        guard !downloading else { return }
        downloading = true
        failure = nil
        defer { downloading = false }
        do {
            shared = ExportsSheet.SharedFile(url: try await read(handle))
        } catch SprayRecordsAPI.Failure.notAFile {
            failure = SprayRecordsWords.notAFile
        } catch {
            failure = UserMessage.text(for: error)
        }
    }
}
