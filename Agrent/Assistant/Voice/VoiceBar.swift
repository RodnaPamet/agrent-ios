import SwiftUI

/// The question's bar while the person speaks and while it becomes text.
struct VoiceBar: View {
    let dictation: VoiceDictation
    @Environment(\.accessibilityReduceMotion) private var still

    private var recording: Bool { dictation.phase == .recording }

    var body: some View {
        HStack(spacing: 8) {
            Button { dictation.cancel() } label: {
                Label(VoiceText.cancel, systemImage: "xmark")
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityInputLabels(A11y.spokenNames(VoiceText.cancel, "Откажи", "Cancel"))
            if recording {
                Image(systemName: "waveform")
                    .symbolEffect(.variableColor.iterative, isActive: !still)
                    .foregroundStyle(Palette.Gold.text)
                    .accessibilityHidden(true)
                // The clock is read from the recorder, which nothing observes.
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    Text("\(VoiceText.listening) \(VoiceText.clock(dictation.elapsed))").monospacedDigit()
                }
                .accessibilityLabel(VoiceText.listening)
            } else {
                ProgressView().accessibilityHidden(true)
                Text(VoiceText.working)
            }
            Spacer(minLength: 0)
            if recording {
                Button { dictation.finish() } label: {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Palette.onAccent)
                        .frame(width: 34, height: 34)
                        .background(Palette.Gold.fill, in: Circle())
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(VoiceText.done)
                .accessibilityInputLabels(A11y.spokenNames(VoiceText.done, "Край", "Done"))
            }
        }
        .foregroundStyle(Palette.Field.text)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .onChange(of: dictation.phase, initial: true) { _, phase in
            switch phase {
            case .recording: AccessibilityNotification.Announcement(VoiceText.listening).post()
            case .working: AccessibilityNotification.Announcement(VoiceText.working).post()
            default: break
            }
        }
    }
}

/// Why nothing was written, over the bar, and what can be done about it.
struct VoiceNotice: View {
    let dictation: VoiceDictation
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let said {
            VStack(alignment: .leading, spacing: 4) {
                Label(said, systemImage: "exclamationmark.circle")
                    .font(.footnote)
                    .foregroundStyle(Palette.warning)
                    .fixedSize(horizontal: false, vertical: true)
                if dictation.phase == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
                    Button(VoiceText.settings) { openURL(url) }
                        .frame(minHeight: 44)
                        .accessibilityInputLabels(A11y.spokenNames(VoiceText.settings, "Settings"))
                } else if case .failed(_, again: true) = dictation.phase {
                    Button(VoiceText.again) { dictation.finish() }
                        .frame(minHeight: 44)
                        .accessibilityInputLabels(A11y.spokenNames(VoiceText.again, "Пак", "Send again"))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onChange(of: said, initial: true) { AccessibilityNotification.Announcement(said).post() }
        }
    }

    private var said: String? { dictation.trouble }
}

extension VoiceDictation {
    /// Why nothing was written.
    var trouble: String? {
        switch phase {
        case .failed(let why, _): why
        case .denied: VoiceText.denied
        case .idle, .recording, .working: nil
        }
    }
}
