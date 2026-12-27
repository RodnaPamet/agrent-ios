import SwiftUI

/// «Държавна помощ за премията»: what the state gives back of it, at most.
///
/// Of the calculated premium, or of the one in an offer the farmer already has:
/// the aid follows the premium that is paid, and ours is only a benchmark. The
/// rule and its explanation are the server's; the web shows the same.
struct InsuranceStateAidSection: View {
    let rules: InsuranceCatalogue.StateAid
    let product: InsuranceCatalogue.Product
    let premiumCents: Int
    let areaDca: Double
    let withFire: Bool
    @Binding var offer: String
    @Binding var page: InAppPage?
    @State private var open = false

    /// An empty field, or one that is not a sum, has no premium of its own.
    static func premium(offer: String, estimate: Int) -> Int? {
        guard !offer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return estimate }
        return InsurancePremium.moneyCents(offer).flatMap { $0 > 0 ? $0 : nil }
    }

    var body: some View {
        let premium = Self.premium(offer: offer, estimate: premiumCents)
        let aid = premium.flatMap {
            InsurancePremium.stateAid(premiumCents: $0, areaDca: areaDca, rules: rules)
        }
        Section {
            if product.aid == nil {
                note(rules.unclear)
            } else {
                if let premium, let aid {
                    ValueRow("Държавата връща") {
                        Text("до \(InsurancePremium.eur(aid.cents))").fontWeight(.semibold)
                    }
                    ValueRow("Остава за Вас, без данъка") {
                        Text(InsurancePremium.eur(premium - aid.cents))
                    }
                }
                FieldRow("Премия по Ваша оферта", spoken: "Премия по Ваша оферта, без данъка, в евро") {
                    TextField("по избор", text: $offer, prompt: .fieldPrompt("по избор"))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
                if premium == nil { warning("Сумата не се разчита. Пример: «850,50».") }
                if withFire { warning(rules.withFire) }
            }
            FoldingTitle("Как се смята и как се получава", font: .subheadline, open: $open)
            if open {
                if let premium, let aid, product.aid != nil {
                    note("\(Num.text(Double(rules.rateBp) / 100))% от \(InsurancePremium.eur(premium)) = "
                         + "\(InsurancePremium.eur(aid.byRateCents)). Таван за площта: "
                         + "\(InsurancePremium.eur(aid.capCents)). Плаща се по-малката сума.")
                    if aid.overFirst { note(rules.overFirst) }
                }
                ForEach(rules.facts) { fact in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fact.title).font(.subheadline.weight(.medium))
                        note(fact.text)
                    }
                    .accessibilityElement(children: .combine)
                }
                if let url = URL(string: rules.document.url), InAppBrowser.opens(url) {
                    Button(rules.document.title) { page = InAppPage(url: url) }
                }
            }
        } header: {
            SectionHeader(rules.title)
        }
    }

    private func note(_ text: String) -> some View {
        Text(SoftHyphens.display(text))
            .font(.footnote)
            .foregroundStyle(Palette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.footnote)
            .foregroundStyle(Palette.warning)
            .fixedSize(horizontal: false, vertical: true)
    }
}
