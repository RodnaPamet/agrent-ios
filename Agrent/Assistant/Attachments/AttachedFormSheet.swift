import SwiftUI

/// The form an attached file goes to (#911): each is the one the app already
/// has, opened with the file in it. Nothing is saved before its own button.
struct AttachedFormSheet: View {
    let form: AttachedForm
    let file: AttachedFile
    let onSaved: () -> Void

    var body: some View {
        switch form {
        case .invoice: AttachedInvoice(file: file, onSaved: onSaved)
        case .delivery: AttachedDelivery(file: file, onSaved: onSaved)
        case .soil: AttachedSoilReport(file: file, onSaved: onSaved)
        case .plant: PhotoHintView(starting: UIImage(data: file.upload.data))
        case .document: AttachedDocument(file: file, onSaved: onSaved)
        case .boundaries: AttachedBoundaries(file: file, onSaved: onSaved)
        case .table: TableImportView(file: file.upload, onSaved: onSaved)
        }
    }
}

/// The invoice read, then its lines to check. A read spends the farm's AI
/// allowance, so a failed one is tried again only by the person.
private struct AttachedInvoice: View {
    let file: AttachedFile
    let onSaved: () -> Void
    @State private var form: InvoiceForm?
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let form {
            InvoiceReviewView(form: form, crops: [], onSaved: onSaved)
        } else {
            NavigationStack {
                Group {
                    if let failure {
                        ErrorState(message: failure) { await read() }
                    } else {
                        ProgressView(AttachmentText.readingInvoice)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .pageBackground()
                .inlineTitle(AttachedForm.invoice.title)
                .floatingClose { dismiss() }
            }
            // A link or a notification closes it to show where it leads (#714).
            .closesForRoutes()
            .task { await read() }
        }
    }

    private func read() async {
        failure = nil
        // One whose answer was lost is settled first (#918).
        if let unanswered = InvoiceForms.shared.unanswered() {
            form = unanswered
            return
        }
        do {
            let scan = try await InvoiceScanAPI.scan(file.upload.data, fileName: file.upload.fileName,
                                                     mimeType: file.upload.mimeType)
            if scan.lines.isEmpty {
                failure = UserMessage.bulgarian["INVOICE_NO_USABLE_LINES"]
            } else {
                form = InvoiceForm(InvoiceReview(scan, crops: []))
            }
        } catch {
            guard !Task.isCancelled else { return }
            failure = UserMessage.text(for: error)
        }
    }
}

/// «Нов документ», with the farm's own rule for how long it is kept.
private struct AttachedDocument: View {
    let file: AttachedFile
    let onSaved: () -> Void
    @State private var store = DocumentsStore()
    @State private var showsMessage = false

    var body: some View {
        DocumentUploadSheet(file: file.upload, settings: store.settings.value, store: store, onUploaded: onSaved)
            .task { await store.load() }
            // «Документи» says a refusal over its list; here there is no list.
            .onChange(of: store.message) { _, message in showsMessage = message != nil }
            .alert("Документи", isPresented: $showsMessage, presenting: store.message) { _ in
                Button("Затвори", role: .cancel) { store.message = nil }
            } message: { message in
                Text(message)
            }
    }
}

/// «Импорт на граници» once the blocks are here: the window has to offer them.
private struct AttachedBoundaries: View {
    let file: AttachedFile
    let onSaved: () -> Void
    @State private var blocks = LocationsStore()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        switch blocks.state {
        case .loaded(let list, _):
            SpatialImportView(blocks: list, starting: file.boundaries, onImported: onSaved, onFinished: {})
        case .loading, .failed:
            NavigationStack {
                Group {
                    if case .failed(let message) = blocks.state {
                        ErrorState(message: message) { await blocks.load() }
                    } else {
                        ProgressView(AttachmentText.loadingBlocks)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .pageBackground()
                .inlineTitle(AttachedForm.boundaries.title)
                .floatingClose { dismiss() }
            }
            // A link or a notification closes it to show where it leads (#714).
            .closesForRoutes()
            .task { await blocks.load() }
        }
    }
}
