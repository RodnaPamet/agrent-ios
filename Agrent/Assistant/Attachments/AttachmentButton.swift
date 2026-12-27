import PhotosUI
import SwiftUI

/// The paperclip beside the question (#911): camera, scanner, photos, files.
struct AttachmentButton: View {
    /// In words, as a row of a form; without it the paperclip alone.
    var title: String? = nil
    let take: (AttachedFile) -> Void
    let refuse: (String) -> Void

    @State private var photographing = false
    @State private var scanning = false
    @State private var choosingPhoto = false
    @State private var importing = false
    @State private var photo: PhotosPickerItem?
    /// Taken by the camera or the scanner, handed on once its cover has gone:
    /// a form presented over one on its way down is dropped.
    @State private var captured: Result<AttachedFile, Unreadable>?

    var body: some View {
        Menu {
            if CameraPicker.isAvailable {
                Button(AttachmentText.camera, systemImage: "camera") { photographing = true }
            }
            if DocumentScanner.isAvailable {
                Button(AttachmentText.scan, systemImage: "doc.viewfinder") { scanning = true }
            }
            Button(AttachmentText.photos, systemImage: "photo.on.rectangle") { choosingPhoto = true }
            Button(AttachmentText.files, systemImage: "folder") { importing = true }
        } label: {
            if let title {
                Label(title, systemImage: "doc.viewfinder").frame(minHeight: 44).contentShape(Rectangle())
            } else {
                Label(AttachmentText.attach, systemImage: "paperclip")
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
        }
        .accessibilityLabel(title ?? AttachmentText.attach)
        .accessibilityInputLabels(A11y.spokenNames(AttachmentText.attach, "Файл", "Attach"))
        .fullScreenCover(isPresented: $photographing, onDismiss: handOn) {
            CameraPicker { image in
                captured = read(image)
                photographing = false
            } onCancel: {
                photographing = false
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $scanning, onDismiss: handOn) {
            DocumentScanner { pages in
                if !pages.isEmpty { captured = .success(.scan(pages)) }
                scanning = false
            } onCancel: {
                scanning = false
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $choosingPhoto, selection: $photo, matching: .images)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                captured = read(data.flatMap(UIImage.init(data:)))
                handOn()
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
            // Put away without a choice is not a failure to say.
            guard case .success(let url) = result else { return }
            switch AttachedFile.file(at: url) {
            case .success(let file): take(file)
            case .failure(let refusal): refuse(refusal.message)
            }
        }
    }

    private struct Unreadable: Error {}

    private func read(_ image: UIImage?) -> Result<AttachedFile, Unreadable> {
        image.flatMap(AttachedFile.photo).map(Result.success) ?? .failure(Unreadable())
    }

    private func handOn() {
        guard let captured else { return }
        self.captured = nil
        switch captured {
        case .success(let file): take(file)
        case .failure: refuse(AttachmentText.unreadablePhoto)
        }
    }
}
