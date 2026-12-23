import Foundation

/// When a list on screen reads again after a live signal (#900).
///
/// A signal says only that something changed, and the busy ones come every
/// few seconds, to every phone at once. So signals are gathered: the first
/// waits `settle` for company, and two reads are at least `spacing` apart. A
/// signal is never lost to the wait, since one that arrives during it is
/// covered by the read at its end.
///
/// `ready` is the screen's word that a read would be seen and would move
/// nothing under the reader: the list is on screen, at its top. While it is
/// false nothing is asked; the signal is owed, and paid when it turns true.
@MainActor
final class LiveRefresh {
    static let settle: Duration = .seconds(2)
    static let spacing: Duration = .seconds(30)

    /// Reads the list again. False when the answer was not shown (no signal,
    /// or the reader moved meanwhile): it stays owed for the next signal or
    /// the next time the list is ready, never retried on its own.
    var refresh: (@MainActor () async -> Bool)?

    var ready = false {
        didSet { if ready, !oldValue { arm() } }
    }

    private(set) var owed = false
    /// The wait and the read after it, one at a time.
    private(set) var pending: Task<Void, Never>?
    private var lastRead: ContinuousClock.Instant?
    private let pause: @MainActor (Duration) async -> Void
    private let now: @MainActor () -> ContinuousClock.Instant

    init(pause: @escaping @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) },
         now: @escaping @MainActor () -> ContinuousClock.Instant = { ContinuousClock.now }) {
        self.pause = pause
        self.now = now
    }

    func signal() {
        owed = true
        arm()
    }

    private func arm() {
        guard owed, ready, pending == nil else { return }
        let wait = lastRead.map { max(Self.settle, Self.spacing - $0.duration(to: now())) } ?? Self.settle
        pending = Task {
            await pause(wait)
            await read()
        }
    }

    private func read() async {
        // Turned away during the wait: still owed, and `ready` arms it again.
        guard ready, let refresh else { pending = nil; return }
        owed = false
        let shown = await refresh()
        lastRead = now()
        let signalled = owed
        if !shown { owed = true }
        pending = nil
        if signalled { arm() }
    }
}
