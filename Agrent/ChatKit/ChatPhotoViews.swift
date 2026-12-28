import PhotosUI
import SwiftUI

/// A message's photo inside its bubble (agri-saas #3859). A tap opens it
/// whole; when it did not load, a tap asks again.
///
/// The frame is the same before, during and after loading. A conversation
/// opens at its end, and a picture that grew as it arrived would push the
/// newest message off the screen.
struct ChatPhotoThumbnail: View {
    let messageID: String
    let photos: ChatPhotos
    /// Why it is not here: the bubble says it too.
    @Binding var failure: String?
    let open: () -> Void

    @State private var image: UIImage?
    /// Raised by a tap on a failed one: `.task` runs again.
    @State private var attempt = 0

    /// With its 4-point edge and the ⋯ beside it, what a 320-point phone has.
    static let size = CGSize(width: 232, height: 174)

    var body: some View {
        Button {
            if failure == nil { open() } else { attempt += 1 }
        } label: {
            ZStack {
                Palette.Field.fill
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: Self.size.width, height: Self.size.height)
                } else if let failure {
                    Label(failure, systemImage: "arrow.clockwise")
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .minimumScaleFactor(0.5)
                        .padding(8)
                } else {
                    ProgressView()
                }
            }
            .frame(width: Self.size.width, height: Self.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            // `scaledToFill` spills outside the frame, and so would the tap.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .task(id: attempt) { await load() }
    }

    private func load() async {
        if image != nil { return }
        failure = nil
        do {
            image = try await photos.bubble(messageID)
        } catch {
            if !Task.isCancelled { failure = ChatPhotos.text(for: error) }
        }
    }
}

/// The photo a bubble opened, for `sheet(item:)`.
struct ChatPhotoSubject: Identifiable, Equatable {
    let id: String
    /// Whose it is, as the bubble's caption says: «Вие», or the name.
    let from: String
}

/// One photo, whole: pinch or double-tap to look closer.
///
/// NOT Quick Look, which the app uses for documents: it takes a file, and
/// nothing of a conversation is written to one.
struct ChatPhotoViewer: View {
    let subject: ChatPhotoSubject
    let photos: ChatPhotos

    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Group {
                if let image {
                    ZoomableImage(image: image, label: A11y.sentence([ChatWords.photo, subject.from]))
                } else if let failure {
                    ErrorState(message: failure) { await load() }
                } else {
                    ProgressView("Зареждане…").frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .pageBackground()
            .inlineTitle(ChatWords.photo)
            .floatingClose { dismiss() }
        }
        .closesForRoutes()
        .task { await load() }
    }

    private func load() async {
        // The bubble's smaller one at once; the full one when it arrives.
        if image == nil { image = photos.ready(subject.id) }
        failure = nil
        do {
            image = try await photos.full(subject.id)
        } catch {
            if !Task.isCancelled, image == nil { failure = ChatPhotos.text(for: error) }
        }
    }
}

/// UIKit's scroll view, because SwiftUI on iOS 17 has no zoom that keeps the
/// point under the fingers and lets the picture be dragged about.
private struct ZoomableImage: UIViewRepresentable {
    let image: UIImage
    let label: String

    func makeUIView(context: Context) -> ZoomView { ZoomView() }

    func updateUIView(_ view: ZoomView, context: Context) {
        view.picture.image = image
        view.picture.accessibilityLabel = label
    }

    final class ZoomView: UIScrollView, UIScrollViewDelegate {
        let picture = UIImageView()
        private var fitted = CGSize.zero

        init() {
            super.init(frame: .zero)
            delegate = self
            maximumZoomScale = 5
            showsVerticalScrollIndicator = false
            showsHorizontalScrollIndicator = false
            contentInsetAdjustmentBehavior = .never
            picture.contentMode = .scaleAspectFit
            picture.isAccessibilityElement = true
            picture.accessibilityTraits = .image
            addSubview(picture)
            let twice = UITapGestureRecognizer(target: self, action: #selector(toggleZoom))
            twice.numberOfTapsRequired = 2
            addGestureRecognizer(twice)
        }

        required init?(coder: NSCoder) { fatalError("not from a storyboard") }

        /// Refitted when the space changes, a rotation, and left alone while
        /// a zoom moves only the bounds' origin.
        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.size != fitted else { return }
            fitted = bounds.size
            zoomScale = 1
            picture.frame = CGRect(origin: .zero, size: fitted)
            contentSize = fitted
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

        @objc private func toggleZoom() {
            setZoomScale(zoomScale > 1 ? 1 : 2.5, animated: !UIAccessibility.isReduceMotionEnabled)
        }
    }
}

/// «Добави снимка» beside the composer's field: the camera or the library,
/// one photo.
struct ChatPhotoButton: View {
    let disabled: Bool
    /// Told to the composer, which does not send meanwhile.
    @Binding var preparing: Bool
    /// The library or the camera is over the conversation.
    @Binding var covering: Bool
    let take: (ChatPhotoDraft) -> Void
    let refuse: (String) -> Void

    @State private var photographing = false
    @State private var choosing = false
    @State private var picked: PhotosPickerItem?
    /// Taken by the camera, handed on once its cover has gone.
    @State private var captured: UIImage?
    /// The latest choice being made ready. A second one replaces it, so an
    /// older photo that decodes slower cannot take its place.
    @State private var latest: UUID?

    var body: some View {
        Menu {
            // One kept only in iCloud may never arrive without signal, and
            // Send waits for it.
            if preparing {
                Button(ChatWords.removePhoto, systemImage: "xmark") {
                    latest = nil
                    preparing = false
                }
            }
            if CameraPicker.isAvailable {
                Button("Снимай", systemImage: "camera") { photographing = true }
            }
            Button("Избери от снимките", systemImage: "photo.on.rectangle") { choosing = true }
        } label: {
            Group {
                if preparing {
                    ProgressView()
                } else {
                    Label(ChatWords.addPhoto, systemImage: "camera")
                        .labelStyle(.iconOnly)
                        .font(.title3)
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .disabled(disabled)
        .accessibilityLabel(ChatWords.addPhoto)
        .accessibilityInputLabels(A11y.Spoken.addPhoto)
        .fullScreenCover(isPresented: $photographing, onDismiss: handOn) {
            CameraPicker { image in
                captured = image
                photographing = false
            } onCancel: {
                photographing = false
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $choosing, selection: $picked, matching: .images)
        .onChange(of: choosing || photographing) { _, over in covering = over }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            prepare {
                guard let data = try? await item.loadTransferable(type: Data.self) else { return nil }
                return await ChatPhotoDraft.make(from: data)
            }
        }
    }

    private func handOn() {
        guard let image = captured else { return }
        captured = nil
        prepare { await ChatPhotoDraft.make(from: image) }
    }

    private func prepare(_ make: @escaping @MainActor () async -> ChatPhotoDraft?) {
        let mine = UUID()
        latest = mine
        preparing = true
        Task {
            let draft = await make()
            guard latest == mine else { return }
            preparing = false
            if let draft { take(draft) } else { refuse(ChatWords.photoUnreadable) }
        }
    }
}

/// The chosen photo above the field, until it is sent or taken away.
struct ChatPhotoPreview: View {
    let photo: ChatPhotoDraft
    let sending: Bool
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(uiImage: photo.preview)
                .resizable()
                .scaledToFill()
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
            Text(sending ? "Снимката се изпраща…" : "Снимка към съобщението")
                .font(.footnote)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: remove) {
                Label(ChatWords.removePhoto, systemImage: "xmark.circle.fill")
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .disabled(sending)
            .accessibilityLabel(ChatWords.removePhoto)
            .accessibilityInputLabels(A11y.Spoken.removePhoto)
        }
    }
}
