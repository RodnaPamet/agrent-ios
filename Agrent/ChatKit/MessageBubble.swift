import SwiftUI

/// One message, or its tombstone (agrent-ios#196, from Борса's #114).
///
/// ── Three speakers since agri-saas #1323 ──
///
/// Me, a colleague at my farm, and the other side — `MessageSpeaker`. Each
/// has its own caption and its own bubble (`Palette.Bubble`, where the three
/// pairs are measured): me solid gold, a colleague a gold tint with a gold
/// edge, both on the trailing side because both wrote for my farm; the other
/// side a neutral tint on the leading side. The caption says who in words,
/// so neither side nor colour is the only channel.
///
/// Under Increase Contrast every bubble gets an edge, as `CategoryChip` does,
/// so a pale fill on a pale page is still an object.
///
/// Any `ChatMessage`, as an existential rather than a generic: the bubble
/// reads a handful of values once per render, and a generic view would make
/// `MessageBubble.spoken` — which tests hold per speaker — need a type
/// argument it has no use for.
struct MessageBubble: View {
    let message: any ChatMessage
    let mayRetract: Bool
    let onRetract: () -> Void
    /// «Сигнализирай» (agrent-ios #755) — set by the screen only on someone
    /// else's still-present message; nil hides it. A notice names ONE
    /// message, so it lives on the bubble.
    var onReport: (() -> Void)? = nil
    /// Where a photo's bytes come from, and what opens one whole. Nil on a
    /// surface with no photos.
    var photos: ChatPhotos? = nil
    var onOpenPhoto: (() -> Void)? = nil
    /// Puts my reaction on, or takes it off. Nil where the server has none,
    /// or the conversation takes none.
    var onReact: ((_ emoji: String) -> Void)? = nil
    var onReply: (() -> Void)? = nil
    /// Set by the screen only on my own words.
    var onEdit: (() -> Void)? = nil
    var onOpenLink: ((URL) -> Void)? = nil

    @Environment(\.colorSchemeContrast) private var contrast
    /// Said by the thumbnail, whose own words the bubble's one label hides.
    @State private var photoFailure: String?

    private var speaker: MessageSpeaker { message.speaker }
    private var time: String {
        let sent = BgDate.messageTime(message.createdAt)
        return message.extras.edited && !message.isTombstone ? "\(sent), \(ChatWords.edited)" : sent
    }

    var body: some View {
        VStack(alignment: speaker.isOurSide ? .trailing : .leading, spacing: 4) {
            if hasMenuButton {
                // The button is an element of its own, beside the message's.
                HStack(alignment: .bottom, spacing: 0) {
                    if speaker.isOurSide {
                        Spacer(minLength: 4)
                        menuButton
                    }
                    oneElement(said)
                    if !speaker.isOurSide {
                        menuButton
                        Spacer(minLength: 4)
                    }
                }
            } else {
                // The whole row, empty side included: the larger target.
                oneElement(HStack(alignment: .bottom, spacing: 0) {
                    if speaker.isOurSide { Spacer(minLength: 48) }
                    said
                    if !speaker.isOurSide { Spacer(minLength: 48) }
                })
            }
            if !message.isTombstone, !message.extras.reactions.isEmpty {
                ReactionChips(reactions: message.extras.reactions, onReact: onReact)
            }
        }
        .frame(maxWidth: .infinity, alignment: speaker.isOurSide ? .trailing : .leading)
    }

    /// The caption and the bubble under it: what was said.
    private var said: some View {
        VStack(alignment: speaker.isOurSide ? .trailing : .leading, spacing: 4) {
            // The sender's name when the server has one (#1399), else
            // what they are to me; «Вие» for my own words. Aligned to its
            // own side when it wraps — a long name does even at the
            // default size — or a caption over my bubble would start at
            // the other side's edge and read as theirs.
            Text("\(speaker.caption(name: message.displayName)), \(time)")
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)
                .multilineTextAlignment(speaker.isOurSide ? .trailing : .leading)
            bubble
        }
    }

    private func oneElement(_ row: some View) -> some View {
        row
        // ONE element, spoken from the values — who, what, when. The speaker
        // first, so a colleague's words are never heard as the reader's own.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MessageBubble.spoken(speaker: speaker, name: message.displayName,
                                                 body: bodyText, time: time))
        .accessibilityActions {
            if let onReply {
                Button(ChatWords.reply, action: onReply)
            }
            if let onEdit {
                Button(ChatWords.edit, action: onEdit)
            }
            if showsPhoto, let onOpenPhoto {
                Button(ChatWords.openPhoto, action: onOpenPhoto)
            }
            if let link, let onOpenLink {
                Button(ChatWords.openLink) { onOpenLink(link.url) }
            }
            if mayRetract {
                Button("Премахни", action: onRetract)
            }
            if let onReport {
                Button(SafetyText.report, action: onReport)
            }
        }
        // Long-press on the bubble; an empty menu is no menu.
        .contextMenu { menuItems }
    }

    /// Everything that can be done with this message, in one list for both
    /// the long press and `menuButton`.
    @ViewBuilder
    private var menuItems: some View {
        if let onReact, !message.isTombstone {
            Section {
                ForEach(ChatReaction.offered, id: \.emoji) { offered in
                    let mine = message.extras.reactions.contains { ChatReaction.same($0.emoji, offered.emoji) && $0.mine }
                    Button { onReact(offered.emoji) } label: {
                        if mine {
                            Label(ChatReaction.title(offered.emoji), systemImage: "checkmark")
                        } else {
                            Text(verbatim: ChatReaction.title(offered.emoji))
                        }
                    }
                    .accessibilityInputLabels([offered.name, offered.emoji])
                }
            }
        }
        if let onReply {
            Button(action: onReply) {
                Label(ChatWords.reply, systemImage: "arrowshape.turn.up.left")
            }
            .accessibilityInputLabels(A11y.Spoken.reply)
        }
        if let onEdit {
            Button(action: onEdit) {
                Label(ChatWords.edit, systemImage: "pencil")
            }
            .accessibilityInputLabels(A11y.Spoken.edit)
        }
        if showsPhoto, let onOpenPhoto {
            Button(action: onOpenPhoto) {
                Label(ChatWords.openPhoto, systemImage: "photo")
            }
            .accessibilityInputLabels(A11y.Spoken.openPhoto)
        }
        if let link, let onOpenLink {
            Button { onOpenLink(link.url) } label: {
                Label(ChatWords.openLink, systemImage: "safari")
            }
            .accessibilityInputLabels(A11y.Spoken.openLink)
        }
        // «Премахни» only on MY OWN still-present messages (never a
        // colleague's: the server checks the person since #1323).
        if mayRetract {
            Button(role: .destructive, action: onRetract) {
                Label("Премахни", systemImage: "trash")
            }
            .accessibilityInputLabels(A11y.Spoken.retract)
        }
        if let onReport {
            Button(action: onReport) {
                Label(SafetyText.report, systemImage: "flag")
            }
            .accessibilityInputLabels(A11y.Spoken.report)
        }
    }

    /// Only where a message has more to it than «Премахни» and
    /// «Сигнализирай», which is a direct message: Борса's bubbles stay as
    /// they were.
    private var hasMenuButton: Bool { onReact != nil && !message.isTombstone }

    /// The long press, for whoever cannot make one: Voice Control has no
    /// word for a long press, and nothing on screen says there is one.
    private var menuButton: some View {
        Menu { menuItems } label: {
            Label(ChatWords.messageActions, systemImage: "ellipsis")
                .labelStyle(.iconOnly)
                .foregroundStyle(Palette.secondaryText)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(ChatWords.messageActions)
        .accessibilityInputLabels(A11y.Spoken.messageActions)
    }

    private var bodyText: String { MessageBubble.spokenBody(message, photoFailure: photoFailure) }

    private var showsPhoto: Bool { message.extras.hasPhoto && !message.isTombstone }
    private var link: ChatLinkCard? { message.isTombstone ? nil : message.extras.link }

    /// What the message is, in words: what it answers, that it is a photo,
    /// its text, where its link leads — in the order they are drawn.
    /// `photoFailure` is why the photo is not there: «Снимка» alone would say
    /// that it is.
    nonisolated static func spokenBody(_ message: any ChatMessage, photoFailure: String? = nil) -> String {
        if message.isTombstone { return message.tombstoneText }
        let extras = message.extras
        // Joined into one sentence, so without the reason's own full stop.
        let photo = photoFailure.map { "\(ChatWords.photo), \($0.hasSuffix(".") ? String($0.dropLast()) : $0)" }
            ?? ChatWords.photo
        return [extras.quote?.spoken, extras.hasPhoto ? photo : nil, message.body, extras.link?.spoken]
            .compactMap { $0 }.joined(separator: ", ")
    }

    /// The VoiceOver sentence: «Колега от стопанството, Мария Синтетична,
    /// Може и в петък, 09:00.» A static function so a test can hold it per
    /// speaker without a view.
    ///
    /// WHAT THEY ARE TO ME FIRST, in the app's own words, and then the name.
    /// On screen a sender's side and style say whose words these are;
    /// VoiceOver hears neither. A name is the sender's to choose — and
    /// commas in it are joined into this sentence as any other — so led by
    /// the name, the other side could be heard as a colleague, or as me.
    /// My own words are «Вие» alone.
    static func spoken(speaker: MessageSpeaker, name: String? = nil, body: String, time: String) -> String {
        var who = [speaker.label]
        if speaker != .me, let name { who.append(name) }
        return A11y.sentence(who + [body, time])
    }

    private var fill: Color {
        switch speaker {
        case .me: Palette.Bubble.mineFill
        case .colleague: Palette.Bubble.colleagueFill
        case .counterparty: Palette.Bubble.theirsFill
        }
    }

    private var ink: Color {
        switch speaker {
        case .me: Palette.Bubble.mineInk
        case .colleague: Palette.Bubble.colleagueInk
        case .counterparty: Palette.Bubble.theirsInk
        }
    }

    /// The colleague's edge is drawn ALWAYS — it is what separates a tinted
    /// gold bubble from the other side's tint at a glance. The other two get
    /// one under Increase Contrast only.
    private var edge: Color? {
        switch speaker {
        case .colleague: Palette.Bubble.colleagueEdge
        case .me: contrast == .increased ? Palette.accentDeep : nil
        case .counterparty: contrast == .increased ? Palette.secondaryText : nil
        }
    }

    @ViewBuilder
    private var bubble: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        if message.isTombstone {
            // Keeps its place, says what happened, and is plainly not text
            // anybody wrote: italic, secondary, no fill.
            Text(message.tombstoneText)
                .italic()
                .foregroundStyle(Palette.secondaryText)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .overlay { shape.strokeBorder(Palette.secondaryText.opacity(0.5), lineWidth: 1) }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                if let quote = message.extras.quote { quoted(quote) }
                if showsPhoto, let photos {
                    ChatPhotoThumbnail(messageID: message.id, photos: photos, failure: $photoFailure,
                                       open: { onOpenPhoto?() })
                        .padding(4)
                }
                // A photo alone has no words, and no empty line for them.
                if message.body != nil || !showsPhoto { words }
                if let link { card(link) }
            }
            .background(fill, in: shape)
            .overlay {
                if let edge {
                    shape.strokeBorder(edge, lineWidth: speaker == .colleague ? 1.5 : 1)
                }
            }
        }
    }

    /// The message this one answers, over the answer: whose, and how it starts.
    private func quoted(_ quote: ChatQuote) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: quote.author).font(.caption.weight(.semibold))
            Text(verbatim: quote.text).font(.caption).lineLimit(2)
        }
        .foregroundStyle(ink)
        .padding(.leading, 8)
        .overlay(alignment: .leading) { Capsule().fill(ink).frame(width: 2) }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    /// The linked page: its title and first words as it gave them, and
    /// always the address it is really at.
    private func card(_ link: ChatLinkCard) -> some View {
        Button { onOpenLink?(link.url) } label: {
            VStack(alignment: .leading, spacing: 2) {
                if let title = link.title {
                    Text(verbatim: title).font(.footnote.weight(.semibold)).lineLimit(2)
                }
                if let description = link.description {
                    Text(verbatim: description).font(.caption).lineLimit(2)
                }
                Label { Text(verbatim: link.host) } icon: { Image(systemName: "link") }
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(Palette.Field.text)
            .padding(10)
            .frame(minHeight: 44, alignment: .leading)
            .background(Palette.Field.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(onOpenLink == nil)
        .padding([.horizontal, .bottom], 8)
    }

    /// VERBATIM. Plain text after the server's sanitiser — never markdown,
    /// never a `LocalizedStringKey`: `**` in a message is two asterisks
    /// somebody typed.
    private var words: some View {
        Text(verbatim: message.body ?? "")
            .foregroundStyle(ink)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
    }
}

/// The reactions under a bubble, each a button that puts mine on or takes it
/// off. Outside the bubble's one element, so each can be reached by itself.
private struct ReactionChips: View {
    let reactions: [ChatReaction]
    /// Nil shows them without the tap: a conversation nobody can write in.
    let onReact: ((String) -> Void)?

    /// Four a row fits the narrowest phone; the server allows ten a person.
    private var rows: [[ChatReaction]] {
        stride(from: 0, to: reactions.count, by: 4).map { Array(reactions[$0..<min($0 + 4, reactions.count)]) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows, id: \.first?.emoji) { row in
                HStack(spacing: 4) {
                    ForEach(row) { chip($0) }
                }
            }
        }
        // Past this the emoji is large enough to see, and a row would not fit.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func chip(_ reaction: ChatReaction) -> some View {
        Button { onReact?(reaction.emoji) } label: {
            Text(verbatim: reaction.count > 1 ? "\(reaction.emoji) \(reaction.count)" : reaction.emoji)
                .font(.footnote)
                .foregroundStyle(reaction.mine ? Palette.Chip.inputText : Palette.Chip.neutralText)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(reaction.mine ? Palette.Chip.inputFill : Palette.Chip.neutralFill, in: Capsule())
                .overlay {
                    // Mine is told apart by an edge, not by the tint alone.
                    if reaction.mine { Capsule().strokeBorder(Palette.accentDeep, lineWidth: 1) }
                }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(onReact == nil)
        .accessibilityLabel(reaction.spoken)
        .accessibilityAddTraits(reaction.mine ? .isSelected : [])
        .accessibilityInputLabels([ChatReaction.name(reaction.emoji)])
    }
}
