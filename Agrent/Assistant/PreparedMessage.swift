import Observation
import SwiftUI

/// A message the assistant wrote and nobody has sent (#907), handed to the
/// conversation that opens under it.
///
/// In the environment and not in the route: a listing's conversation has no id
/// until the person presses «Съобщение до…», so the text has to wait on the
/// listing's own page and follow them into it.
@MainActor
@Observable
final class PreparedMessage {
    let text: String
    @ObservationIgnored private let onSent: () -> Void
    /// Laid in once: a second conversation opened from the same sheet starts
    /// empty, and a text the person deleted does not come back.
    @ObservationIgnored private var laid = false

    init(text: String, onSent: @escaping () -> Void) {
        self.text = text
        self.onSent = onSent
    }

    /// The composer's text to start with, or nil when it has one of its own.
    func take(over draft: String) -> String? {
        guard !laid else { return nil }
        laid = true
        return draft.isEmpty ? text : nil
    }

    /// The composer said it went.
    func heard(_ feedback: WriteFeedback) {
        if laid, feedback.outcome == .saved { onSent() }
    }
}

extension EnvironmentValues {
    /// nil everywhere but in the sheet a prepared message opened.
    @Entry var preparedMessage: PreparedMessage?
}

/// The conversation, listing or channel a prepared message is for, with the
/// text in its composer. The person reads it there, beside whom it is for, and
/// sends it or not.
struct PreparedMessageView: View {
    let fields: AssistantProposal.MessageFields
    let onSent: () -> Void
    @State private var message: PreparedMessage
    @Environment(\.dismiss) private var dismiss

    init(fields: AssistantProposal.MessageFields, onSent: @escaping () -> Void) {
        self.fields = fields
        self.onSent = onSent
        _message = State(initialValue: PreparedMessage(text: fields.text, onSent: onSent))
    }

    var body: some View {
        switch fields.target {
        case .channel:
            // Read, so the form says the channel's own name and not the word
            // the person used for it: a post is seen by every farm in it.
            PreparedRecord(title: ChannelComposer.newPost) {
                guard let channel = try await ChannelsAPI.channels().first(where: { $0.id == fields.recipient.id }),
                      channel.joined, !channel.banned
                else { throw RecordGone(text: AssistantText.channelGone) }
                return channel
            } form: { channel in
                ChannelComposer(mode: .post(channelID: channel.id), starting: fields.text, channelName: channel.nameBg,
                                onSent: onSent)
            }
        case .listing:
            // The listing first. Opening its conversation puts an empty one in
            // the person's inbox, so that stays their own press.
            stack { ListingLinkView(id: fields.recipient.id) }
        case .thread:
            stack { ConversationView(threadID: fields.recipient.id) }
        case .conversation:
            stack { DirectConversationView(conversationID: fields.recipient.id, title: nil) }
        }
    }

    private func stack(@ViewBuilder _ root: () -> some View) -> some View {
        let root = root()
        return RoutedStack {
            root.floatingClose { dismiss() }
        }
        .environment(\.preparedMessage, message)
        .environment(\.routedSurface, nil)
        .environment(\.sheetStack, true)
    }
}
