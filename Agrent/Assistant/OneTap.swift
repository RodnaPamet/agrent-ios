import Foundation
import Observation
import UIKit

/// What the assistant prepared and the person may save from the conversation
/// with one tap (owner, 2026-12-26: «Yes, for simple things»): a new task, a
/// note on a field, a comment on a task. Everything else keeps its form.
enum OneTap: Equatable, Sendable {
    case task(NewTaskAPI.Body, parcels: [String])
    case note(parcelID: String, body: String)
    case comment(taskID: String, body: String)

    /// nil when it is not one of the three, or when its form would not save it
    /// as it is: then it opens, and says what is in the way.
    init?(_ proposal: AssistantProposal) {
        guard proposal.opensForm else { return nil }
        switch proposal.draft {
        case .task(let fields):
            let draft = NewTaskDraft(seed: fields.seed)
            guard draft.problem == nil else { return nil }
            self = .task(draft.body, parcels: fields.parcels.map(\.id))
        case .fieldNote(let fields):
            let text = (fields.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard let parcel = fields.parcel, !text.isEmpty, text.count <= ParcelCommentsAPI.maxNote else { return nil }
            self = .note(parcelID: parcel.id, body: text)
        case .taskComment(let fields):
            guard let task = fields.task else { return nil }
            self = .comment(taskID: task.id, body: fields.text)
        default:
            return nil
        }
    }

    /// The write, by the person's tap only. The same key on every try, so one
    /// whose answer was lost is not a second record.
    func send(key: String) async throws {
        switch self {
        case .task(let body, let parcels):
            guard let id = try await NewTaskAPI.create(body, idempotencyKey: key) else {
                if parcels.isEmpty { return }
                throw RecordGone(text: OneTapWords.parcelsUnknown)
            }
            // A second try is given the first one's task, and a parcel that is
            // linked already answers so.
            let linked = await NewTaskSave.link(parcels, to: id) { parcel, task in
                try await TaskLinksAPI.linkParcel(parcel, to: task)
            }
            let missing = NewTaskSave.pending(chosen: Set(parcels), linked: linked).count
            if missing > 0 { throw RecordGone(text: NewTaskSave.partial(missing)) }
        case .note(let parcelID, let body):
            try await ParcelCommentsAPI.createNote(parcelID: parcelID, body: body, idempotencyKey: key)
        case .comment(let taskID, let body):
            try await WorkItemAPI.addComment(taskID, text: body, idempotencyKey: key)
        }
    }
}

/// The card's lines: everything that will be saved, since no form is read.
enum OneTapWords {
    struct Fact: Equatable { let name: String; let value: String }

    static let title: [String: String] = ["task": "Нова задача", "field_note": "Коментар за парцел",
                                          "task_comment": "Коментар по задача"]
    static let save = "Запази"
    static let open = "Отвори"
    static let undo = "Отмени"
    static let again = "Опитай пак"
    static let pending = "Записва се след няколко секунди."
    static let sending = "Записвам…"
    static let otherFarm = "Отворено е друго стопанство. Не е записано."
    static let parcelsUnknown = "Задачата е създадена, но парцелите не можаха да се добавят. Отворете я в „Задачи“."

    static func facts(_ proposal: AssistantProposal) -> [Fact] {
        switch proposal.draft {
        case .task(let fields):
            [("Какво", fields.title), ("Описание", fields.details),
             ("Срок", fields.dueOn.flatMap(BgDate.parseISODay).map(BgDate.full)),
             ("Къде", fields.parcels.isEmpty ? nil : fields.parcels.map(\.label).joined(separator: ", ")),
             ("Кой", fields.assignee.map { $0.said ?? NewTaskView.askerSaid } ?? "Без изпълнител")]
                .compactMap { name, value in value.flatMap { $0.isEmpty ? nil : Fact(name: name, value: $0) } }
        case .fieldNote(let fields):
            [Fact(name: "Парцел", value: fields.parcel?.label ?? ""), Fact(name: "Текст", value: fields.body ?? "")]
        case .taskComment(let fields):
            [Fact(name: "Задача", value: fields.task?.label ?? ""), Fact(name: "Текст", value: fields.text)]
        default: []
        }
    }
}

/// The saves tapped in the conversation: five seconds of «Отмени», and only
/// then the request — the rule of every delete in the app (`TaskRemoval`).
///
/// Not saved at once and taken back: a colleague would already have been told
/// of the task, and a comment on a task has no delete. So «Отмени» leaves
/// nothing behind.
///
/// One for the app, not the sheet's: closing the conversation inside the five
/// seconds must not lose what the person was told would be saved.
@MainActor
@Observable
final class OneTapSaves {
    static let shared = OneTapSaves()

    enum Stage: Equatable {
        case waiting, sending
        case failed(String)
    }

    private(set) var stages: [UUID: Stage] = [:]
    private(set) var saved: Set<UUID> = []
    /// Of the latest outcome, for the hand and for VoiceOver.
    private(set) var feedback = WriteFeedback()

    private struct Held { let action: OneTap; let key: String; let farm: String?; let session: Int }
    @ObservationIgnored private var held: [UUID: Held] = [:]
    @ObservationIgnored private var timers: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var session = 0
    @ObservationIgnored private let window: Duration
    @ObservationIgnored private let farm: @MainActor () -> String?
    @ObservationIgnored private let send: @MainActor (OneTap, String) async throws -> Void
    @ObservationIgnored private var leaving: NSObjectProtocol?

    init(window: Duration = TreatmentRemoval.window, farm: @escaping @MainActor () -> String? = { FarmPath.openSlug },
         send: @escaping @MainActor (OneTap, String) async throws -> Void = { try await $0.send(key: $1) }) {
        self.window = window
        self.farm = farm
        self.send = send
        // Leaving the app ends the five seconds: iOS may never give them back.
        leaving = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.sendAllNow() } }
    }

    func save(_ form: UUID, _ action: OneTap) {
        switch stages[form] {
        case .waiting, .sending: return
        case nil, .failed: break
        }
        guard !saved.contains(form) else { return }
        // The key of the first tap, kept while the same thing is tried again.
        let key = held[form].flatMap { $0.action == action ? $0.key : nil } ?? UUID().uuidString
        held[form] = Held(action: action, key: key, farm: farm(), session: session)
        stages[form] = .waiting
        timers[form] = Task {
            try? await Task.sleep(for: window)
            guard !Task.isCancelled else { return }
            await self.commit(form)
        }
    }

    /// Nothing was sent, and the card is as it was.
    func undo(_ form: UUID) {
        guard stages[form] == .waiting else { return }
        timers.removeValue(forKey: form)?.cancel()
        stages[form] = nil
        held[form] = nil
    }

    /// Another person's session begins: what waited is dropped, not sent as them.
    func reset() {
        session += 1
        timers.values.forEach { $0.cancel() }
        timers = [:]
        stages = [:]
        held = [:]
        saved = []
    }

    func sendAllNow() {
        for form in stages.filter({ $0.value == .waiting }).keys {
            timers.removeValue(forKey: form)?.cancel()
            let grace = AssistantKeepAlive()
            grace.begin()
            Task {
                await commit(form)
                grace.end()
            }
        }
    }

    /// For the tests: every save that was begun has ended.
    func settled() async {
        for timer in timers.values { await timer.value }
    }

    private func commit(_ form: UUID) async {
        guard stages[form] == .waiting, let held = held[form] else { return }
        timers[form] = nil
        // The request is built for the farm that is open: never another's.
        guard held.farm == farm() else {
            stages[form] = .failed(OneTapWords.otherFarm)
            feedback.refused()
            return
        }
        stages[form] = .sending
        do {
            try await send(held.action, held.key)
            guard held.session == session else { return }
            stages[form] = nil
            self.held[form] = nil
            saved.insert(form)
            feedback.saved()
        } catch {
            guard held.session == session else { return }
            stages[form] = .failed((error as? RecordGone)?.text ?? UserMessage.text(for: error))
            feedback.refused()
        }
    }
}
