import SwiftUI

/// Apple Weather's mark and the link to its sources — required by the service
/// beside anything shown from it. Shared by the weather sheet and Табло's
/// weather card (#671), so the two cannot drift.
struct WeatherAttribution: View {
    let attribution: WeatherReport.Attribution?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let attribution {
            VStack(alignment: .leading, spacing: 6) {
                if let mark = scheme == .dark ? attribution.markDarkURL : attribution.markLightURL {
                    AsyncImage(url: mark) { image in
                        image.resizable().scaledToFit()
                    } placeholder: {
                        Text(attribution.serviceName).font(.footnote)
                    }
                    .frame(height: 14)
                    .accessibilityLabel(attribution.serviceName)
                }
                if let legal = attribution.legalPageURL {
                    Link("Източници на данните", destination: legal)
                        .font(.footnote)
                        // BORDERLESS, so only these words open the page (#733).
                        // In a List row a lone link answers a tap ANYWHERE in
                        // the row: the forecast under the weather curve on
                        // «Начало» opened Apple's legal page.
                        .buttonStyle(.borderless)
                        .accessibilityInputLabels(A11y.spokenNames("Източници на данните", "Data sources"))
                }
            }
        }
    }
}
