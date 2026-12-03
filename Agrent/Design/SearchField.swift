import SwiftUI

/// The app's own search field (agrent-ios#164): Борса's board search, drawn
/// in the app's colours rather than UIKit's.
///
/// ── Why not `.searchable` ──
///
/// `.searchable` hands its prompt to UIKit as a plain string, drawn in
/// `secondaryLabel` on `tertiarySystemFill`: 3.12:1 in light, under AA. No
/// styling reaches it — #166 read a styled `Text` prompt and an appearance
/// proxy back from a hosted field, both unchanged. Here the prompt is
/// `Text.fieldPrompt` on `Palette.Field.fill`, the composer's pair (#156):
///
///     prompt on the field     5.81   5.32   7.46   (dark / light / «Слънце»)
///
/// What the system's bar did that this keeps: the keyboard's Search key, a
/// clear button, and VoiceOver's "search field". What it does not: hiding
/// on scroll, and a Cancel button — the owner chose the contrast (2026-10-08).
///
/// ── One line, its prompt wrapping ──
///
/// VERTICAL, so the prompt wraps at the accessibility sizes instead of being
/// cut (`promptRoom`) — the system's bar cuts it. A vertical field takes
/// Return as a new line, and a search is one line: Return is the Search key
/// here, and submits.
///
/// ── Unless the line breaks are the input (`LineBreaks.separate`, #711) ──
///
/// Cadastral numbers come one per line out of a lease or the web's КАИС
/// box. Pasted into a field that drops every line break, two numbers became
/// one long one and the search ran at once. There, a PASTE keeps them apart
/// with «; », and only the Return key — one line break typed, nothing else —
/// submits. Every other field keeps the old rule.
struct SearchField: View {
    /// What a line break in the text means.
    enum LineBreaks {
        /// Return: drop it and search. Борса, Новини, Канали.
        case submit
        /// Return searches; line breaks in a paste separate the pasted lines.
        case separate
    }

    @Binding var text: String
    let prompt: String
    /// What VoiceOver calls the field. Its prompt is only its placeholder.
    var title = "Търсене"
    var lineBreaks = LineBreaks.submit
    var keyboard = UIKeyboardType.default
    /// Focused as it appears, for a field opened by a button of its own —
    /// ONCE (`focusedOnAppear`).
    var focusOnAppear = false
    /// Runs the search. Also run when the field is cleared, so the board does
    /// not keep showing what the cleared words found.
    let submit: () -> Void

    @FocusState private var focused: Bool
    /// `focusOnAppear` has been honoured. `.task` runs again EVERY time the
    /// field comes back on screen — a block's map returning from a parcel's
    /// history, or from another tab, with its search still open — and the
    /// keyboard came up over the map each time, with VoiceOver's focus
    /// pulled into the field. The field's own state, so it goes with the
    /// field: closed and opened again, it focuses again.
    @State private var focusedOnAppear = false

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Palette.Field.placeholder)
                .accessibilityHidden(true)
            TextField(title, text: $text, prompt: .fieldPrompt(prompt), axis: .vertical)
                .promptRoom(prompt)
                .foregroundStyle(Palette.Field.text)
                .keyboardType(keyboard)
                .submitLabel(.search)
                .focused($focused)
                .onChange(of: text) { old, typed in
                    switch lineBreaks {
                    case .submit:
                        guard typed.contains("\n") else { return }
                        text = typed.replacingOccurrences(of: "\n", with: "")
                        focused = false
                        submit()
                    case .separate:
                        guard let edit = Self.separating(old: old, new: typed) else { return }
                        text = edit.text
                        if edit.submits {
                            focused = false
                            submit()
                        }
                    }
                }
                // NAMED, not left to its title: a field with a prompt reaches
                // VoiceOver with an EMPTY label and the prompt as its
                // placeholder (read back from the accessibility tree), so
                // with words typed it would be "search field" and no name.
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isSearchField)
                .accessibilityInputLabels(A11y.Spoken.search)
            if !text.isEmpty {
                Button(action: clear) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Palette.Field.placeholder)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Изчисти търсенето")
                .accessibilityInputLabels(A11y.Spoken.clearSearch)
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, text.isEmpty ? 12 : 0)
        .frame(minHeight: 44)
        // The tap is on the BACKGROUND, which only the padding exposes: taps
        // on the text still place the cursor — the composer's arrangement.
        .background {
            RoundedRectangle(cornerRadius: 10)
                .fill(Palette.Field.fill)
                .onTapGesture { focused = true }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Palette.Field.edge, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .task {
            guard focusOnAppear, !focusedOnAppear else { return }
            focusedOnAppear = true
            focused = true
        }
    }

    private func clear() {
        text = ""
        submit()
    }

    /// `.separate`'s rule, for a change of the text from `old` to `new`: nil
    /// when the new text has no line break.
    ///
    /// ONE line break added and nothing else is the Return key: it is taken
    /// out and the search runs. Anything more — a paste of several lines,
    /// with or without a last break — has each run of breaks, and the spaces
    /// around it, turned into «; », and does not search: the farmer sees the
    /// numbers apart and presses Search.
    nonisolated static func separating(old: String, new: String) -> (text: String, submits: Bool)? {
        guard new.contains(where: \.isNewline) else { return nil }
        let kept = new.filter { !$0.isNewline }
        if kept == old, new.count == old.count + 1 { return (old, true) }
        var text = ""
        var breaking = false
        for character in new {
            if character.isNewline {
                breaking = true
            } else if breaking, character.isWhitespace {
                continue
            } else {
                if breaking {
                    while text.last?.isWhitespace == true { text.removeLast() }
                    if !text.isEmpty, !text.hasSuffix(";") { text += ";" }
                    if !text.isEmpty { text += " " }
                    breaking = false
                }
                text.append(character)
            }
        }
        while let last = text.last, last.isWhitespace || last == ";" { text.removeLast() }
        return (text, false)
    }
}
