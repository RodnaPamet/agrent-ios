import Foundation
import Observation

/// The file attached in the conversation, from the paperclip to its form
/// (#911; owner, 2026-12-25: the AI recognises it, buttons when it is not
/// sure).
///
/// The recognised form opens by itself. The other forms stay under the file
/// afterwards, because a wrong guess has to be one tap to put right, and the
/// file is not picked again.
@MainActor
@Observable
final class AttachmentStore {
    enum Phase: Equatable {
        case recognising
        /// Which forms there are for it, and the one it was taken for.
        case known(AttachedForm?, [AttachedForm])
    }

    struct Attached: Equatable {
        let id = UUID()
        let file: AttachedFile
        var phase: Phase
    }

    typealias Recogniser = @Sendable (AttachedFile, _ words: String) async throws -> FileKindAPI.Answer

    private(set) var attached: Attached?
    /// Why the last one was not taken.
    private(set) var refusal: String?
    /// The form to show over the conversation.
    var opened: AttachedForm?

    /// Its form has saved it. It goes once that form is put away, not from
    /// under it.
    @ObservationIgnored private var saved = false
    @ObservationIgnored private let recognise: Recogniser

    init(recognise: @escaping Recogniser = { try await FileKindAPI.recognise($0, words: $1) }) {
        self.recognise = recognise
    }

    /// Takes a file, with what the person had written when they attached it.
    /// Any failure to recognise it is a question to them, never an error: they
    /// know what they attached.
    func take(_ file: AttachedFile, words: String, person: AttachedFile.Person) async {
        refusal = nil
        opened = nil
        saved = false
        let possible = file.possible(for: person)
        guard !possible.isEmpty else {
            attached = nil
            refusal = AttachmentText.nothingToDo
            return
        }
        guard file.needsRecognising, possible.count > 1 else {
            // Boundaries are boundaries, and a table is a table.
            let known: [AttachedForm] = [.boundaries, .table]
            let only = possible.first(where: known.contains) ?? (possible.count == 1 ? possible[0] : nil)
            attached = Attached(file: file, phase: .known(only, possible))
            opened = only
            return
        }
        let mine = Attached(file: file, phase: .recognising)
        attached = mine
        let answer = try? await recognise(file, words)
        // Taken away, or another attached, while the server looked.
        guard attached?.id == mine.id else { return }
        let forms = answer.map(\.opens).flatMap { $0.isEmpty ? nil : $0 } ?? possible
        attached?.phase = .known(answer?.form, forms)
        opened = answer?.form
    }

    func refuse(_ sentence: String) { refusal = sentence }

    func markSaved() { saved = true }

    func formClosed() { if saved { remove() } }

    func remove() {
        attached = nil
        refusal = nil
        opened = nil
        saved = false
    }
}

enum AttachmentText {
    static let attach = "Прикачи файл"
    static let camera = "Снимай"
    static let scan = "Сканирай документ"
    static let photos = "От снимките"
    static let files = "От файловете"
    static let remove = "Махни файла"
    static let recognising = "Разпознава се…"
    static let ask = "Какво да направя с файла?"
    static let notStored = "Снимките и PDF файловете се разпознават с изкуствен интелект. При разпознаването не се запазват."
    static let nothingToDo = "С Вашата роля файлове не се добавят в стопанството."
    static let unreadablePhoto = "Снимката не може да бъде прочетена."
    static let readingInvoice = "Фактурата се чете…"
    static let fileFromElsewhere = "Файл от друго приложение"
    static let noAssistant = "Файлът не може да бъде отворен тук. Агрент не е включен за Вас."
    /// A mechanisator, who has Агрент and no form for a file (#915).
    static let notYourRole = "Файлът не може да бъде отворен тук. Вашата роля не записва от файл."
    static let noConnection = "Файлът не може да бъде отворен без връзка. Опитайте отново, когато има."
    static let readingDelivery = "Разписката се чете…"
    static let checkGoods = "Отворете всяка стока, проверете я спрямо разписката и я запишете."
    static let deliveryUnknown = "Може вече да е записана. Отворете я и натиснете „Опитай пак“."
    static let loadingBlocks = "Зареждат се блоковете…"

    static func taken(for form: AttachedForm) -> String {
        "Приех го за: \(form.title.lowercasedFirst). Ако не е така, изберете друго."
    }
}

private extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
