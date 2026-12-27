import UIKit
import UniformTypeIdentifiers

/// One file attached in the conversation (#911), held in memory until its
/// form has it or the person takes it away.
struct AttachedFile: Equatable, Sendable {
    let upload: DocumentUpload
    /// What the person sees it called.
    let name: String
    /// What is shown to the server to recognise it: a photo made smaller, a
    /// PDF as it is.
    let seen: Data
    /// Set for a file of field boundaries.
    let boundaries: SpatialImportFile?

    var isPhoto: Bool { upload.mimeType == "image/jpeg" }
    var isTable: Bool { TablesAPI.isTable(named: name) }
    private var isPDF: Bool { upload.mimeType == "application/pdf" }

    /// Whether anybody has to look at it to know what it is.
    var needsRecognising: Bool { (isPhoto || isPDF) && seen.count <= FileKindAPI.maxBytes }

    static func photo(_ image: UIImage) -> AttachedFile? {
        // Both are drawn again from the pixels, so the place it was taken
        // stays on the phone.
        guard let upload = DocumentUploads.photo(image), let small = PhotoHintAPI.jpeg(image) else { return nil }
        return AttachedFile(upload: upload, name: upload.suggestedName, seen: small, boundaries: nil)
    }

    static func scan(_ pages: [UIImage]) -> AttachedFile {
        let upload = DocumentUploads.scan(ScanPDF.make(pages))
        return AttachedFile(upload: upload, name: upload.suggestedName, seen: upload.data, boundaries: nil)
    }

    /// A file from «Файлове». Boundaries by their name, a picture as a photo,
    /// the rest as it is.
    static func file(at url: URL) -> Result<AttachedFile, DocumentUploads.Refusal> {
        DocumentUploads.file(at: url).flatMap { upload in
            let name = url.lastPathComponent
            if let format = SpatialImportFormat.forFile(named: name) {
                let file = SpatialImportFile(name: name, bytes: upload.data, format: format)
                return .success(AttachedFile(upload: upload, name: name, seen: upload.data, boundaries: file))
            }
            if UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true {
                guard let photo = UIImage(data: upload.data).flatMap(photo) else { return .failure(.unreadable) }
                return .success(photo)
            }
            return .success(AttachedFile(upload: upload, name: name, seen: upload.data, boundaries: nil))
        }
    }

    /// What it could be, when nobody recognised it: by its type alone.
    func possible(for person: Person) -> [AttachedForm] {
        var forms: [AttachedForm] = []
        if boundaries != nil, person.mayWrite { forms.append(.boundaries) }
        if isTable, person.mayWrite { forms.append(.table) }
        if isPhoto || isPDF, person.mayWrite, person.hasCosts { forms.append(.invoice) }
        if isPhoto || isPDF, person.mayWrite, person.hasStock { forms.append(.delivery) }
        if isPhoto || isPDF, person.mayWrite { forms.append(.soil) }
        if isPhoto, person.hasPlantHints { forms.append(.plant) }
        if person.mayWrite { forms.append(.document) }
        return forms
    }

    /// What decides which forms there are.
    struct Person: Equatable, Sendable {
        var mayWrite: Bool
        var hasCosts: Bool
        var hasStock: Bool
        var hasPlantHints: Bool
    }
}
