import SwiftUI

/// «Изтегли за СЕУ» for the ФБ selected on the «Ортофотокарта» (agrent-ios
/// #796): what goes into the file and what ДФЗ's rules would refuse, by
/// number, then the zip through the share sheet.
struct SeuBlocksSheet: View {
    let blocks: [OrthoBlock]
    @Environment(\.dismiss) private var dismiss
    @State private var preview: SeuPreview?
    @State private var failure: String?
    @State private var busy = false
    @State private var shared: ExportsSheet.SharedFile?

    var body: some View {
        NavigationStack {
            List {
                if let preview {
                    Section {
                        Text(FbSelectionWords.summary(preview)).pageRow()
                        if !preview.rejected.isEmpty {
                            Text(ExportsWords.rejectedTitle)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Palette.warning)
                                .pageRow()
                            ForEach(preview.rejected) { Text(ExportsWords.reason($0)).font(.footnote).pageRow() }
                        }
                        Text(FbSelectionWords.note)
                            .font(.footnote)
                            .foregroundStyle(Palette.secondaryText)
                            .pageRow()
                        Text(ExportsWords.projection)
                            .font(.footnote)
                            .foregroundStyle(Palette.secondaryText)
                            .pageRow()
                        if preview.exported > 0 {
                            Button {
                                Task { await download() }
                            } label: {
                                HStack {
                                    Label(FbSelectionWords.export, systemImage: "square.and.arrow.up")
                                    if busy { Spacer(); ProgressView() }
                                }
                            }
                            .disabled(busy)
                            .pageRow()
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
            .inlineTitle(FbSelectionWords.sheetTitle)
            .floatingClose { dismiss() }
            .task { await load() }
            .sheet(item: $shared) { ShareSheet(items: [$0.url]) }
        }
        .closesForRoutes()
    }

    private func load() async {
        do {
            preview = try await ExportsAPI.previewBlocks(blocks)
        } catch {
            failure = UserMessage.text(for: error)
        }
    }

    private func download() async {
        busy = true
        failure = nil
        defer { busy = false }
        do {
            shared = ExportsSheet.SharedFile(url: try await ExportsAPI.downloadBlocks(blocks))
        } catch ExportsAPI.Failure.notAZip {
            failure = ExportsWords.notAZip
        } catch {
            failure = UserMessage.text(for: error)
        }
    }
}
