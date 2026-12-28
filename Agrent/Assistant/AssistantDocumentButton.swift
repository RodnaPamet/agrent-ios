import QuickLook
import SwiftUI

/// The download the assistant offered (#661): its label on a button; a tap
/// makes the file and opens it in Quick Look, where Share is. A campaign can
/// take a while, so the button turns into a spinner and stays put. An empty
/// period says so in the Дневник's own words.
struct AssistantDocumentButton: View {
    let document: AssistantDocument
    /// It is up over the conversation.
    let onShown: () -> Void
    @State private var making = false
    @State private var file: URL?
    @State private var failure: String?

    var body: some View {
        AssistantActionRow(title: document.label, icon: "doc.richtext", note: failure, warns: true,
                           trailing: "square.and.arrow.down", busy: making,
                           spoken: A11y.spokenNames(document.label, "Файл", "PDF")) { Task { await make() } }
        .accessibilityHint(failure ?? AssistantDocumentText.hint)
        .quickLookPreview($file)
        // A pack of boundaries or a contract is not left behind.
        .onChange(of: file) { _, now in if now == nil { ExportsAPI.removeKept() } else { onShown() } }
    }

    private func make() async {
        guard !making else { return }
        making = true
        failure = nil
        defer { making = false }
        do {
            file = try await AssistantDocumentAPI.make(document)
        } catch {
            let sentence = AssistantDocumentAPI.failure(error, for: document)
            failure = sentence
            AccessibilityNotification.Announcement(sentence).post()
        }
    }
}

enum AssistantDocumentText {
    static let hint = "Прави файла и го отваря"
}
