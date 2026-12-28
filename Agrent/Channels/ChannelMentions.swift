import Foundation
import SwiftUI

/// Somebody named with «@» while a post is written.
struct ChannelMention: Equatable, Sendable {
    let userId: String
    let name: String
}

/// WHO is told is decided from the text at the moment of sending (agri-saas
/// #3858): a person is mentioned only while their «@Име» still stands in it.
/// So deleting the name takes the mention back, and nobody is told about words
/// that do not name them. There is no person handle in Agrent, so the ids
/// travel beside the text and are never read out of it.
enum ChannelMentions {
    /// The server's own cap.
    static let perPost = 5
    /// The server refuses a shorter search.
    static let searchMinimum = 2

    static let open = "Споменете човек"
    static let searchPrompt = "Търсене по име…"
    static let hint = "Напишете поне две букви от името. Намират се само хора от този канал, които са посочили име за показване."
    static let none = "Няма намерен човек с това име. Намират се само хора от този канал, които са посочили име за показване."
    static let failed = "Търсенето не успя. Опитайте отново."
    static let full = "В една публикация можете да споменете най-много пет души."

    /// The picks whose «@Име» stands in `text`.
    ///
    /// One «@Име» for each pick, the longest names first: «@Иван» is the start
    /// of «@Иван Петров», and must not count as him when only the longer one
    /// is left. Nor does «@Иванка»: the name has to end where its word ends.
    static func standing(_ text: String, _ picks: [ChannelMention]) -> [ChannelMention] {
        var rest = text
        // By length, then by the order given: of two people of one name, the
        // one named last comes first (`naming`).
        let ordered = picks.enumerated().sorted {
            ($0.element.name.count, $1.offset) > ($1.element.name.count, $0.offset)
        }
        return ordered.map(\.element).filter { pick in
            let written = "@\(pick.name)"
            var found = rest.range(of: written, options: .literal)
            while let at = found, let next = rest[at.upperBound...].first, next.isLetter || next.isNumber {
                found = rest.range(of: written, options: .literal, range: at.upperBound..<rest.endIndex)
            }
            guard let found else { return false }
            // A gap, so the text either side does not join into another name.
            rest.replaceSubrange(found, with: "\n")
            return true
        }
    }

    /// What to send with `text`: each person once, nobody it does not name.
    static func ids(in text: String, _ picks: [ChannelMention]) -> [String] {
        var seen = Set<String>()
        return Array(standing(text, picks).map(\.userId).filter { seen.insert($0).inserted }.prefix(perPost))
    }

    /// `text` with «@Име» at its end, and who it names now. At the end because
    /// iOS 17 does not say where the cursor is. An «@» already typed there is
    /// the one the name goes on.
    static func naming(_ pick: ChannelMention, in text: String,
                       _ picks: [ChannelMention]) -> (text: String, picks: [ChannelMention]) {
        var base = text
        if base.hasSuffix("@") { base.removeLast() }
        if let last = base.last, !last.isWhitespace { base += " " }
        let named = base + "@\(pick.name) "
        // The name just written is this person's. Somebody of the SAME name
        // whose own was deleted must not take it: two workers of one farm can
        // share the farm's name, and the wrong one would be told.
        var others = standing(named, [pick] + picks)
        if let own = others.firstIndex(of: pick) { others.remove(at: own) }
        return (named, [pick] + others)
    }
}

/// Finds one person of the channel by name. It never shows the member list.
struct ChannelMentionPicker: View {
    let channelID: String
    let onPick: (ChannelMention) -> Void

    @State private var typed = ""
    @State private var people: [ChannelsAPI.Mentionable] = []
    /// The words `people` answers; nil until the first answer.
    @State private var answered: String?
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss

    /// A pause in the typing before a search: the server counts them, thirty a
    /// minute for a person.
    private static let pause: Duration = .milliseconds(300)

    private var needle: String {
        ChannelsAPI.searchCapped(typed.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                SearchField(text: $typed, prompt: ChannelMentions.searchPrompt, focusOnAppear: true) {
                    // Return asks again, after a search that failed.
                    Task { await search(needle) }
                }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                List {
                    if needle.count < ChannelMentions.searchMinimum {
                        note(ChannelMentions.hint).pageRow()
                    } else if let failure {
                        Text(failure).font(.footnote).foregroundStyle(Palette.error)
                            .fixedSize(horizontal: false, vertical: true)
                            .pageRow()
                    } else if answered != needle {
                        ProgressView().frame(maxWidth: .infinity).pageRow()
                    } else if people.isEmpty {
                        note(ChannelMentions.none).pageRow()
                    } else {
                        ForEach(people) { person in
                            Button(person.displayName) {
                                onPick(.init(userId: person.userId, name: person.displayName))
                                dismiss()
                            }
                            .foregroundStyle(Palette.Field.text)
                        }
                        .pageRow()
                    }
                }
                .pageBackground()
            }
            .inlineTitle(ChannelMentions.open)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отказ") { dismiss() }
                        .accessibilityInputLabels(A11y.Spoken.cancel)
                }
            }
            .task(id: needle) { await search(needle) }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(Palette.secondaryText).fixedSize(horizontal: false, vertical: true)
    }

    private func search(_ words: String) async {
        failure = nil
        guard words.count >= ChannelMentions.searchMinimum, words != answered else { return }
        do {
            try await Task.sleep(for: Self.pause)
            let found = try await ChannelsAPI.mentionable(channelID, query: words)
            // The search Return starts is not cancelled by the next letter: its
            // answer to words no longer in the field must not replace theirs.
            guard !Task.isCancelled, words == needle else { return }
            people = found
            answered = words
        } catch {
            // The next letter cancelled this one, and searches for itself.
            guard !Task.isCancelled, words == needle else { return }
            failure = UserMessage.named(error) ?? ChannelMentions.failed
        }
    }
}
