import SwiftUI

/// The search's bar above a block's map (#711): the field, and «Затвори».
///
/// The numbers-and-punctuation keyboard, because numbers are what is typed;
/// its ABC key is there for a field's name. A line break in a paste
/// separates numbers (`SearchField.LineBreaks.separate`), and Return searches.
///
/// «Затвори» goes UNDER the field at the accessibility sizes: beside it, a
/// word that wide left the field a sliver, its prompt wrapped into a column,
/// and the bar ate the map.
struct CadastreSearchBar: View {
    @Binding var text: String
    let search: () -> Void
    let close: () -> Void
    /// «Имоти тук» (#806): the cadastre's имоти in the part of the map on
    /// screen. Nil where the cadastre is not offered — a MECHANISATOR.
    var here: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) { bar }
            // The page under the field, as on Борса: the bar reads as one
            // surface with the navigation bar above it.
            .background(Palette.Surface.page)
    }

    @ViewBuilder
    private var bar: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            SearchField(text: $text, prompt: CadastreSearchWords.prompt, title: CadastreSearchWords.field,
                        lineBreaks: .separate, keyboard: .numbersAndPunctuation, focusOnAppear: true,
                        submit: search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button(action: close) {
                Text(CadastreSearchWords.close)
                    // The frame and its shape INSIDE the label: a button's
                    // target is its label's bounds, and the word alone is
                    // about 22 points tall. A frame put outside the button
                    // grew the bar, not the target.
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(Palette.Gold.text)
            .fixedSize()
            // Says what it closes; Voice Control also takes the word on
            // screen, and English on a phone that listens in English.
            .accessibilityLabel(CadastreSearchWords.closeSpoken)
            .accessibilityInputLabels(A11y.spokenNames(CadastreSearchWords.closeSpoken,
                                                       CadastreSearchWords.close, "Close search", "Close"))
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, here == nil ? 8 : 0)
        if let here {
            Button(action: here) {
                Label(CadastreSearchWords.here, systemImage: "viewfinder")
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(Palette.Gold.text)
            .padding(.horizontal, 16)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHint(CadastreSearchWords.hereHint)
            .accessibilityInputLabels(A11y.spokenNames(CadastreSearchWords.here, "Имоти", "Parcels here"))
        }
    }
}

/// What a search found, first in the list under the map (#711): «Търсене…»
/// while it runs, then how many were found, a row for each, the numbers the
/// cadastre is still asked about, and what the numbers that found nothing
/// ran into.
///
/// Under the map, not on it (owner, 2026-11-07, on the wind: the map keeps
/// its whole height). A row takes the camera to its result, which is also
/// the way to a result for VoiceOver, Switch Control and Full Keyboard
/// Access: the map itself is a picture to them.
struct CadastreSearchRows: View {
    let store: CadastreSearchStore
    /// The result the camera is on, marked in its row.
    let focusedID: String?
    let show: (CadastreResult) -> Void

    var body: some View {
        if store.phase == .searching {
            working(CadastreSearchWords.searching)
        } else if let outcome = store.outcome {
            if let summary = CadastreSearchWords.summary(outcome) {
                Text(summary)
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .listRowBackground(Palette.Surface.card)
            }
            ForEach(outcome.results) { result in
                row(result)
                    .listRowBackground(Palette.Surface.card)
            }
            // The farm's answer is already above; this is what is still
            // coming, and from where.
            if outcome.isChecking {
                working(CadastreSearchWords.checking(outcome.checking))
                    .font(.footnote)
            }
            ForEach(CadastreSearchWords.notes(outcome), id: \.self) { note in
                Text(note)
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                    .listRowBackground(Palette.Surface.card)
            }
        }
    }

    /// A row that says what is under way, beside the system's spinner.
    private func working(_ text: String) -> some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .listRowBackground(Palette.Surface.card)
        .accessibilityElement(children: .combine)
    }

    /// A BUTTON where there is an outline to go to, and plain text where
    /// there is none, rather than a button that does nothing.
    @ViewBuilder
    private func row(_ result: CadastreResult) -> some View {
        if result.isDrawable {
            Button { show(result) } label: { content(result) }
                .buttonStyle(.plain)
        } else {
            content(result)
        }
    }

    private func content(_ result: CadastreResult) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(result.label).font(.subheadline.weight(.medium))
                MetaRow {
                    if let first = result.place.first { Text(first) }
                    if result.place.count > 1 {
                        MetaSeparator()
                        Text(result.place[1])
                    }
                }
                .font(.footnote)
                .foregroundStyle(Palette.secondaryText)
            }
            Spacer()
            if !result.isDrawable {
                Label(CadastreSearchWords.noOutline, systemImage: "questionmark.square.dashed")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(Palette.secondaryText)
            } else if result.id == focusedID {
                Image(systemName: "dot.viewfinder").foregroundStyle(Palette.Gold.text)
            }
        }
        .contentShape(Rectangle())
        // One element, its sentence built from the values, as a parcel's row
        // is: a `·` read aloud is "middle dot".
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(A11y.sentence(result.parts.map(Optional.some)
                                          + [result.isDrawable ? nil : "без географско очертание"]))
        .accessibilityHint(result.isDrawable ? CadastreSearchWords.showOnMap : "")
        .accessibilityAddTraits(result.id == focusedID ? .isSelected : [])
    }
}
