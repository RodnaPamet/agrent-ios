import SwiftUI

/// A delivery note read into its goods (#3899): each opens «Нова доставка»
/// filled, and is ticked once it is saved.
struct AttachedDelivery: View {
    let file: AttachedFile
    let onSaved: () -> Void

    @State private var note: DeliveryNote?
    @State private var failure: String?
    @State private var opened: DeliveryNote.Line?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let note {
                    goods(note)
                } else if let failure {
                    ErrorState(message: failure) { await read() }
                } else {
                    ProgressView(AttachmentText.readingDelivery)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .pageBackground()
            .inlineTitle(AttachedForm.delivery.title)
            .floatingClose { dismiss() }
        }
        // A link or a notification closes it to show where it leads (#714).
        .closesForRoutes()
        .task { if note == nil { await read() } }
        .onDisappear { note?.putAway() }
        .sheet(item: $opened) { line in
            StockReceiptView(form: line.form, onSaved: { if note?.allSaved == true { onSaved() } })
        }
    }

    private func goods(_ note: DeliveryNote) -> some View {
        List {
            FormListSection("Стоки") {
                Text(AttachmentText.checkGoods)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(note.warnings, id: \.code) { warning in
                    Label(DeliveryNoteScan.text(warning), systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(Palette.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(note.lines) { row($0) }
            }
        }
        .formList()
        .pageBackground()
    }

    private func row(_ line: DeliveryNote.Line) -> some View {
        Button { opened = line } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.name).font(.body.weight(.semibold))
                    Text(line.amount).font(.subheadline).foregroundStyle(Palette.secondaryText)
                    if line.isUnknown {
                        Text(AttachmentText.deliveryUnknown).font(.footnote).foregroundStyle(Palette.warning)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: line.isSaved ? "checkmark.circle.fill" : "chevron.right")
                    .foregroundStyle(line.isSaved ? Palette.Gold.text : AnyShapeStyle(Palette.secondaryText))
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(line.isSaved ? AssistantText.saved : "")
        .accessibilityInputLabels(A11y.spokenNames(line.name, "Продукт", "Product"))
    }

    private func read() async {
        failure = nil
        if let unanswered = DeliveryNote.unanswered {
            note = unanswered
            return
        }
        do {
            let scan = try await DeliveryNoteAPI.scan(file.upload)
            note = DeliveryNote(scan)
        } catch {
            guard !Task.isCancelled else { return }
            failure = UserMessage.text(for: error)
        }
    }
}
