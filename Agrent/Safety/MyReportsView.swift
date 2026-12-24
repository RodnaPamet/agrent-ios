import SwiftUI

/// «Моите сигнали» under «Профил» (agri-saas #3876): every report I sent and
/// what came of it. Never behind the blocking flag: reporting is a legal duty
/// (DSA Art 16), and so is answering it.
struct MyReportsView: View {
    @State private var store = MyReportsStore()

    var body: some View {
        List {
            switch store.reports {
            case .loading:
                ProgressView("Зареждане…").frame(maxWidth: .infinity).pageRow()
            case .failed(let message):
                ErrorState(message: message) { await store.load() }.pageRow()
            case .loaded(let rows, _):
                Section {
                    if rows.isEmpty {
                        Text(SafetyText.noReports).foregroundStyle(Palette.secondaryText)
                    }
                    ForEach(rows) { MyReportRow(report: $0) }
                } footer: {
                    SectionFooter(SafetyText.reportsFooter)
                }
                .pageRow()
            }
        }
        .pageBackground()
        .inlineTitle(SafetyText.myReports)
        .refreshable { await PullToRefresh.bounded { await store.load() } }
        .task { await store.load() }
    }
}

private struct MyReportRow: View {
    let report: MyReport

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(report.subject).font(.headline)
            if let standing = report.standing {
                Text(standing).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.Gold.text)
            }
            if let reason = report.reason {
                Text(reason).font(.subheadline)
            }
            if let detail = report.detail, !detail.isEmpty {
                Text(detail).font(.subheadline).foregroundStyle(Palette.secondaryText)
            }
            Text(SafetyText.reportedOn(report.createdAt))
                .font(.footnote).foregroundStyle(Palette.secondaryText)
            // The number the outcome email names, on a line of its own: it is
            // long, and is there to be compared or copied.
            Text(SafetyText.reportNumber(report.id))
                .font(.footnote).foregroundStyle(Palette.secondaryText)
                .textSelection(.enabled)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}
