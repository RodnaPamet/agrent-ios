import SwiftUI

/// «Субсидии» under a crop: one line with the sum, folded until it is pressed
/// (owner, 2026-12-26: «folded by default and show the sum only to the
/// right»). Opened, each payment with its own sum and what it is for.
///
/// One row of the box, as `FoldingTitle`'s sections are; a `DisclosureGroup`
/// would make a row of every line.
struct SupportFold: View {
    let crop: FarmSupport.Crop
    let currency: String
    /// The crop's land: a payment for less of it says why.
    let landDca: Double
    @State private var open = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                open.toggle()
            } label: {
                HStack(spacing: 8) {
                    Text(SupportWords.title)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    Text(Money.text(crop.amount, currency))
                        .foregroundStyle(Palette.ListChrome.value)
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.secondaryText)
                        // Only the arrow turns, as `FoldingTitle`'s.
                        .animation(still ? nil : .easeInOut(duration: 0.2)) {
                            $0.rotationEffect(.degrees(open ? 180 : 0))
                        }
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            // Its own tap area in the row, as `FoldingTitle`'s.
            .buttonStyle(.borderless)
            .geometryGroup()
            .accessibilityLabel(A11y.sentence([SupportWords.title, Money.text(crop.amount, currency)]))
            .accessibilityValue(open ? "Разгънато" : "Свито")
            .accessibilityInputLabels(A11y.spokenNames(SupportWords.title, "Subsidies"))
            if open {
                ForEach(crop.lines) { line in
                    VStack(alignment: .leading, spacing: 4) {
                        ValueRow(line.label.bg ?? line.scheme) {
                            Text(Money.text(line.amount, currency))
                        }
                        note(SupportWords.explained(line, landDca: landDca))
                    }
                    .accessibilityElement(children: .combine)
                }
                note(SupportWords.estimate)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Palette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The farm's net worth with «ⓘ» at its name, for how much of it is subsidies
/// not yet paid (owner, 2026-12-31: «folded within a 'I' button»).
struct NetWorthRow: View {
    let title: String
    let value: String
    /// nil with no subsidies in it, and then no «ⓘ».
    let support: String?
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ValueRow {
                Text(value).font(.headline)
            } label: {
                HStack(spacing: 0) {
                    Text(title)
                    if support != nil {
                        // The 44 points are for the finger, not for a taller row.
                        InfoToggle(about: title, open: $open).padding(.vertical, -12)
                    }
                }
            }
            if open, let support { Explanation(lines: [SupportWords.inTotal(support)]) }
        }
    }
}

enum SupportWords {
    static let title = "Субсидии"
    /// ДФЗ decides what is eligible. Counted as income (owner, 2026-12-29).
    static let estimate = "Ориентировъчно, по площта от очертанията. Влиза в прихода и още не е изплатено."
    /// Under an income with no harvest in it.
    static let alone = "Само субсидиите. Реколтата се добавя, щом въведете очакван добив."
    static let noMargin = "Маржът се изчислява, щом въведете очакван добив."
    static func inTotal(_ amount: String) -> String {
        "В това число очаквани субсидии: \(amount). Още не са изплатени."
    }
    static let sharedByArea = "Първите 300 дка са за цялото стопанство и се делят между културите по площ."

    /// «444,78 дка по 10,23 EUR на дка, по МЗХ (2025). За всяка …»
    static func explained(_ line: FarmSupport.Line, landDca: Double) -> String {
        let source = AgroWords.sourceNote(year: String(line.campaign), converted: line.converted)
        var parts = ["\(Num.text(line.areaDca)) дка по \(AgroWords.perDa(line.perDaEurCents)), \(source)."]
        if let note = line.note?.bg?.recorded { parts.append(note) }
        // An answer kept from before the server said why has no `shared`.
        if line.shared ?? (line.areaDca < landDca - 0.01) { parts.append(sharedByArea) }
        if let small = line.smallParcelsDca, small > 0 {
            parts.append("Без \(Num.text(small)) дка в парцели под 1 дка.")
        }
        return parts.joined(separator: " ")
    }
}
