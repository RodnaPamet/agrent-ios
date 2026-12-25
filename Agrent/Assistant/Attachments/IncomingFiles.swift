import Foundation
import Observation

/// A file sent to the app from elsewhere (#911): «Отвори с Agrent» in Mail,
/// Viber or «Файлове». It goes on the conversation's paperclip, exactly as one
/// chosen there.
///
/// iOS hands the app a copy of its own, which is read once and deleted. The
/// file can arrive before anybody has signed in, or before their farm is open,
/// so it waits here in memory, and not for long: a phone left at the sign-in
/// screen must not give one person's file to the next.
@MainActor
@Observable
final class IncomingFiles {
    static let shared = IncomingFiles()

    struct Waiting {
        let id = UUID()
        let file: Result<AttachedFile, DocumentUploads.Refusal>
        let since: Date
    }

    static let lasts: TimeInterval = 10 * 60

    private(set) var waiting: Waiting?
    @ObservationIgnored private let now: () -> Date

    init(now: @escaping () -> Date = Date.init) { self.now = now }

    func receive(_ url: URL) {
        guard url.isFileURL else { return }
        waiting = Waiting(file: AttachedFile.file(at: url), since: now())
        // The copy iOS made, never the person's own file.
        if url.path.contains("/Documents/Inbox/") { try? FileManager.default.removeItem(at: url) }
    }

    /// Once, by the conversation that opens for it.
    func take() -> Result<AttachedFile, DocumentUploads.Refusal>? {
        defer { waiting = nil }
        guard let waiting, now().timeIntervalSince(waiting.since) <= Self.lasts else { return nil }
        return waiting.file
    }

    func forget() { waiting = nil }
}
