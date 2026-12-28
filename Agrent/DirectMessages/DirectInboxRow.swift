import SwiftUI

/// A personal conversation in «Съобщения» (#593): who it is with — their
/// published name and farm (agri-saas #3772) — «Лично» so it is not mistaken
/// for a listing's thread, «Ново», «Чака вашия отговор» on a request that is
/// mine to answer, and the newest message's text.
struct DirectInboxRow: View {
    let item: DirectInboxItem
    /// A message of mine that has not gone (#145).
    var note: WaitingMessages.Note?

    private var time: String { BgDate.messageTime(item.lastMessageAt) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            AdaptiveRow {
                Text(item.name).font(.headline)
                if item.unread {
                    CategoryChip(text: "Ново", foreground: Palette.Chip.activityText,
                                 background: Palette.Chip.activityFill)
                }
                CategoryChip(text: DirectWords.kind, foreground: Palette.Chip.neutralText,
                             background: Palette.Chip.neutralFill)
            }
            if let preview = item.preview {
                Text(preview)
                    .font(.subheadline)
                    .foregroundStyle(Palette.secondaryText)
                    .lineLimit(2)
            }
            if item.awaitingMyAnswer == true {
                Label(DirectWords.awaiting, systemImage: "person.badge.clock")
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let note { WaitingNote(note: note) }
            Text(time)
                .font(.footnote)
                .foregroundStyle(Palette.secondaryText)
        }
        .padding(.vertical, 2)
        .accessibleRow(
            spoken: A11y.sentence([
                item.name,
                item.unread ? "ново" : nil,
                DirectWords.kind.lowercased(),
                item.awaitingMyAnswer == true ? DirectWords.awaiting.lowercased() : nil,
                item.preview,
                note?.text.lowercased(),
                time,
            ]),
            saying: A11y.spokenNames(item.name)
        )
    }
}

/// A conversation by its name alone: what is known of it with no signal, or
/// once the server no longer lists it (#145).
struct KeptConversationRow: View {
    let conversation: KeptMessages.Conversation
    let note: WaitingMessages.Note?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(conversation.name).font(.headline)
            if let note { WaitingNote(note: note) }
        }
        .padding(.vertical, 2)
        .accessibleRow(
            spoken: A11y.sentence([conversation.name, DirectWords.kind.lowercased(), note?.text.lowercased()]),
            saying: A11y.spokenNames(conversation.name)
        )
    }
}

private struct WaitingNote: View {
    let note: WaitingMessages.Note

    var body: some View {
        Label(note.text, systemImage: note.failed ? "exclamationmark.circle" : "clock")
            .font(.footnote)
            .foregroundStyle(note.failed ? Palette.error : Palette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }
}
