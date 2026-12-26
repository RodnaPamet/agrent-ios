import XCTest
@testable import Agrent

/// What the assistant says aloud (#913). Nothing here makes a sound.
@MainActor
final class SpokenAnswerTests: XCTestCase {
    func testSignsAreSaidAsWords() {
        let said: [(String, String)] = [
            ("Пшеницата е **204 €/т**.", "Пшеницата е 204 евро за тон."),
            ("Имате 18 420,55 кг карбамид на стойност 9 210 €.", "Имате 18420,55 килограма карбамид на стойност 9210 евро."),
            ("1 кг, 1 т и 21 т", "1 килограм, 1 тон и 21 тона"),
            ("Белуре, 200 мл/дка на 324,78 дка", "Белуре, 200 милилитра на декар на 324,78 декара"),
            ("Срокът е 10.12.2026 г. за «Север 2».", "Срокът е 10 декември 2026 година за Север 2."),
            ("Стойността е 1 234 567 €", "Стойността е 1234567 евро"), ("Белуре 1\u{202F}200 кг", "Белуре 1200 килограма"),
            // A field and a dose, never three thousand.
            ("Нива 3 200 мл/дка", "Нива 3 200 милилитра на декар"), ("Север 2 200 кг", "Север 2 200 килограма"),
            ("на парцел 3 200 мл", "на парцел 3 200 милилитра"),
            ("35,5% влага, 12°C", "35,5 процента влага, 12 градуса"),
        ]
        for (written, aloud) in said { XCTAssertEqual(SpokenAnswer.said(written), aloud) }
    }

    /// A number that is not a day or a unit is left as it is.
    func testNamesAndNumbersAreNotChanged() {
        for same in ["Парцел 20688.13.5", "Телефон 0888 123 456", "Нива 3 тук", "Т-150 и л", "Север 2 лежи"] {
            XCTAssertEqual(SpokenAnswer.said(same), same)
        }
    }

    func testListsTablesAndNotesAreAllSaid() {
        let answer = "Две задачи:\n- Оран\n- Сеитба\n\n| Продукт | Налично |\n|---|---|\n| Карбамид | 200 кг |\n\n---\nГотово"
        XCTAssertEqual(SpokenAnswer.text(answer, note: "Чете се част от данните."),
                       "Две задачи:\nОран.\nСеитба.\nПродукт: Карбамид, Налично: 200 килограма.\nГотово.\nЧете се част от данните.")
        XCTAssertEqual(SpokenAnswer.text(" \n"), "")
    }

    func testOnlyABulgarianVoiceReads() throws {
        XCTAssertNil(AnswerSpeaker.voice(among: []))
        if let voice = AnswerSpeaker.voice() { XCTAssertEqual(voice.language, "bg-BG") }
    }

    func testTheSettingIsOnUntilTurnedOff() {
        let before = AnswerSpeaker.speaksBack
        defer { AnswerSpeaker.speaksBack = before }
        UserDefaults.standard.removeObject(forKey: AnswerSpeaker.offKey)
        XCTAssertTrue(AnswerSpeaker.speaksBack)
        AnswerSpeaker.speaksBack = false
        XCTAssertFalse(AnswerSpeaker.speaksBack)
    }
}
