import SwiftUI

/// Adding the ЕИК to a farm created without one (agri-saas #3874): the rules
/// and the words. The wizard promises it: «Можете да добавите ЕИК в
/// настройките по всяко време.»
enum EikSubmission {
    /// Exactly what is sent: the digits, without the spaces a paste brings.
    static func cleaned(_ typed: String) -> String { typed.filter { !$0.isWhitespace } }

    /// Nine digits, or thirteen for a branch. The server checks the control
    /// digit; this only keeps an unfinished number from being sent.
    static func isComplete(_ typed: String) -> Bool {
        let digits = cleaned(typed)
        return [9, 13].contains(digits.count) && digits.allSatisfy { ("0"..."9").contains($0) }
    }

    /// Ten digits is the length of an ЕГН, and such a number is never sent.
    static func note(_ typed: String) -> String? {
        let digits = cleaned(typed)
        return digits.count == 10 && digits.allSatisfy { ("0"..."9").contains($0) } ? tenDigits : nil
    }

    static func failure(_ error: Error) -> String {
        error is URLError ? UserMessage.text(for: error) : UserMessage.named(error) ?? failed
    }

    // The web's words (`farmProfile.eikField`) but for the question and the
    // ten digits, which it does not have.
    static let title = "ЕИК на стопанството"
    static let placeholder = "9 или 13 цифри"
    static let hint = "Въвежда се веднъж. Наш служител го проверява в търговския регистър и след това се "
        + "отпечатва в дневника."
    static let submit = "Изпрати за проверка"
    static let failed = "ЕИК не беше изпратен. Опитайте отново."
    static let tenDigits = "ЕИК е от 9 или 13 цифри. Ако това е ЕГН, не го въвеждайте тук."
    static let confirmTitle = "Верен ли е номерът?"
    static func confirmMessage(_ eik: String) -> String {
        "ЕИК \(eik). След изпращането може да го промени само екипът на Agrent."
    }
    static let submitted = "ЕИК е подаден за проверка."
}

/// The field on «Профил на стопанството», only while the farm has no number.
struct EikSubmissionSection: View {
    let store: AdminStore
    @State private var typed = ""
    @State private var confirming = false

    var body: some View {
        Section {
            TextField(EikSubmission.title, text: $typed, prompt: .fieldPrompt(EikSubmission.placeholder))
                .keyboardType(.numberPad)
                .autocorrectionDisabled()
                .font(.body.monospacedDigit())
                .disabled(store.submittingEik)
                .accessibilityInputLabels(A11y.spokenNames(EikSubmission.title, "ЕИК", "Company number"))
            if let note = EikSubmission.note(typed) {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(Palette.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button { confirming = true } label: {
                HStack {
                    Text(EikSubmission.submit)
                    if store.submittingEik { Spacer(); ProgressView() }
                }
            }
            .disabled(!EikSubmission.isComplete(typed) || store.submittingEik)
            .accessibilityInputLabels(A11y.spokenNames(EikSubmission.submit, "Изпрати", "Submit"))
        } header: {
            SectionHeader(EikSubmission.title)
        } footer: {
            SectionFooter {
                if let failure = store.eikFailure {
                    Text(failure).foregroundStyle(Palette.error)
                } else {
                    Text(EikSubmission.hint)
                }
            }
        }
        .alert(EikSubmission.confirmTitle, isPresented: $confirming) {
            Button("Изпрати") { send() }
                .accessibilityInputLabels(A11y.spokenNames("Изпрати", "Send"))
            Button("Отказ", role: .cancel) {}
                .accessibilityInputLabels(A11y.Spoken.cancel)
        } message: {
            Text(EikSubmission.confirmMessage(EikSubmission.cleaned(typed)))
        }
    }

    private func send() {
        let eik = EikSubmission.cleaned(typed)
        Task {
            await store.submitEik(eik)
            // This section is gone once it is filed, so the outcome is said.
            AccessibilityNotification.Announcement(store.eikFailure ?? EikSubmission.submitted).post()
        }
    }
}
