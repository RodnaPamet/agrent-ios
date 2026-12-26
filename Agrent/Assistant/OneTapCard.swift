import SwiftUI

/// A task, a note or a comment as it will be saved, with «Запази» under it.
/// «Отвори» is the form, for a change.
struct OneTapCard: View {
    let form: PreparedForm
    let action: OneTap
    let open: () -> Void
    @State private var saves = OneTapSaves.shared
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text(OneTapWords.title[form.proposal.kind] ?? "")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.Gold.text)
                ForEach(OneTapWords.facts(form.proposal), id: \.name) { fact in
                    Text("\(Text(fact.name + ": ").foregroundStyle(Palette.secondaryText))\(fact.value)")
                        .font(.subheadline)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            footer
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.Surface.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onChange(of: saves.stages[form.id]) { _, stage in
            if case .failed(let why) = stage { AccessibilityNotification.Announcement(why).post() }
        }
    }

    @ViewBuilder
    private var footer: some View {
        switch saves.stages[form.id] {
        case nil:
            buttons(OneTapWords.save, spoken: A11y.Spoken.save)
        case .waiting:
            said(OneTapWords.pending)
            Button(OneTapWords.undo) { saves.undo(form.id) }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .accessibilityInputLabels(A11y.spokenNames(OneTapWords.undo, "Undo"))
        case .sending:
            HStack(spacing: 8) {
                ProgressView()
                said(OneTapWords.sending)
            }
            .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
        case .failed(let why):
            Text(why)
                .font(.footnote)
                .foregroundStyle(Palette.warning)
                .fixedSize(horizontal: false, vertical: true)
            buttons(OneTapWords.again, spoken: A11y.spokenNames(OneTapWords.again, "Try again"))
        }
    }

    private func buttons(_ title: String, spoken: [String]) -> some View {
        AdaptiveRow(spacing: 12) {
            Button(title) {
                saves.save(form.id, action)
                AccessibilityNotification.Announcement(OneTapWords.pending).post()
            }
            .prominentButton()
            .frame(minHeight: 44)
            .accessibilityInputLabels(spoken)
            Button(OneTapWords.open, action: open)
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .accessibilityInputLabels(A11y.spokenNames(OneTapWords.open, "Open"))
        }
    }

    private func said(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Palette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }
}
