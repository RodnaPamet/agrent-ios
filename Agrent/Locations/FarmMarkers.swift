import MapKit
import PhotosUI
import SwiftUI

/// Map markers (agrent-ios#805; owner, 2026-12-20/21): a farm's own pins with
/// a note and an optional photo, on «Карта» for every member. Holding a spot
/// adds one; on «Ортофотокарта», where holding a ФБ already starts the СЕУ
/// selection (#796), holding a ФБ first asks which of the two is meant —
/// «Добави маркер» / «Избери ФБ» — and the answer holds for the rest of that
/// visit to the map (`MarkerHoldChoice`, kept in the screen's state, so
/// leaving and coming back asks again).
enum FarmMarkerWords {
    static let add = "Добави маркер"
    static let pickBlock = "Избери ФБ"
    static let askTitle = "Какво да направи задържането?"
    static let askNote = "Изборът важи, докато сте на картата."
    static let newTitle = "Нов маркер"
    static let title = "Маркер"
    static let note = "Бележка"
    static let notePrompt = "Какво има тук?"
    static let photo = "Снимка"
    static let addPhoto = "Добави снимка"
    static let takePhoto = "Снимай"
    static let removeTitle = "Изтрий маркера"
    static let removed = "Маркерът е изтрит."
    static let undo = "Отмени"
    static let save = "Запази"
    static let photoUnavailable = "Снимката не може да се покаже."

    /// What VoiceOver says for a pin: its note, or that it has none.
    static func spoken(_ marker: FarmMarkersAPI.Marker) -> String {
        marker.note.isEmpty ? "Маркер без бележка" : "Маркер: \(marker.note)"
    }
}

/// The answer to «Добави маркер» / «Избери ФБ», for one visit to the map.
enum MarkerHoldChoice: Equatable, Sendable {
    case marker
    case block
}

/// What a hold on the map does, decided from where it landed and what the
/// farmer already said this visit. A pure function so the rule is tested.
enum MarkerHold {
    enum Outcome: Equatable {
        case addMarker
        case pickBlock
        case ask
        case nothing
    }

    /// - Parameters:
    ///   - onBlock: a ФБ is under the finger and ФБ selection is offered here
    ///     (the orthophoto, for whoever may download the СЕУ pack it makes,
    ///     never a MECHANISATOR).
    ///   - mayAdd: this person may add markers (writers).
    ///   - remembered: the answer given earlier this visit, if any.
    static func outcome(onBlock: Bool, mayAdd: Bool, remembered: MarkerHoldChoice?) -> Outcome {
        guard onBlock else { return mayAdd ? .addMarker : .nothing }
        guard mayAdd else { return .pickBlock }
        switch remembered {
        case .marker: return .addMarker
        case .block: return .pickBlock
        case nil: return .ask
        }
    }
}

/// The farm's markers, read with the map, and the writes on them. A removal
/// waits five seconds behind «Отмени» before it is sent, as a treatment's
/// does — nothing is deleted until the window closes.
@MainActor @Observable
final class FarmMarkersStore {
    private(set) var markers: [FarmMarkersAPI.Marker] = []
    /// The marker inside its five seconds of «Отмени».
    private(set) var pendingRemoval: FarmMarkersAPI.Marker?
    private var removal: Task<Void, Never>?
    private let undoWindow: Duration
    private var createKey = CreateKey<FarmMarkersAPI.NewMarker>()

    /// Five seconds, as every «Отмени» here; a test shortens it.
    init(markers: [FarmMarkersAPI.Marker] = [], undoWindow: Duration = .seconds(5)) {
        self.markers = markers
        self.undoWindow = undoWindow
    }

    /// The pins drawn: everything but the one being removed.
    var shown: [FarmMarkersAPI.Marker] {
        markers.filter { $0.id != pendingRemoval?.id }
    }

    func load() async {
        if let read = try? await FarmMarkersAPI.list() { markers = read }
    }

    /// The marker, then its photo. A photo that fails leaves the marker made
    /// and says so, rather than losing the note with it.
    func add(
        at coordinate: CLLocationCoordinate2D, note: String, photo: Data?,
        create: (FarmMarkersAPI.NewMarker, String) async throws -> FarmMarkersAPI.Marker = FarmMarkersAPI.create(_:idempotencyKey:),
        attach: (String, Data) async throws -> FarmMarkersAPI.Marker = FarmMarkersAPI.attachPhoto(_:jpeg:)
    ) async throws -> String? {
        let marker = FarmMarkersAPI.NewMarker(lat: coordinate.latitude, lon: coordinate.longitude, note: note)
        var made: FarmMarkersAPI.Marker
        do {
            made = try await create(marker, createKey.key(for: marker))
        } catch {
            createKey.failed(error)
            throw error
        }
        // A repeat answers with the first try's marker, which a reload in
        // between may have brought already.
        markers.removeAll { $0.id == made.id }
        markers.insert(made, at: 0)
        guard let photo else {
            createKey.succeeded()
            return nil
        }
        // The key outlives a photo that failed: the sheet stays open, and
        // «Запази» again must reach THIS marker rather than make another.
        do {
            made = try await attach(made.id, photo)
            replace(made)
            createKey.succeeded()
            return nil
        } catch {
            return "Маркерът е добавен, но снимката не беше качена. " + UserMessage.text(for: error)
        }
    }

    func saveNote(_ marker: FarmMarkersAPI.Marker, note: String) async throws {
        replace(try await FarmMarkersAPI.updateNote(marker.id, note: note))
    }

    func attachPhoto(_ marker: FarmMarkersAPI.Marker, jpeg: Data) async throws {
        replace(try await FarmMarkersAPI.attachPhoto(marker.id, jpeg: jpeg))
    }

    /// Hidden at once; sent when «Отмени» has had its five seconds.
    func remove(_ marker: FarmMarkersAPI.Marker, send: @escaping @Sendable (String) async throws -> Void = FarmMarkersAPI.delete) {
        commitPending()
        pendingRemoval = marker
        let window = undoWindow
        removal = Task { [weak self] in
            try? await Task.sleep(for: window)
            guard !Task.isCancelled else { return }
            await self?.finish(marker, send: send)
        }
    }

    func undo() {
        removal?.cancel()
        removal = nil
        pendingRemoval = nil
    }

    private func finish(_ marker: FarmMarkersAPI.Marker, send: (String) async throws -> Void) async {
        guard pendingRemoval?.id == marker.id else { return }
        do {
            try await send(marker.id)
            markers.removeAll { $0.id == marker.id }
        } catch {
            // Refused: it comes back, as it was.
        }
        if pendingRemoval?.id == marker.id { pendingRemoval = nil }
        removal = nil
    }

    /// A second removal sends the first at once rather than losing it.
    private func commitPending() {
        guard let previous = pendingRemoval else { return }
        removal?.cancel()
        removal = nil
        pendingRemoval = nil
        markers.removeAll { $0.id == previous.id }
        Task { try? await FarmMarkersAPI.delete(previous.id) }
    }

    private func replace(_ marker: FarmMarkersAPI.Marker) {
        if let index = markers.firstIndex(where: { $0.id == marker.id }) { markers[index] = marker }
    }
}

/// A marker on the MKMapView.
final class FarmMarkerAnnotation: NSObject, MKAnnotation {
    let marker: FarmMarkersAPI.Marker
    let coordinate: CLLocationCoordinate2D

    init(_ marker: FarmMarkersAPI.Marker) {
        self.marker = marker
        self.coordinate = CLLocationCoordinate2D(latitude: marker.lat, longitude: marker.lon)
    }

    var title: String? { nil }
}

/// The pin: MapKit's own marker, so it is a button for VoiceOver and Voice
/// Control with no work, in the search highlight's colour — the one colour
/// already chosen to stand out on the orthophoto.
final class FarmMarkerAnnotationView: MKMarkerAnnotationView {
    static let reuse = "farmMarker"

    func show(_ annotation: FarmMarkerAnnotation) {
        markerTintColor = UIColor(Palette.Map.found)
        glyphImage = UIImage(systemName: annotation.marker.hasPhoto ? "camera.fill" : "mappin")
        displayPriority = .required
        canShowCallout = false
        isAccessibilityElement = true
        accessibilityLabel = FarmMarkerWords.spoken(annotation.marker)
        accessibilityTraits = .button
        // Map content, for the screenshot suite's overlap check: a marker
        // moves with the map and may pass under a floating control.
        accessibilityIdentifier = "map-content.marker"
    }
}

/// «Нов маркер»: a note and, optionally, a photo — taken or picked.
struct NewFarmMarkerSheet: View {
    let coordinate: CLLocationCoordinate2D
    let store: FarmMarkersStore

    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @State private var photo: UIImage?
    @State private var picked: PhotosPickerItem?
    @State private var photographing = false
    @State private var saving = false
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            // On the page itself, as every page of boxes: inside a form's
            // card each heading had a patch of the page's colour behind it.
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    FormSections {
                        FormSection(FarmMarkerWords.note) {
                            TextField(FarmMarkerWords.note, text: $note, prompt: .fieldPrompt(FarmMarkerWords.notePrompt), axis: .vertical)
                                .lineLimit(2...6)
                        }
                        FormSection(FarmMarkerWords.photo) {
                            MarkerPhotoPicker(photo: $photo, picked: $picked, photographing: $photographing)
                        }
                    }
                    if let failure {
                        Text(failure)
                            .font(.footnote)
                            .foregroundStyle(Palette.error)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .pageBackground()
            .inlineTitle(FarmMarkerWords.newTitle)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отказ") { dismiss() }
                        .disabled(saving)
                        .accessibilityInputLabels(A11y.Spoken.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(FarmMarkerWords.save) { Task { await save() } }
                        .disabled(saving)
                        .accessibilityInputLabels(A11y.spokenNames(FarmMarkerWords.save, "Save"))
                }
            }
            .interactiveDismissDisabled(saving)
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        do {
            let jpeg = photo.flatMap(FarmMarkersAPI.jpeg)
            if let note = try await store.add(at: coordinate, note: note.trimmingCharacters(in: .whitespacesAndNewlines), photo: jpeg) {
                // Made, photo refused: the marker stays; the sheet says why.
                failure = note
                return
            }
            dismiss()
        } catch {
            failure = UserMessage.text(for: error)
        }
    }
}

/// A marker opened from the map: its note (editable for writers), its photo,
/// and «Изтрий маркера» behind five seconds of «Отмени».
struct FarmMarkerSheet: View {
    let marker: FarmMarkersAPI.Marker
    let store: FarmMarkersStore
    let mayEdit: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var note: String
    @State private var image: UIImage?
    @State private var photoFailed = false
    @State private var newPhoto: UIImage?
    @State private var picked: PhotosPickerItem?
    @State private var photographing = false
    @State private var saving = false
    @State private var failure: String?

    init(marker: FarmMarkersAPI.Marker, store: FarmMarkersStore, mayEdit: Bool) {
        self.marker = marker
        self.store = store
        self.mayEdit = mayEdit
        _note = State(initialValue: marker.note)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    FormSections {
                        FormSection(FarmMarkerWords.note) {
                            if mayEdit {
                                TextField(FarmMarkerWords.note, text: $note, prompt: .fieldPrompt(FarmMarkerWords.notePrompt), axis: .vertical)
                                    .lineLimit(2...6)
                            } else {
                                Text(marker.note.isEmpty ? "—" : marker.note)
                            }
                        }
                        FormSection(FarmMarkerWords.photo) {
                            if let shown = newPhoto ?? image {
                                Image(uiImage: shown)
                                    .resizable()
                                    .scaledToFit()
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .accessibilityLabel(FarmMarkerWords.photo)
                            } else if marker.hasPhoto && !photoFailed {
                                ProgressView().frame(maxWidth: .infinity)
                            } else if photoFailed {
                                Text(FarmMarkerWords.photoUnavailable).foregroundStyle(Palette.secondaryText)
                            }
                            if mayEdit {
                                MarkerPhotoPicker(photo: $newPhoto, picked: $picked, photographing: $photographing)
                            }
                        }
                    }
                    if mayEdit {
                        Button(role: .destructive) {
                            store.remove(marker)
                            dismiss()
                        } label: {
                            Label(FarmMarkerWords.removeTitle, systemImage: "trash")
                                .frame(minHeight: 44)
                                .contentShape(.rect)
                        }
                        .accessibilityInputLabels(A11y.spokenNames(FarmMarkerWords.removeTitle, "Delete marker"))
                    }
                    if let failure {
                        Text(failure).font(.footnote).foregroundStyle(Palette.error)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .pageBackground()
            .inlineTitle(FarmMarkerWords.title)
            // «Затвори» lower left, as every sheet here (owner, 2026-11-19).
            .floatingClose(shown: !saving) { dismiss() }
            .toolbar {
                if mayEdit {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(FarmMarkerWords.save) { Task { await save() } }
                            .disabled(saving || (note == marker.note && newPhoto == nil))
                            .accessibilityInputLabels(A11y.spokenNames(FarmMarkerWords.save, "Save"))
                    }
                }
            }
            .task {
                guard marker.hasPhoto, image == nil else { return }
                if let data = try? await FarmMarkersAPI.photo(marker.id),
                   let shown = AccountAvatarAPI.image(from: data, longestSide: AccountAvatarAPI.maxPhotoPixelSize) {
                    image = shown
                } else {
                    photoFailed = true
                }
            }
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        do {
            let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed != marker.note { try await store.saveNote(marker, note: trimmed) }
            if let newPhoto, let jpeg = FarmMarkersAPI.jpeg(newPhoto) { try await store.attachPhoto(marker, jpeg: jpeg) }
            dismiss()
        } catch {
            failure = UserMessage.text(for: error)
        }
    }
}

/// «Снимай» / «Добави снимка», and what was chosen.
private struct MarkerPhotoPicker: View {
    @Binding var photo: UIImage?
    @Binding var picked: PhotosPickerItem?
    @Binding var photographing: Bool

    var body: some View {
        if let photo {
            Image(uiImage: photo)
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 180)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .accessibilityLabel(FarmMarkerWords.photo)
        }
        if CameraPicker.isAvailable {
            Button { photographing = true } label: {
                Label(FarmMarkerWords.takePhoto, systemImage: "camera")
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
                .accessibilityInputLabels(A11y.spokenNames(FarmMarkerWords.takePhoto, "Camera"))
                .fullScreenCover(isPresented: $photographing) {
                    CameraPicker { image in
                        photo = image
                        photographing = false
                    } onCancel: {
                        photographing = false
                    }
                    .ignoresSafeArea()
                }
        }
        PhotosPicker(selection: $picked, matching: .images) {
            Label(FarmMarkerWords.addPhoto, systemImage: "photo")
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .accessibilityInputLabels(A11y.spokenNames(FarmMarkerWords.addPhoto, "Photo"))
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    photo = image
                }
                picked = nil
            }
        }
    }
}

/// «Маркерът е изтрит.» with «Отмени», for its five seconds.
struct FarmMarkerUndoBar: View {
    let store: FarmMarkersStore

    var body: some View {
        if store.pendingRemoval != nil {
            HStack {
                Text(FarmMarkerWords.removed)
                Spacer()
                Button(FarmMarkerWords.undo) { store.undo() }
                    .fontWeight(.semibold)
                    .accessibilityInputLabels(A11y.spokenNames(FarmMarkerWords.undo, "Undo"))
            }
            .padding(14)
            .background(Palette.Surface.card, in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
