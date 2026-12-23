import SwiftUI

/// «Изтрий» in the menu of my own post.
struct DeletePostItem: View {
    let ask: () -> Void

    var body: some View {
        Button(role: .destructive, action: ask) {
            Label(TreatmentRemoval.actionTitle, systemImage: "trash")
        }
        .accessibilityInputLabels(A11y.Spoken.deleteTreatment)
    }
}

extension View {
    /// The question for `asking`, then the bar with «Отмени». On the feed and on
    /// a thread alike; `reload` runs after the server answered. A failure is
    /// said by `ChannelPostFailureBar`, wherever the person is by then.
    func channelPostRemoval(asking: Binding<ChannelPost?>, reload: @escaping @MainActor () async -> Void) -> some View {
        modifier(ChannelPostRemovalChrome(asking: asking, reload: reload))
    }
}

private struct ChannelPostRemovalChrome: ViewModifier {
    @Binding var asking: ChannelPost?
    let reload: @MainActor () async -> Void
    @State private var removal = ChannelPostRemoval.shared

    private var isAsking: Binding<Bool> {
        Binding { asking != nil } set: { if !$0 { asking = nil } }
    }

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom) {
                if removal.undoable != nil {
                    ChannelPostBar(text: ChannelWords.postDeleted, action: TreatmentRemoval.undoTitle,
                                   spoken: A11y.Spoken.undo) { removal.undo() }
                }
            }
            .alert(ChannelWords.deletePostTitle, isPresented: isAsking, presenting: asking) { post in
                Button(TreatmentRemoval.actionTitle, role: .destructive) { remove(post) }
                    .accessibilityInputLabels(A11y.Spoken.deleteTreatment)
                Button("Отказ", role: .cancel) {}
                    .accessibilityInputLabels(A11y.Spoken.cancel)
            } message: { _ in
                Text(ChannelWords.deletePostMessage)
            }
            .onChange(of: removal.answers) { Task { await reload() } }
    }

    private func remove(_ post: ChannelPost) {
        let assisted = UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning
        removal.remove(post.id, window: assisted ? TreatmentRemoval.assistedWindow : nil)
        var said = AttributedString(ChannelWords.postDeletedAnnouncement)
        said.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(said).post()
    }
}

/// What became of a delete that did not go through, over whichever stack is on
/// screen (`RoutedStack`): the feed, «Канали» itself, or another tab. An
/// overlay, so it moves nothing under it; the corner buttons rise above it as
/// they do above any bottom bar. It waits while «Отмени» for a later post is
/// up, which sits in the same place and lasts seconds.
struct ChannelPostFailureBar: View {
    @State private var removal = ChannelPostRemoval.shared

    var body: some View {
        if removal.undoable == nil, let failure = removal.failure {
            ChannelPostBar(text: failure, action: "Затвори", spoken: A11y.Spoken.close) { removal.dismissFailure() }
        }
    }
}

private struct ChannelPostBar: View {
    let text: String
    let action: String
    let spoken: [String]
    let press: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Button(action, action: press)
                .fontWeight(.semibold)
                .accessibilityInputLabels(spoken)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidBar(hairline: .top)
    }
}
