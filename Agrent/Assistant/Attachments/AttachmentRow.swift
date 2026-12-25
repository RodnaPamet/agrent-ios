import SwiftUI

/// The attached file at the end of the conversation (#911): what it was taken
/// for, and a button for every form it could go to instead. In the
/// conversation and not over the question's field: at the largest text sizes
/// it is taller than the screen, and here it scrolls.
struct AttachmentRow: View {
    let store: AttachmentStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let attached = store.attached {
                HStack(spacing: 8) {
                    Label(attached.file.name, systemImage: attached.file.isPhoto ? "photo" : "doc")
                        .font(.subheadline.weight(.medium))
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button(AttachmentText.remove, systemImage: "xmark.circle.fill", action: store.remove)
                        .labelStyle(.iconOnly)
                        .foregroundStyle(Palette.secondaryText)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                        .accessibilityInputLabels(A11y.spokenNames(AttachmentText.remove, "Махни", "Remove"))
                }
                switch attached.phase {
                case .recognising:
                    HStack(spacing: 8) {
                        ProgressView()
                        Text(AttachmentText.recognising)
                    }
                    .font(.subheadline)
                    .foregroundStyle(Palette.secondaryText)
                    .accessibilityElement(children: .combine)
                case .known(let form, let forms):
                    Text(form.map(AttachmentText.taken(for:)) ?? AttachmentText.ask)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(forms) { form in
                        Button { store.opened = form } label: {
                            Label(form.title, systemImage: form.icon)
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .accessibilityInputLabels(A11y.spokenNames(form.title, form.english))
                    }
                }
                if attached.file.needsRecognising {
                    Text(AttachmentText.notStored)
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let refusal = store.refusal {
                Label(refusal, systemImage: "exclamationmark.circle")
                    .font(.footnote)
                    .foregroundStyle(Palette.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: store.attached?.phase) { _, phase in
            // The question appears far from the paperclip.
            guard case .known(nil, _)? = phase else { return }
            AccessibilityNotification.Announcement(AttachmentText.ask).post()
        }
        .onChange(of: store.refusal) { _, refusal in
            if let refusal { AccessibilityNotification.Announcement(refusal).post() }
        }
    }
}
