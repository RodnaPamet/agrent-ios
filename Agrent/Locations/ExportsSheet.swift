import SwiftUI

/// «Файлове за СЕУ и GPS» on the phone (agrent-ios #782; owner 2026-12-19:
/// both packs on the phone too): what the СЕУ pack will hold — and which
/// parcels ДФЗ's rules would refuse, by name — then each pack as a zip
/// through the share sheet (Files, AirDrop, mail; a USB stick via Files).
struct ExportsSheet: View {
    /// One block, or nil for every parcel on the farm.
    let locationID: String?
    @Environment(\.dismiss) private var dismiss
    @State private var preview: SeuPreview?
    @State private var failure: String?
    @State private var busy: ExportsAPI.Pack?
    @State private var shared: SharedFile?

    struct SharedFile: Identifiable { let url: URL; var id: URL { url } }

    var body: some View {
        NavigationStack {
            List {
                if let preview {
                    if preview.parcels == 0 {
                        Text(ExportsWords.empty(block: locationID != nil)).pageRow()
                    } else {
                        Section(titled: ExportsWords.seuHeading) {
                            Text(ExportsWords.summary(preview)).pageRow()
                            if !preview.rejected.isEmpty {
                                Text(ExportsWords.rejectedTitle)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Palette.warning)
                                    .pageRow()
                                ForEach(preview.rejected) { r in
                                    Text(ExportsWords.reason(r)).font(.footnote).pageRow()
                                }
                            }
                            Text(ExportsWords.projection)
                                .font(.footnote)
                                .foregroundStyle(Palette.secondaryText)
                                .pageRow()
                            if preview.exported > 0 { downloadButton(.seu, ExportsWords.downloadSeu).pageRow() }
                        }
                        if preview.forTerminal > 0 {
                            Section {
                                Text(ExportsWords.gpsNotAutomatic)
                                    .font(.footnote)
                                    .foregroundStyle(Palette.warning)
                                    .pageRow()
                                downloadButton(.terminal, ExportsWords.downloadGps).pageRow()
                            } header: {
                                InfoHeader(ExportsWords.gpsHeading, explains: ExportsWords.gpsDescription)
                            }
                        }
                    }
                } else if failure == nil {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text(ExportsWords.loading).foregroundStyle(Palette.secondaryText)
                    }
                    .pageRow()
                }
                if let failure {
                    Text(failure).foregroundStyle(Palette.error).pageRow()
                }
            }
            .pageBackground()
            .inlineTitle(ExportsWords.title)
            .floatingClose { dismiss() }
            .task { await load() }
            .sheet(item: $shared) { file in
                ShareSheet(items: [file.url])
            }
        }
        .closesForRoutes()
    }

    private func downloadButton(_ pack: ExportsAPI.Pack, _ title: String) -> some View {
        Button {
            Task { await download(pack) }
        } label: {
            HStack {
                Label(title, systemImage: "square.and.arrow.up")
                if busy == pack { Spacer(); ProgressView() }
            }
        }
        .disabled(busy != nil)
    }

    private func load() async {
        do {
            preview = try await ExportsAPI.preview(locationID: locationID)
        } catch {
            failure = UserMessage.text(for: error)
        }
    }

    private func download(_ pack: ExportsAPI.Pack) async {
        busy = pack
        failure = nil
        defer { busy = nil }
        do {
            shared = SharedFile(url: try await ExportsAPI.download(pack, locationID: locationID))
        } catch ExportsAPI.Failure.notAZip {
            failure = ExportsWords.notAZip
        } catch {
            failure = UserMessage.text(for: error)
        }
    }
}

/// The system share sheet for a file.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
