import PhotosUI
import SwiftUI

/// «Подсказка по снимка» (agri-saas P10.8, OD28): one photo of a crop, and a
/// cautious answer labelled «Предположение на ИИ» — what is visible, up to
/// three possible causes, what to check next. Never a diagnosis, a product or
/// a dose; the web's dialog, said the same way.
///
/// Opened from «Земеделски дневник» while the server's `ai.photo-hint` flag
/// is on for this person. The photo is held in memory for the one request
/// and goes when this sheet does.
struct PhotoHintView: View {
    /// A photo the person has chosen already, from the conversation's
    /// paperclip (#911): read as soon as the sheet is up.
    var starting: UIImage? = nil

    @State private var hint: PhotoHintAPI.Hint?
    /// nil until the server has said; `false` is an installation with no
    /// vision backend, said as itself rather than as a failure.
    @State private var available: Bool?
    @State private var reading = false
    @State private var refusal: String?
    @State private var photographing = false
    @State private var choosingPhoto = false
    @State private var photo: PhotosPickerItem?
    @Environment(\.dismiss) private var dismiss

    /// Asked first (#852): the photo goes to the AI provider.
    var body: some View {
        AIConsentGate { hintSheet }
    }

    private var hintSheet: some View {
        NavigationStack {
            PageForm {
                if let hint {
                    PhotoHintResult(hint: hint)
                    Section {
                        Button { self.hint = nil } label: {
                            Label(PhotoHintText.another, systemImage: "camera")
                        }
                        .accessibilityInputLabels(A11y.Spoken.photoHintAnother)
                    }
                } else if available == false {
                    Section {
                        Text(PhotoHintText.unavailable).foregroundStyle(Palette.secondaryText)
                    }
                } else {
                    choose
                }
            }
            .inlineTitle(PhotoHintText.title)
            .floatingClose { dismiss() }
            .fullScreenCover(isPresented: $photographing) {
                CameraPicker { image in
                    photographing = false
                    send(image)
                } onCancel: {
                    photographing = false
                }
                .ignoresSafeArea()
            }
            .photosPicker(isPresented: $choosingPhoto, selection: $photo, matching: .images)
            .onChange(of: photo) { _, item in
                guard let item else { return }
                photo = nil
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        send(image)
                    } else {
                        refusal = PhotoHintText.error
                    }
                }
            }
            .task {
                // A failed read leaves the choice open: the POST answers for
                // itself, and an unknown is not a «not set up».
                guard available == nil else { return }
                available = try? await PhotoHintAPI.availability()
                if let starting, available != false { send(starting) }
            }
        }
        // A link or a notification closes it to show where it leads (#714).
        .closesForRoutes()
    }

    private var choose: some View {
        Section {
            if CameraPicker.isAvailable {
                Button { photographing = true } label: { Label(PhotoHintText.takePhoto, systemImage: "camera") }
                    .accessibilityInputLabels(A11y.spokenNames(PhotoHintText.takePhoto, "Camera"))
            }
            Button { choosingPhoto = true } label: { Label(PhotoHintText.pickPhoto, systemImage: "photo.on.rectangle") }
                .accessibilityInputLabels(A11y.spokenNames(PhotoHintText.pickPhoto, "Photos"))
        } footer: {
            SectionFooter {
                VStack(alignment: .leading, spacing: 6) {
                    if reading {
                        Text(PhotoHintText.analysing)
                    } else if let refusal {
                        Text(refusal).foregroundStyle(Palette.error)
                    } else {
                        Text(PhotoHintText.intro)
                    }
                    Text(PhotoHintText.notStored)
                }
            }
        }
        .disabled(reading)
    }

    private func send(_ image: UIImage) {
        guard let jpeg = PhotoHintAPI.jpeg(image) else {
            refusal = PhotoHintText.error
            return
        }
        reading = true
        refusal = nil
        Task {
            defer { reading = false }
            do {
                hint = try await PhotoHintAPI.request(jpeg)
            } catch {
                refusal = UserMessage.text(for: error)
            }
        }
    }
}

/// The answer, labelled. Its own view so a test can render it from a fixture.
struct PhotoHintResult: View {
    let hint: PhotoHintAPI.Hint

    var body: some View {
        Section {
            switch hint.verdict {
            case .hint:
                if !hint.observations.isEmpty { Text(hint.observations) }
            case .cannotTell:
                Text(hint.reasonIfCannotTell ?? PhotoHintText.cannotTell)
            case .notACrop:
                Text(PhotoHintText.notACrop)
            }
        } header: {
            SectionHeader {
                Label(PhotoHintText.label, systemImage: "sparkles")
            }
        }

        if !hint.possibleCauses.isEmpty {
            Section {
                ForEach(Array(hint.possibleCauses.enumerated()), id: \.offset) { _, cause in
                    ValueRow(cause.name) { Text(cause.likelihood.label) }
                }
            } header: {
                SectionHeader(PhotoHintText.causesHeading)
            }
        }

        if !hint.checks.isEmpty {
            Section {
                ForEach(Array(hint.checks.enumerated()), id: \.offset) { _, check in
                    Text(check)
                }
            } header: {
                SectionHeader(PhotoHintText.checksHeading)
            }
        }

        Section {
        } footer: {
            SectionFooter {
                VStack(alignment: .leading, spacing: 6) {
                    if hint.withheld > 0 {
                        Text(PhotoHintText.withheld).foregroundStyle(Palette.warning)
                    }
                    Text(PhotoHintText.disclaimer)
                    Text(PhotoHintText.notStored)
                }
            }
        }
    }
}

/// The web's `photoHint` copy, word for word (agri-saas `messages/bg/app.json`),
/// so the phone and the browser say one thing.
enum PhotoHintText {
    static let trigger = "Подсказка по снимка"
    static let title = "Подсказка по снимка"
    static let intro = "Снимайте растението отблизо, на дневна светлина. Ще получите предположение какво може да е — не диагноза."
    static let takePhoto = "Снимайте"
    static let pickPhoto = "Изберете снимка"
    static let analysing = "Снимката се преглежда…"
    static let label = "Предположение на ИИ"
    static let causesHeading = "Възможни причини"
    static let checksHeading = "Какво да проверите"
    static let cannotTell = "По тази снимка не може да се прецени."
    static let notACrop = "На снимката не се вижда растение."
    static let withheld = "Част от отговора не е показана, защото съдържаше доза или смесване на препарати. Подсказката никога не препоръчва доза."
    static let disclaimer = "Това е предположение, а не диагноза или предписание. Преди третиране се консултирайте с агроном."
    static let notStored = "Снимката не се запазва."
    static let unavailable = "Подсказките по снимка не са настроени на този сървър."
    static let error = "Подсказката не можа да бъде получена. Опитайте отново."
    static let another = "Друга снимка"
}
