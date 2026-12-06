import SwiftUI

/// «Разходи» on «Начало» (#715): the campaign's EUR total and its figure per
/// дка, then «Разходи»'s own two graphs — by month across the campaign, and
/// by type. Minimum text, as Табло's revamp asked (#671): a label only where
/// a figure is missing or something was left out.
struct CampaignCostsCard: View {
    let costs: CampaignCosts
    /// What a tap on the month chart does: the card's own tap is the
    /// caller's, and the chart takes its taps first.
    var onTap: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            totals
            if costs.isEmpty {
                Text(CampaignCostsWords.empty(costs.campaign))
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                if !costs.breakdown.months.isEmpty {
                    CostMonthsChart(months: costs.breakdown.months, order: costs.order,
                                    span: costs.months(), onTap: onTap)
                        .padding(.vertical, 4)
                }
                if !costs.typeBars.isEmpty {
                    CostTypeTotalsChart(bars: costs.typeBars, order: costs.order,
                                        spokenTitle: "Разходи по вид за \(costs.campaign.label.lowercased()), в евро")
                }
                if let without = CampaignCostsWords.without(costs.breakdown.otherCurrencies) {
                    Text(without)
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// «Кампания 2026–2027», the total, and the figure per дка beside it —
    /// under it at the accessibility sizes (`AdaptiveRow`). One element to
    /// VoiceOver, read as the sentence the three make.
    private var totals: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(costs.campaign.label)
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)
            AdaptiveRow(spacing: 12) {
                Text(costs.euro.text)
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                    // The figure per дка at the far end while the two fit on
                    // a line; a width that changes no ideal size, so
                    // `AdaptiveRow` still stacks them when they do not.
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let perDca = costs.perDca {
                    Text(CampaignCostsWords.perDca(perDca))
                        .font(.subheadline.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(Palette.secondaryText)
                }
            }
            if costs.hasNoLand {
                Text(CampaignCostsWords.noLand)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(A11y.sentence([
            "Разходи за \(costs.campaign.label.lowercased())",
            costs.euro.text,
            costs.perDca.map(CampaignCostsWords.perDca),
            costs.hasNoLand ? CampaignCostsWords.noLand : nil,
        ]))
    }
}

/// One of «Ново от МЗХ»'s documents (#715): what it is called, its series
/// and the day it appeared, and the AI's summary under its label. A tap
/// opens the document in Safari: it is МЗХ's page, not the app's.
struct MzhDocumentRow: View {
    let document: MzhDocument

    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let link = document.link {
            Button {
                openURL(link)
            } label: {
                content.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // On the button itself, which stays one element with its action:
            // the sentence replaces the label its texts would make.
            .accessibilityLabel(spoken)
            .accessibilityAddTraits(.isLink)
            .accessibilityHint(MzhWords.opens)
            // The heading is what is on screen and short enough to say.
            .accessibilityInputLabels([document.heading])
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(document.heading)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.primary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            MetaRow {
                if let series = document.seriesLine {
                    Text(series)
                    if day != nil { MetaSeparator() }
                }
                if let day { Text(day) }
            }
            .font(.caption)
            .foregroundStyle(Palette.secondaryText)
            if let summary = document.shownSummary {
                VStack(alignment: .leading, spacing: 2) {
                    Label(MzhWords.summaryLabel, systemImage: "sparkles")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.accent)
                    Text(summary)
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .multilineTextAlignment(.leading)
                        // A model's words: a few lines at most, then the
                        // document — more of them at the accessibility sizes,
                        // where three lines are hardly a sentence.
                        .lineLimit(typeSize.isAccessibilitySize ? 10 : 4)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// «18 ноември», with the year when it is not this year's.
    /// None for a back-catalogue document (#737): its only date is when the
    /// server first crawled МЗХ's page, which is not when МЗХ published it.
    private var day: String? {
        document.baseline ? nil : document.firstSeenAt.map { BgDate.rowDay($0) }
    }

    /// The row as one sentence, the summary under its label read as such.
    private var spoken: String {
        A11y.sentence([
            document.heading,
            document.seriesLine,
            day,
            document.shownSummary.map { "\(MzhWords.summaryLabel): \($0)" },
        ])
    }
}
