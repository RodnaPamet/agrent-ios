import SwiftUI

/// «Цени днес» above the feed of a channel about a crop, a fuel or a
/// fertiliser (#1001, agri-saas #2938): the price «Тенденции» and «Дом» show
/// for it, chosen by the same rule (`PricesResponse.lead`).
struct ChannelPrice: Equatable {
    let title: String
    let price: String
    /// Whose figure and where, then its day, then its age once it is old.
    let details: [String]

    /// Up to this many days old it is «Цени днес»; after that, «Последна цена».
    static let todayForDays = 7

    /// What a channel's key names, when «Тенденции» has a price for it: a
    /// region's or a topic's channel names nothing with a price.
    static func priced(_ key: String) -> ChartableCommodity? {
        let parts = key.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, ["crop", "input"].contains(parts[0]) else { return nil }
        return ChartableCommodity(rawValue: parts[1])
    }

    init?(_ prices: PricesResponse) {
        guard let lead = prices.lead, let latest = lead.points.last else { return nil }
        // Both ends are the server's: a phone's clock can be days off.
        let age = Staleness.days(generatedAt: prices.generatedAt, lastObservedAt: latest.date)
        title = age.map { $0 <= Self.todayForDays } == true ? "Цени днес" : "Последна цена"
        price = lead.headline(latest.price)
        details = SeriesSource.parts(of: lead)
            + [latest.day.map(BgDate.dayMonth),
               age.flatMap { $0 >= Staleness.concerning ? "преди \(Plural.bg($0, "ден", "дни"))" : nil }].compactMap { $0 }
    }
}

/// The row itself. It opens «Тенденции» on the same crop, for a person who may
/// open it.
struct ChannelPriceRow: View {
    let price: ChannelPrice
    let onOpen: (() -> Void)?

    var body: some View {
        if let onOpen {
            Button(action: onOpen) { words }
                .buttonStyle(.borderless)
                .accessibilityLabel(spoken)
                .accessibilityHint("Отваря Тенденции")
                .accessibilityInputLabels(A11y.spokenNames(price.title, "Цени", "Тенденции", "Prices"))
        } else {
            words
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
        }
    }

    private var words: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(price.title).font(.caption.weight(.semibold)).foregroundStyle(Palette.Gold.text)
                Text(price.price).font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.Field.text)
                Text(price.details.joined(separator: ", ")).font(.caption).foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if onOpen != nil {
                Spacer(minLength: 8)
                Image(systemName: "chart.line.uptrend.xyaxis").foregroundStyle(Palette.Gold.text)
            }
        }
        .multilineTextAlignment(.leading)
        .contentShape(Rectangle())
    }

    private var spoken: String { A11y.sentence([price.title, price.price] + price.details) }
}
