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

    @Environment(\.colorSchemeContrast) private var contrast

    private var speaker: MessageSpeaker { message.speaker }
    private var time: String { BgDate.messageTime(message.createdAt) }

    var body: some View {
        VStack(alignment: speaker.isOurSide ? .trailing : .leading, spacing: 4) {
            HStack(alignment: .bottom, spacing: 0) {
                if speaker.isOurSide {
                    Spacer(minLength: hasMenuButton ? 4 : 48)
                    if hasMenuButton { menuButton }
                }
                said
                if !speaker.isOurSide {
                    if hasMenuButton { menuButton }
                    Spacer(minLength: hasMenuButton ? 4 : 48)
                }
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
        // ONE element, spoken from the values — who, what, when. The speaker
        // first, so a colleague's words are never heard as the reader's own.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MessageBubble.spoken(speaker: speaker, name: message.displayName,
                                                 body: bodyText, time: time))
        .accessibilityActions {
            if showsPhoto, let onOpenPhoto {
                Button(ChatWords.openPhoto, action: onOpenPhoto)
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
                    let mine = message.extras.reactions.contains { $0.emoji == offered.emoji && $0.mine }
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
        if showsPhoto, let onOpenPhoto {
            Button(action: onOpenPhoto) {
                Label(ChatWords.openPhoto, systemImage: "photo")
            }
            .accessibilityInputLabels(A11y.Spoken.openPhoto)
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

    private var bodyText: String { MessageBubble.spokenBody(message) }

    private var showsPhoto: Bool { message.extras.hasPhoto && !message.isTombstone }

    /// What the message is, in words: its text, or that it is a photo, or
    /// both. The photo first, as it is drawn.
    nonisolated static func spokenBody(_ message: any ChatMessage) -> String {
        if message.isTombstone { return "Съобщението е премахнато" }
        return [message.extras.hasPhoto ? ChatWords.photo : nil, message.body]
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
            Text("Съобщението е премахнато")
                .italic()
                .foregroundStyle(Palette.secondaryText)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .overlay { shape.strokeBorder(Palette.secondaryText.opacity(0.5), lineWidth: 1) }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                if showsPhoto, let photos {
                    ChatPhotoThumbnail(messageID: message.id, photos: photos, open: { onOpenPhoto?() })
                        .padding(4)
                }
                // A photo alone has no words, and no empty line for them.
                if message.body != nil || !showsPhoto { words }
            }
            .background(fill, in: shape)
            .overlay {
                if let edge {
                    shape.strokeBorder(edge, lineWidth: speaker == .colleague ? 1.5 : 1)
                }
            }
        }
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
