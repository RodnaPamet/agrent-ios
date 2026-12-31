import SwiftUI

/// «Фенофаза»: the stages of the chosen crop to pick from, each by its name
/// and its BBCH code («Братене (BBCH 21–29)»), or one of the person's own
/// (agri-saas #4123, owner 2026-12-31).
///
/// The words are the server's, and stored as they are: `text` holds what goes
/// out. Without a list, from a server before it or a crop not read, the stage
/// is typed as it was.
struct GrowthStageRows: View {
    @Binding var text: String
    let stages: [String]
    /// Nothing to choose from until the crop is.
    var waitsForCrop = false
    @State private var choice: Choice = .none

    enum Choice: Hashable {
        case none, stage(String), own

        init(_ text: String, in stages: [String]) {
            let written = text.trimmingCharacters(in: .whitespacesAndNewlines)
            self = written.isEmpty ? .none : stages.contains(written) ? .stage(written) : .own
        }

        var label: String {
            switch self {
            case .none: "—"
            case .stage(let stage): GrowthStageRows.shown(stage)
            case .own: GrowthStageRows.own
            }
        }
    }

    static let title = "Фенофаза"
    nonisolated static let own = "Друга…"
    static let cropFirst = "Първо изберете култура"

    var body: some View {
        if stages.isEmpty, !waitsForCrop {
            field(Self.title)
        } else {
            MenuPicker(Self.title, english: "Growth stage", selection: $choice,
                       value: waitsForCrop ? Self.cropFirst : choice.label) {
                Text("—").tag(Choice.none)
                ForEach(stages, id: \.self) { Text(Self.shown($0)).tag(Choice.stage($0)) }
                Text(Self.own).tag(Choice.own)
            }
            .disabled(waitsForCrop)
            .onChange(of: choice) { _, now in text = Self.text(after: now, from: text, in: stages) }
            .onChange(of: text, initial: true) { _, _ in follow() }
            .onChange(of: stages) { _, _ in follow() }
            if choice == .own, !waitsForCrop { field("Друга фенофаза") }
        }
    }

    /// «BBCH 21–29» on one line of a narrow menu. Shown only: what is stored
    /// keeps its plain space.
    nonisolated static func shown(_ stage: String) -> String {
        stage.replacingOccurrences(of: "BBCH ", with: "BBCH\u{00A0}")
    }

    private func field(_ name: String) -> some View {
        TextField(name, text: $text, prompt: .fieldPrompt(TreatmentFieldsView.phenophaseExample))
            .accessibilityInputLabels(A11y.spokenNames(name, "BBCH", "Growth stage"))
    }

    /// What was filled in elsewhere: the chat's stage, or a crop changed. The
    /// field for one's own stays open while it is emptied to be written again.
    private func follow() {
        let now = Choice(text, in: stages)
        if now == .none, choice == .own { return }
        choice = now
    }

    static func text(after choice: Choice, from text: String, in stages: [String]) -> String {
        switch choice {
        case .none: ""
        case .stage(let stage): stage
        case .own: stages.contains(text) ? "" : text
        }
    }
}
