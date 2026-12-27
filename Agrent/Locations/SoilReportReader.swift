import Observation
import SwiftUI

/// `POST …/agro/soil-report-scan` (agri-saas #4012): a laboratory's report read
/// into the form. It keeps neither the paper nor the figures.
struct SoilReportScan: Decodable, Equatable, Sendable {
    struct Sample: Decodable, Equatable, Sendable {
        /// What the report calls it. It is not matched to a parcel.
        let place: String?
        let report: SoilReport
        /// nil when the report does not say it.
        let sampledOn: String?
        /// Printed in the report and not filled in.
        let leftOut: [String]

        private enum CodingKeys: String, CodingKey { case place, analysis, leftOut }
        private struct Day: Decodable { let sampledOn: String? }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            place = try c.decodeIfPresent(String.self, forKey: .place)
            report = try c.decode(SoilReport.self, forKey: .analysis)
            sampledOn = try c.decode(Day.self, forKey: .analysis).sampledOn
            leftOut = try c.decodeIfPresent([String].self, forKey: .leftOut) ?? []
        }

        var day: Date? { sampledOn.flatMap(BgDate.parseISODay) }
        func name(_ number: Int) -> String { place?.recorded ?? "Проба \(number)" }
    }

    let samples: [Sample]
    let more: Int
}

enum SoilReportAPI {
    static var path: String { "\(FarmPath.root)/agro/soil-report-scan" }

    /// SENDS THE PAPER to the server and on to the AI, after the person agreed.
    /// Not retried: a read spends the farm's allowance.
    static func scan(_ file: DocumentUpload) async throws -> SoilReportScan {
        let data = try await APIClient.shared.postMultipart(
            path, file: file.data, fileName: file.fileName, mimeType: file.mimeType)
        return try await APIClient.shared.decode(data, as: SoilReportScan.self)
    }
}

/// One paper at a time, from its photo to the sample the person chose.
@MainActor
@Observable
final class SoilReportReader {
    enum Phase: Equatable { case idle, reading, read, failed(String) }

    private(set) var phase: Phase = .idle
    private(set) var samples: [SoilReportScan.Sample] = []
    private(set) var more = 0
    private(set) var chosen: Int?
    @ObservationIgnored private let scan: @MainActor (DocumentUpload) async throws -> SoilReportScan

    init(scan: @escaping @MainActor (DocumentUpload) async throws -> SoilReportScan = { try await SoilReportAPI.scan($0) }) {
        self.scan = scan
    }

    /// The sample to fill the form with, when there is only one: of several, the
    /// person says which is this parcel's.
    func read(_ file: AttachedFile) async -> SoilReportScan.Sample? {
        guard phase != .reading else { return nil }
        phase = .reading
        (samples, more, chosen) = ([], 0, nil)
        do {
            let found = try await scan(file.upload)
            (samples, more) = (found.samples, found.more)
            phase = .read
            guard samples.count == 1 else { return nil }
            chosen = 0
            return samples[0]
        } catch {
            phase = .failed(UserMessage.text(for: error))
            return nil
        }
    }

    func choose(_ index: Int) { chosen = index }
    func refuse(_ why: String) { phase = .failed(why) }

    /// What the paper had and the form has not, by the form's own words.
    var leftOut: String? {
        guard let chosen else { return nil }
        let names = samples[chosen].leftOut.map { SoilReport.Value(rawValue: $0)?.label ?? $0 }
        return names.isEmpty ? nil : "Не попълних: \(names.joined(separator: ", ")). Мярката липсва или стойността изглежда сгрешена."
    }
}

/// «Прочети протокола» over a new analysis.
struct SoilReportReading: View {
    let reader: SoilReportReader
    /// Attached in the conversation: read without being chosen again.
    var paper: AttachedFile? = nil
    let fill: (SoilReportScan.Sample) -> Void

    @State private var consent = AIConsent.shared
    @State private var asking = false
    /// Chosen before the person agreed: read once they have.
    @State private var waiting: AttachedFile?

    var body: some View {
        Section {
            if reader.phase == .reading {
                HStack(spacing: 10) {
                    ProgressView().accessibilityHidden(true)
                    Text("Чета протокола…")
                }
            } else {
                AttachmentButton(title: "Прочети от снимка или PDF") { take($0) } refuse: { reader.refuse($0) }
            }
            if reader.samples.count > 1 {
                ForEach(Array(reader.samples.enumerated()), id: \.offset) { index, sample in
                    ChoiceRow(title: sample.name(index + 1), chosen: reader.chosen == index) {
                        reader.choose(index)
                        fill(sample)
                    }
                }
            }
        } header: {
            SectionHeader(reader.samples.count > 1 ? "Коя проба е от този парцел" : "От протокола")
        } footer: {
            SectionFooter {
                if case .failed(let why) = reader.phase { Text(why).foregroundStyle(Palette.error) }
                if reader.chosen != nil { Text("Попълних стойностите от протокола. Сравнете ги с него, преди да запазите.") }
                if let leftOut = reader.leftOut { Text(leftOut).foregroundStyle(Palette.warning) }
                if reader.more > 0 { Text("Още \(reader.more) проби не са показани. Снимайте само страницата с тази проба.") }
            }
        }
        .asksAIConsent(isPresented: $asking) {
            if let file = waiting { read(file) }
            waiting = nil
        }
        .task {
            await consent.refreshIfUnknown()
            // Once: a paper already read, or refused, is not read again by itself.
            if let paper, reader.phase == .idle { take(paper) }
        }
    }

    private func take(_ file: AttachedFile) {
        guard !consent.needsConsent else {
            waiting = file
            asking = true
            return
        }
        read(file)
    }

    private func read(_ file: AttachedFile) {
        Task { if let only = await reader.read(file) { fill(only) } }
    }
}
