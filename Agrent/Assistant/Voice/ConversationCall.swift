import AppIntents
import Observation

/// «Разговор» asked for from outside the app (#913): the iPhone's Action button,
/// a shortcut, or Spotlight. The press is the person's own, as the tap in the chat
/// is, and iOS asks for the phone to be unlocked first.
///
/// It waits for the chat to open, and not for long: a microphone that opens
/// minutes later, over a form just finished, was asked for by nobody.
@MainActor
@Observable
final class ConversationCall {
    static let shared = ConversationCall()
    static let lasts: TimeInterval = 60

    private(set) var since: Date?
    @ObservationIgnored private let now: () -> Date

    init(now: @escaping () -> Date = Date.init) { self.now = now }

    func ask() { since = now() }

    /// Once, by the chat that opens for it.
    func take() -> Bool {
        defer { since = nil }
        guard let since else { return false }
        return now().timeIntervalSince(since) <= Self.lasts
    }

    func forget() { since = nil }
}

struct StartConversationIntent: AppIntent {
    static let title: LocalizedStringResource = "Разговор с Агрент"
    static let description = IntentDescription("Отваря Агрент и започва да слуша.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        ConversationCall.shared.ask()
        return .result()
    }
}

/// Offered by iOS without anything to set up: under «Бърза команда» for the
/// Action button, and in Spotlight.
struct AgrentShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartConversationIntent(),
                    phrases: ["Разговор с \(.applicationName)", "Talk to \(.applicationName)"],
                    shortTitle: "Разговор", systemImageName: "waveform.badge.mic")
    }
}
